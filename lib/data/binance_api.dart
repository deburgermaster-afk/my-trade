import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';

import '../models.dart';

class BinanceError implements Exception {
  final int status;
  final String message;
  BinanceError(this.status, this.message);
  @override
  String toString() => 'Binance $status: $message';
}

/// Binance USDⓈ-M futures client: public market data + signed trading.
///
/// Conditional orders (stop loss / take profit) go to POST /fapi/v1/algoOrder,
/// because Binance moved STOP_MARKET / TAKE_PROFIT_MARKET to the Algo Service
/// in December 2025.
class BinanceApi {
  String restBase;
  String wsBase;
  String apiKey;
  String apiSecret;
  int _timeOffset = 0;

  BinanceApi({
    this.restBase = 'https://fapi.binance.com',
    this.wsBase = 'wss://fstream.binance.com/market/ws',
    this.apiKey = '',
    this.apiSecret = '',
  });

  static const liveRest = 'https://fapi.binance.com';
  static const liveWs = 'wss://fstream.binance.com/market/ws';
  static const testRest = 'https://testnet.binancefuture.com';
  static const testWs = 'wss://fstream.binancefuture.com/ws';

  bool get hasKeys => apiKey.isNotEmpty && apiSecret.isNotEmpty;

  // ---------------- public ----------------

  Future<dynamic> _get(String path, [Map<String, String>? q]) async {
    final uri = Uri.parse('$restBase$path').replace(queryParameters: q);
    final r = await http.get(uri).timeout(const Duration(seconds: 12));
    if (r.statusCode != 200) throw BinanceError(r.statusCode, r.body);
    return jsonDecode(r.body);
  }

  Future<List<Candle>> klines(String symbol, String interval,
      {int limit = 500}) async {
    final data = await _get('/fapi/v1/klines',
        {'symbol': symbol, 'interval': interval, 'limit': '$limit'});
    return [for (final k in data as List) Candle.fromRest(k as List)];
  }

  /// Returns (markPrice, lastFundingRate, nextFundingTime).
  Future<(double, double, int)> premiumIndex(String symbol) async {
    final d = await _get('/fapi/v1/premiumIndex', {'symbol': symbol})
        as Map<String, dynamic>;
    return (
      double.parse(d['markPrice'].toString()),
      double.parse(d['lastFundingRate'].toString()),
      (d['nextFundingTime'] as num).toInt(),
    );
  }

  /// Returns (lastPrice, priceChangePercent, quoteVolume).
  Future<(double, double, double)> ticker24(String symbol) async {
    final d = await _get('/fapi/v1/ticker/24hr', {'symbol': symbol})
        as Map<String, dynamic>;
    return (
      double.parse(d['lastPrice'].toString()),
      double.parse(d['priceChangePercent'].toString()),
      double.parse(d['quoteVolume'].toString()),
    );
  }

  Future<Map<String, SymbolRules>> exchangeInfo() async {
    final d = await _get('/fapi/v1/exchangeInfo') as Map<String, dynamic>;
    final out = <String, SymbolRules>{};
    for (final s in d['symbols'] as List) {
      final m = s as Map<String, dynamic>;
      if (m['contractType'] != 'PERPETUAL' || m['quoteAsset'] != 'USDT') {
        continue;
      }
      double step = 0.001, minQty = 0.001, tick = 0.01, minNot = 5;
      for (final f in m['filters'] as List) {
        final fm = f as Map<String, dynamic>;
        switch (fm['filterType']) {
          case 'LOT_SIZE':
            step = double.parse(fm['stepSize'].toString());
            minQty = double.parse(fm['minQty'].toString());
          case 'PRICE_FILTER':
            tick = double.parse(fm['tickSize'].toString());
          case 'MIN_NOTIONAL':
            minNot = double.parse(
                (fm['notional'] ?? fm['minNotional'] ?? '5').toString());
        }
      }
      out[m['symbol']] = SymbolRules(m['symbol'], step, minQty, tick, minNot);
    }
    return out;
  }

  // ---------------- derivatives & flow data ----------------

  /// Open interest history: list of (timestamp, OI value in USDT).
  Future<List<(int, double)>> openInterestHist(String symbol, String period,
      {int limit = 30}) async {
    final d = await _get('/futures/data/openInterestHist',
        {'symbol': symbol, 'period': period, 'limit': '$limit'}) as List;
    return [
      for (final e in d)
        (
          (e['timestamp'] as num).toInt(),
          double.parse(e['sumOpenInterestValue'].toString())
        )
    ];
  }

  /// Latest long/short ratio. kind: globalLongShortAccountRatio,
  /// topLongShortPositionRatio or takerlongshortRatio.
  Future<List<double>> ratio(String kind, String symbol, String period,
      {int limit = 6}) async {
    final d = await _get('/futures/data/$kind',
        {'symbol': symbol, 'period': period, 'limit': '$limit'}) as List;
    return [
      for (final e in d)
        double.parse((e['longShortRatio'] ?? e['buySellRatio']).toString())
    ];
  }

  /// Order book: (bids, asks) as lists of (price, qty).
  Future<(List<(double, double)>, List<(double, double)>)> depth(String symbol,
      {int limit = 500}) async {
    final d = await _get('/fapi/v1/depth', {'symbol': symbol, 'limit': '$limit'})
        as Map<String, dynamic>;
    List<(double, double)> side(List l) => [
          for (final e in l)
            (double.parse(e[0].toString()), double.parse(e[1].toString()))
        ];
    return (side(d['bids'] as List), side(d['asks'] as List));
  }

  // ---------------- sentiment (non-Binance, CORS-friendly) ----------------

  /// Crypto Fear & Greed index: (value 0-100, label).
  static Future<(int, String)> fearGreed() async {
    final r = await http
        .get(Uri.parse('https://api.alternative.me/fng/?limit=1'))
        .timeout(const Duration(seconds: 10));
    final d = (jsonDecode(r.body)['data'] as List).first;
    return (int.parse(d['value'].toString()), d['value_classification'].toString());
  }

  /// Headlines from CoinDesk + Cointelegraph RSS (via rss2json).
  static Future<List<(String, String, String, DateTime)>> headlines() async {
    const feeds = {
      'CoinDesk': 'https://www.coindesk.com/arc/outboundfeeds/rss/',
      'Cointelegraph': 'https://cointelegraph.com/rss',
    };
    final out = <(String, String, String, DateTime)>[];
    for (final f in feeds.entries) {
      try {
        final r = await http
            .get(Uri.parse('https://api.rss2json.com/v1/api.json')
                .replace(queryParameters: {'rss_url': f.value}))
            .timeout(const Duration(seconds: 10));
        final items = (jsonDecode(r.body)['items'] as List?) ?? [];
        for (final i in items) {
          final t = DateTime.tryParse(
                  '${i['pubDate']}'.replaceFirst(' ', 'T') + 'Z') ??
              DateTime.now().toUtc();
          out.add(('${i['title']}', '${i['link']}', f.key, t));
        }
      } catch (_) {}
    }
    out.sort((a, b) => b.$4.compareTo(a.$4));
    return out;
  }

  /// Live kline stream. Caller cancels the subscription to close it.
  Stream<Candle> klineStream(String symbol, String interval) {
    final ch = WebSocketChannel.connect(
        Uri.parse('$wsBase/${symbol.toLowerCase()}@kline_$interval'));
    late StreamController<Candle> ctrl;
    StreamSubscription? sub;
    ctrl = StreamController<Candle>(
      onListen: () {
        sub = ch.stream.listen((msg) {
          try {
            final m = jsonDecode(msg as String) as Map<String, dynamic>;
            final k = m['k'];
            if (k is Map<String, dynamic>) ctrl.add(Candle.fromWs(k));
          } catch (_) {}
        }, onError: ctrl.addError, onDone: ctrl.close);
      },
      onCancel: () async {
        await sub?.cancel();
        await ch.sink.close();
      },
    );
    return ctrl.stream;
  }

  // ---------------- signed ----------------

  Future<void> syncTime() async {
    try {
      final d = await _get('/fapi/v1/time') as Map<String, dynamic>;
      _timeOffset =
          (d['serverTime'] as num).toInt() - DateTime.now().millisecondsSinceEpoch;
    } catch (_) {}
  }

  Future<dynamic> _signed(String method, String path,
      [Map<String, String>? params]) async {
    if (!hasKeys) throw BinanceError(0, 'API key and secret not set');
    final p = <String, String>{...?params};
    p['timestamp'] = '${DateTime.now().millisecondsSinceEpoch + _timeOffset}';
    p['recvWindow'] = '5000';
    final query = Uri(queryParameters: p).query;
    final sig = Hmac(sha256, utf8.encode(apiSecret))
        .convert(utf8.encode(query))
        .toString();
    final uri = Uri.parse('$restBase$path?$query&signature=$sig');
    final headers = {'X-MBX-APIKEY': apiKey};
    late http.Response r;
    switch (method) {
      case 'POST':
        r = await http.post(uri, headers: headers);
      case 'DELETE':
        r = await http.delete(uri, headers: headers);
      default:
        r = await http.get(uri, headers: headers);
    }
    if (r.statusCode != 200) throw BinanceError(r.statusCode, r.body);
    return jsonDecode(r.body);
  }

  Future<void> setLeverage(String symbol, int lev) =>
      _signed('POST', '/fapi/v1/leverage', {'symbol': symbol, 'leverage': '$lev'});

  Future<Map<String, dynamic>> marketOrder(
      String symbol, String side, String qty,
      {bool reduceOnly = false}) async {
    final r = await _signed('POST', '/fapi/v1/order', {
      'symbol': symbol,
      'side': side,
      'type': 'MARKET',
      'quantity': qty,
      if (reduceOnly) 'reduceOnly': 'true',
      'newOrderRespType': 'RESULT',
    });
    return r as Map<String, dynamic>;
  }

  /// Stop-market or take-profit-market that closes the whole position.
  Future<Map<String, dynamic>> conditionalClose(
      String symbol, String side, String type, String triggerPrice) async {
    final r = await _signed('POST', '/fapi/v1/algoOrder', {
      'algoType': 'CONDITIONAL',
      'symbol': symbol,
      'side': side,
      'type': type, // STOP_MARKET or TAKE_PROFIT_MARKET
      'triggerPrice': triggerPrice,
      'closePosition': 'true',
      'workingType': 'MARK_PRICE',
      'priceProtect': 'true',
    });
    return r as Map<String, dynamic>;
  }

  /// Reduce-only conditional for a partial take profit.
  Future<Map<String, dynamic>> conditionalReduce(String symbol, String side,
      String type, String triggerPrice, String qty) async {
    final r = await _signed('POST', '/fapi/v1/algoOrder', {
      'algoType': 'CONDITIONAL',
      'symbol': symbol,
      'side': side,
      'type': type,
      'triggerPrice': triggerPrice,
      'quantity': qty,
      'reduceOnly': 'true',
      'workingType': 'MARK_PRICE',
    });
    return r as Map<String, dynamic>;
  }

  Future<void> cancelAllConditional(String symbol) =>
      _signed('DELETE', '/fapi/v1/algoOpenOrders', {'symbol': symbol});

  Future<void> cancelAllOrders(String symbol) =>
      _signed('DELETE', '/fapi/v1/allOpenOrders', {'symbol': symbol});

  Future<List<dynamic>> positionRisk([String? symbol]) async {
    final r = await _signed('GET', '/fapi/v3/positionRisk',
        symbol == null ? null : {'symbol': symbol});
    return r as List<dynamic>;
  }

  /// Available USDT balance.
  Future<double> usdtBalance() async {
    final r = await _signed('GET', '/fapi/v3/balance') as List<dynamic>;
    for (final b in r) {
      final m = b as Map<String, dynamic>;
      if (m['asset'] == 'USDT') {
        return double.parse(m['availableBalance'].toString());
      }
    }
    return 0;
  }
}
