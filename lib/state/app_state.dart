import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/binance_api.dart';
import '../engine/intel.dart';
import '../engine/risk.dart';
import '../engine/signal_engine.dart';
import '../models.dart';

const scalpIntervals = ['1m', '3m', '5m', '15m'];
const swingIntervals = ['1h', '4h', '1d'];
const htfFor = {
  '1m': '15m',
  '3m': '15m',
  '5m': '1h',
  '15m': '4h',
  '1h': '4h',
  '4h': '1d',
  '1d': '1w',
};

class AppState extends ChangeNotifier {
  final BinanceApi api = BinanceApi();
  // Separate client so market data always comes from the venue you trade on.
  SharedPreferences? _prefs;

  // ---- selection ----
  List<String> favourites = [
    'BTCUSDT', 'XAUUSDT', 'ETHUSDT', 'SOLUSDT', 'BNBUSDT', 'XRPUSDT', 'DOGEUSDT'
  ];
  String symbol = 'BTCUSDT';
  TradeMode mode = TradeMode.scalp;
  String interval = '1m';
  ExecMode exec = ExecMode.paper;
  RiskSettings risk = RiskSettings();
  String testKey = '', testSecret = '', liveKey = '', liveSecret = '';
  String proxyUrl = ''; // optional CORS proxy, see tools/binance-proxy-worker.js

  // ---- market data ----
  List<Candle> candles = [];
  IndicatorPack? pack;
  IndicatorPack? htfPack;
  Regime? regime;
  Suggestion? suggestion;
  List<SignalMarker> markers = [];
  IntelData intel = IntelData();
  Levels? levels;
  List<(String, String, String, DateTime)> _rawNews = [];
  int _newsAt = 0;
  Timer? _intelTimer;
  double fundingRate = 0, markPrice = 0, change24 = 0, quoteVol = 0;
  Map<String, SymbolRules> rulesMap = {};
  bool loading = false;
  String? error;
  bool streaming = false;
  int lastUpdate = 0;

  // ---- trading ----
  List<Position> positions = [];
  List<JournalEntry> journal = [];
  final List<String> log = [];
  bool busy = false;

  StreamSubscription<Candle>? _wsSub;
  Timer? _pollTimer, _bgTimer, _recalcDebounce;
  int _loadSeq = 0;

  SymbolRules get rules => rulesMap[symbol] ?? SymbolRules.fallback;
  double get lastPrice => candles.isEmpty ? 0 : candles.last.close;
  List<String> get intervals =>
      mode == TradeMode.scalp ? scalpIntervals : swingIntervals;
  BreakerResult get breaker => CircuitBreaker.check(journal, risk);
  Stats get stats => Stats.of(journal);

  // ======================================================================
  // lifecycle
  // ======================================================================

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    _restore();
    _applyVenue();
    _bgTimer = Timer.periodic(const Duration(seconds: 5), (_) => _background());
    await _loadRules();
    await load();
  }

  @override
  void dispose() {
    _wsSub?.cancel();
    _pollTimer?.cancel();
    _bgTimer?.cancel();
    _intelTimer?.cancel();
    _recalcDebounce?.cancel();
    super.dispose();
  }

  void _applyVenue() {
    if (exec == ExecMode.testnet) {
      api.restBase = BinanceApi.testRest;
      api.wsBase = BinanceApi.testWs;
      api.apiKey = testKey;
      api.apiSecret = testSecret;
    } else {
      api.restBase = BinanceApi.liveRest;
      api.wsBase = BinanceApi.liveWs;
      api.apiKey = exec == ExecMode.live ? liveKey : '';
      api.apiSecret = exec == ExecMode.live ? liveSecret : '';
    }
    final px = _proxy;
    if (px.isNotEmpty) {
      api.restBase = '$px/${exec == ExecMode.testnet ? 'testnet' : 'live'}';
    }
  }

  /// Live-price client for paper positions (honours the proxy).
  /// Proxy base: only when set in Settings. Binance blocks Cloudflare's
  /// server IPs, and allows CORS from browsers, so direct is the default.
  String get _proxy => proxyUrl.trim().replaceAll(RegExp(r'/+$'), '');

  BinanceApi _paperData() {
    final px = _proxy;
    return BinanceApi(restBase: px.isEmpty ? BinanceApi.liveRest : '$px/live');
  }

  Future<void> _loadRules() async {
    try {
      rulesMap = await api.exchangeInfo();
    } catch (e) {
      _log('Could not load symbol rules ($e) — using defaults');
    }
  }

  // ======================================================================
  // user actions — every tap reloads and redraws
  // ======================================================================

  Future<void> selectSymbol(String s) async {
    symbol = s.toUpperCase();
    if (!favourites.contains(symbol)) favourites = [...favourites, symbol];
    _save();
    await load();
  }

  void removeFavourite(String s) {
    if (favourites.length <= 1) return;
    favourites = favourites.where((x) => x != s).toList();
    if (symbol == s) symbol = favourites.first;
    _save();
    load();
  }

  Future<void> selectInterval(String i) async {
    interval = i;
    _save();
    await load();
  }

  Future<void> setMode(TradeMode m) async {
    mode = m;
    interval = m == TradeMode.scalp ? '1m' : '4h';
    _save();
    await load();
  }

  Future<void> setExec(ExecMode e) async {
    exec = e;
    _applyVenue();
    _save();
    await _loadRules();
    await load();
  }

  void updateRisk(void Function(RiskSettings r) f) {
    f(risk);
    _save();
    notifyListeners();
  }

  void setProxy(String v) {
    proxyUrl = v.trim();
    _applyVenue();
    _save();
    notifyListeners();
  }

  void setKeys({String? tk, String? ts, String? lk, String? ls}) {
    if (tk != null) testKey = tk.trim();
    if (ts != null) testSecret = ts.trim();
    if (lk != null) liveKey = lk.trim();
    if (ls != null) liveSecret = ls.trim();
    _applyVenue();
    _save();
    notifyListeners();
  }

  Future<void> refresh() => load();

  // ======================================================================
  // data
  // ======================================================================

  Future<void> load() async {
    final seq = ++_loadSeq;
    loading = true;
    error = null;
    notifyListeners();
    await _wsSub?.cancel();
    _wsSub = null;
    _pollTimer?.cancel();
    streaming = false;
    try {
      final htf = htfFor[interval] ?? '1h';
      final results = await Future.wait([
        api.klines(symbol, interval, limit: 500),
        api.klines(symbol, htf, limit: 300),
      ]);
      if (seq != _loadSeq) return; // a newer tap won
      candles = results[0];
      htfPack = IndicatorPack.build(results[1], mode);
      try {
        final (mp, fr, _) = await api.premiumIndex(symbol);
        markPrice = mp;
        fundingRate = fr;
      } catch (_) {}
      try {
        final (_, ch, qv) = await api.ticker24(symbol);
        change24 = ch;
        quoteVol = qv;
      } catch (_) {}
      if (seq != _loadSeq) return;
      intel = isTradFi
          ? IntelData()
          : (IntelData()
            ..news = intel.news
            ..fearGreed = intel.fearGreed
            ..fearGreedLabel = intel.fearGreedLabel);
      _recompute();
      _startStream(seq);
      _loadIntel(seq); // fills in flow/derivatives/news, then redraws
      _intelTimer?.cancel();
      _intelTimer = Timer.periodic(
          Duration(seconds: mode == TradeMode.scalp ? 60 : 300),
          (_) => _loadIntel(seq));
    } catch (e) {
      if (seq == _loadSeq) error = _friendly(e);
    } finally {
      if (seq == _loadSeq) {
        loading = false;
        notifyListeners();
      }
    }
  }

  String get base => symbol.replaceAll('USDT', '');

  /// Gold, silver and other TradFi perps: crypto fear & greed and crypto
  /// headlines say nothing about them, so they're left out of the signals.
  bool get isTradFi => isTradFiSymbol(symbol);

  Future<void> _loadIntel(int seq) async {
    final period = mode == TradeMode.scalp ? '5m' : '1h';
    final d = intel;
    Future<void> safe(Future<void> Function() f) async {
      try {
        await f();
      } catch (_) {}
    }

    await Future.wait([
      safe(() async => d.openInterest =
          await api.openInterestHist(symbol, period, limit: 30)),
      safe(() async => d.globalLs =
          await api.ratio('globalLongShortAccountRatio', symbol, period)),
      safe(() async => d.topLs =
          await api.ratio('topLongShortPositionRatio', symbol, period)),
      safe(() async =>
          d.takerLs = await api.ratio('takerlongshortRatio', symbol, period)),
      safe(() async {
        final (b, a) = await api.depth(symbol);
        d.bids = b;
        d.asks = a;
      }),
      if (!isTradFi) safe(() async {
        final now = DateTime.now().millisecondsSinceEpoch;
        if (now - _newsAt > 10 * 60 * 1000 || _rawNews.isEmpty) {
          final (v, l) = await BinanceApi.fearGreed();
          d.fearGreed = v;
          d.fearGreedLabel = l;
          final raw = await BinanceApi.headlines();
          if (raw.isNotEmpty) {
            _rawNews = raw;
            _newsAt = now;
          }
        }
      }),
    ]);
    if (seq != _loadSeq) return;
    if (isTradFi) {
      d.fearGreed = null;
      d.news = [];
    } else {
      if (d.fearGreed == null && intel.fearGreed != null) {
        d.fearGreed = intel.fearGreed;
      }
      d.news = IntelEngine.scoreNews(_rawNews, base);
    }
    d.fetchedAt = DateTime.now().millisecondsSinceEpoch;
    intel = d;
    _recompute();
    notifyListeners();
  }

  void _recompute() {
    if (candles.length < 60) return;
    pack = IndicatorPack.build(candles, mode);
    final h = htfPack;
    regime = h == null ? null : RegimeEngine.compute(h, fundingRate);
    final atrNow = pack!.atr.last.isNaN ? lastPrice * 0.003 : pack!.atr.last;
    levels = IntelEngine.levels(candles, atrNow);
    final factors = IntelEngine.analyse(
      c: candles,
      rsi: pack!.rsi,
      atr: pack!.atr,
      d: intel,
      lv: levels!,
      base: base,
    );
    final eng = SignalEngine(
      mode: mode,
      ltf: pack!,
      htf: h,
      fundingRate: fundingRate,
      regime: regime,
      factors: factors,
      levels: levels,
    );
    suggestion = eng.suggest();
    markers = eng.markers();
    lastUpdate = DateTime.now().millisecondsSinceEpoch;
  }

  void _startStream(int seq) {
    try {
      _wsSub = api.klineStream(symbol, interval).listen(
        (c) {
          if (seq != _loadSeq) return;
          streaming = true;
          _applyCandle(c);
        },
        onError: (_) => _startPolling(seq),
        onDone: () {
          if (seq == _loadSeq) _startPolling(seq);
        },
        cancelOnError: true,
      );
    } catch (_) {
      _startPolling(seq);
    }
  }

  /// Fallback when the websocket is blocked: poll REST.
  void _startPolling(int seq) {
    streaming = false;
    _pollTimer?.cancel();
    final every = mode == TradeMode.scalp ? 3 : 15;
    _pollTimer = Timer.periodic(Duration(seconds: every), (_) async {
      if (seq != _loadSeq) return;
      try {
        final last = await api.klines(symbol, interval, limit: 2);
        for (final c in last) {
          _applyCandle(c);
        }
      } catch (_) {}
    });
    notifyListeners();
  }

  void _applyCandle(Candle c) {
    if (candles.isEmpty) return;
    if (c.openTime == candles.last.openTime) {
      candles[candles.length - 1] = c;
    } else if (c.openTime > candles.last.openTime) {
      candles.add(c);
      if (candles.length > 600) candles.removeAt(0);
    } else {
      return;
    }
    _checkExits(symbol, c.high, c.low, c.close);
    // Recompute at most ~2x per second; always on candle close.
    if (c.closed) {
      _recompute();
      notifyListeners();
    } else {
      _recalcDebounce ??= Timer(const Duration(milliseconds: 500), () {
        _recalcDebounce = null;
        _recompute();
        notifyListeners();
      });
    }
  }

  /// Every 5 s: watch paper positions on other symbols, sync exchange ones.
  Future<void> _background() async {
    final others = positions
        .where((p) => p.exec == ExecMode.paper && p.symbol != symbol)
        .map((p) => p.symbol)
        .toSet();
    for (final s in others) {
      try {
        final k = await _paperData()
            .klines(s, '1m', limit: 2);
        final c = k.last;
        _checkExits(s, c.high, c.low, c.close);
      } catch (_) {}
    }
    if (exec != ExecMode.paper && api.hasKeys) {
      await _syncExchange();
    }
  }

  // ======================================================================
  // trading
  // ======================================================================

  SizeResult sizeFor(Bias side, {double? entry, double? stop}) {
    final s = suggestion;
    if (s == null) {
      return const SizeResult(
          sized: false,
          qty: 0,
          notional: 0,
          margin: 0,
          riskUsd: 0,
          riskPct: 0,
          liqPrice: 0,
          noTradeReason: 'No data');
    }
    final e = entry ?? lastPrice;
    final st = stop ?? _stopFor(side, e);
    return PositionSizer.size(
        side: side, entry: e, stop: st, rs: risk, rules: rules);
  }

  /// Stop level for a side: suggestion's stop when it matches, else mirrored.
  double _stopFor(Bias side, double entry) {
    final s = suggestion!;
    final dist = s.riskPerUnit;
    return side == Bias.long ? entry - dist : entry + dist;
  }

  (double, double) targetsFor(Bias side, double entry, double stop) {
    final d = (entry - stop).abs();
    final r1 = mode == TradeMode.scalp ? 1.5 : 2.0;
    final r2 = mode == TradeMode.scalp ? 2.5 : 4.0;
    return side == Bias.long
        ? (entry + d * r1, entry + d * r2)
        : (entry - d * r1, entry - d * r2);
  }

  GateResult gateFor(Bias side, SizeResult size,
          {required bool plan, required bool notRevenge}) =>
      DisciplineGate.check(
        side: side,
        sug: suggestion,
        size: size,
        breaker: breaker,
        hasOpenOnSymbol: positions.any((p) => p.symbol == symbol),
        planConfirmed: plan,
        notRevenge: notRevenge,
      );

  /// Opens a trade. Returns null on success or an error message.
  Future<String?> openTrade(Bias side) async {
    if (busy) return 'Busy';
    final size = sizeFor(side);
    if (!size.sized) return size.noTradeReason;
    final entry = lastPrice;
    final stop = rules.roundPrice(_stopFor(side, entry));
    final (t1, t2) = targetsFor(side, entry, stop);
    final tp1 = rules.roundPrice(t1), tp2 = rules.roundPrice(t2);
    busy = true;
    notifyListeners();
    try {
      double fill = entry;
      if (exec != ExecMode.paper) {
        if (!api.hasKeys) return 'Add your API key and secret in Settings first';
        await api.syncTime();
        await api.setLeverage(symbol, risk.leverage);
        final q = size.qty.toStringAsFixed(rules.qtyDecimals);
        final r = await api.marketOrder(
            symbol, side == Bias.long ? 'BUY' : 'SELL', q);
        final ap = double.tryParse('${r['avgPrice']}') ?? 0;
        if (ap > 0) fill = ap;
        final exitSide = side == Bias.long ? 'SELL' : 'BUY';
        final pd = rules.priceDecimals;
        await api.conditionalClose(
            symbol, exitSide, 'STOP_MARKET', stop.toStringAsFixed(pd));
        final half = rules.roundQty(size.qty / 2);
        if (half >= rules.minQty && half < size.qty) {
          await api.conditionalReduce(symbol, exitSide, 'TAKE_PROFIT_MARKET',
              tp1.toStringAsFixed(pd), half.toStringAsFixed(rules.qtyDecimals));
        }
        await api.conditionalClose(
            symbol, exitSide, 'TAKE_PROFIT_MARKET', tp2.toStringAsFixed(pd));
      }
      final p = Position(
        id: '${DateTime.now().microsecondsSinceEpoch}',
        symbol: symbol,
        side: side,
        qty: size.qty,
        entry: fill,
        stop: stop,
        tp1: tp1,
        tp2: tp2,
        leverage: risk.leverage,
        openedAt: DateTime.now().millisecondsSinceEpoch,
        mode: mode,
        exec: exec,
      );
      positions = [...positions, p];
      _log('${exec.name.toUpperCase()} ${side.name.toUpperCase()} '
          '${size.qty} $symbol @ ${fill.toStringAsFixed(rules.priceDecimals)} '
          'SL $stop TP $tp1/$tp2');
      _save();
      return null;
    } catch (e) {
      final msg = _friendly(e);
      _log('Order failed: $msg');
      return msg;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<String?> closeTrade(String id) async {
    Position? p;
    for (final x in positions) {
      if (x.id == id) p = x;
    }
    if (p == null) return 'Not found';
    double price = p.symbol == symbol ? lastPrice : p.entry;
    try {
      if (p.exec != ExecMode.paper) {
        if (p.exec != exec) {
          return 'Switch to ${p.exec.name} mode to close this position';
        }
        await api.cancelAllConditional(p.symbol);
        final r = await api.marketOrder(
            p.symbol,
            p.side == Bias.long ? 'SELL' : 'BUY',
            p.qty.toStringAsFixed(
                (rulesMap[p.symbol] ?? rules).qtyDecimals),
            reduceOnly: true);
        final ap = double.tryParse('${r['avgPrice']}') ?? 0;
        if (ap > 0) price = ap;
      } else if (p.symbol != symbol) {
        final k = await _paperData()
            .klines(p.symbol, '1m', limit: 1);
        price = k.last.close;
      }
      _closeLocal(p, p.qty, price, 'Manual close');
      return null;
    } catch (e) {
      return _friendly(e);
    }
  }

  void _checkExits(String sym, double high, double low, double close) {
    var changed = false;
    for (final p in [...positions]) {
      if (p.symbol != sym || p.exec != ExecMode.paper) continue;
      final a = ExitManager.evaluate(
          p, high, low, close, risk, rulesMap[sym] ?? SymbolRules.fallback);
      if (a.kind == ExitKind.none) continue;
      _closeLocal(p, a.qty, a.price, a.reason, save: false);
      changed = true;
    }
    if (changed) _save();
  }

  void _closeLocal(Position p, double qty, double price, String reason,
      {bool save = true}) {
    final pnlPart = (p.side == Bias.long ? price - p.entry : p.entry - price) *
        qty;
    final fees = (p.entry + price) * qty * 0.0005; // taker both sides
    final net = pnlPart - fees;
    p.realized += net;
    p.qty = double.parse((p.qty - qty).toStringAsFixed(8));
    _log('${p.symbol} ${reason.split(' —').first}: '
        '${net >= 0 ? '+' : ''}${net.toStringAsFixed(2)} USDT');
    if (p.qty <= 0.0000001) {
      positions = positions.where((x) => x.id != p.id).toList();
      journal = [
        JournalEntry(
          symbol: p.symbol,
          side: p.side,
          entry: p.entry,
          exit: price,
          qty: _origQty(p, qty),
          pnl: p.realized,
          openedAt: p.openedAt,
          closedAt: DateTime.now().millisecondsSinceEpoch,
          exitReason: reason,
          mode: p.mode,
          exec: p.exec,
        ),
        ...journal,
      ];
    }
    if (save) _save();
    notifyListeners();
  }

  // Approximate original size for journal (partial closes reduce p.qty).
  double _origQty(Position p, double lastQty) => p.tp1Hit ? lastQty * 2 : lastQty;

  Future<void> _syncExchange() async {
    final mine = positions.where((p) => p.exec == exec).toList();
    if (mine.isEmpty) return;
    try {
      final risks = await api.positionRisk();
      final open = <String, double>{};
      for (final r in risks) {
        final m = r as Map<String, dynamic>;
        final amt = double.tryParse('${m['positionAmt']}') ?? 0;
        if (amt != 0) open[m['symbol']] = amt.abs();
      }
      for (final p in mine) {
        final amt = open[p.symbol] ?? 0;
        if (amt == 0) {
          double px = p.symbol == symbol ? lastPrice : p.entry;
          _closeLocal(p, p.qty, px, 'Closed on exchange (SL/TP hit)');
        } else if (amt < p.qty) {
          p.tp1Hit = true;
          p.qty = amt;
        }
      }
    } catch (_) {}
  }

  void clearJournal() {
    journal = [];
    _save();
    notifyListeners();
  }

  // ======================================================================
  // persistence + helpers
  // ======================================================================

  void _log(String s) {
    final t = DateTime.now();
    log.insert(
        0,
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:'
        '${t.second.toString().padLeft(2, '0')}  $s');
    if (log.length > 100) log.removeLast();
  }

  String _friendly(Object e) {
    final s = e.toString();
    if (s.contains('XMLHttpRequest') || s.contains('ClientException')) {
      return 'Network/CORS blocked the request. Market data needs internet; '
          'signed orders may need the small proxy in README.';
    }
    if (s.contains('451') || s.contains('restricted location')) {
      return 'Binance says this location is restricted for this endpoint.';
    }
    final m = RegExp(r'"msg"\s*:\s*"([^"]+)"').firstMatch(s);
    return m?.group(1) ?? s;
  }

  void _save() {
    final p = _prefs;
    if (p == null) return;
    p.setString(
        'state',
        jsonEncode({
          'favourites': favourites,
          'xau': true,
          'symbol': symbol,
          'mode': mode.name,
          'interval': interval,
          'exec': exec.name,
          'risk': risk.toJson(),
          'positions': positions.map((e) => e.toJson()).toList(),
          'journal': journal.take(500).map((e) => e.toJson()).toList(),
        }));
    // Keys kept separately in this browser only.
    p.setString('keys',
        jsonEncode({
          'tk': testKey,
          'ts': testSecret,
          'lk': liveKey,
          'ls': liveSecret,
          'px': proxyUrl,
        }));
  }

  void _restore() {
    final p = _prefs;
    if (p == null) return;
    try {
      final raw = p.getString('state');
      if (raw != null) {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        favourites = (j['favourites'] as List?)?.cast<String>() ?? favourites;
        // One-time: add gold for people who saved favourites before it existed.
        if (j['xau'] != true && !favourites.contains('XAUUSDT')) {
          favourites = [...favourites.take(1), 'XAUUSDT', ...favourites.skip(1)];
        }
        symbol = j['symbol'] ?? symbol;
        mode = TradeMode.values.byName(j['mode'] ?? 'scalp');
        interval = j['interval'] ?? interval;
        exec = ExecMode.values.byName(j['exec'] ?? 'paper');
        // Never resume straight into live trading after a reload.
        if (exec == ExecMode.live) exec = ExecMode.paper;
        risk = RiskSettings.fromJson(
            (j['risk'] as Map?)?.cast<String, dynamic>() ?? {});
        positions = [
          for (final x in (j['positions'] as List? ?? []))
            Position.fromJson((x as Map).cast<String, dynamic>())
        ];
        journal = [
          for (final x in (j['journal'] as List? ?? []))
            JournalEntry.fromJson((x as Map).cast<String, dynamic>())
        ];
      }
      final k = p.getString('keys');
      if (k != null) {
        final j = jsonDecode(k) as Map<String, dynamic>;
        testKey = j['tk'] ?? '';
        testSecret = j['ts'] ?? '';
        liveKey = j['lk'] ?? '';
        liveSecret = j['ls'] ?? '';
        proxyUrl = j['px'] ?? '';
      }
    } catch (_) {}
    if (!intervals.contains(interval)) interval = intervals.first;
  }

  double get openPnl => positions.fold<double>(
      0,
      (a, p) =>
          a + (p.symbol == symbol ? p.pnlAt(lastPrice) : 0) + p.realized);

  int get decimals => math.max(rules.priceDecimals, lastPrice < 1 ? 5 : 2);
}
