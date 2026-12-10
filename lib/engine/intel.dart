import 'dart:math' as math;

import '../models.dart';
import 'indicators.dart';

/// Raw market intel gathered beside the candles. Any field may be missing.
class IntelData {
  List<(int, double)> openInterest = []; // (time, OI USDT)
  List<double> globalLs = []; // account long/short ratio, oldest→newest
  List<double> topLs = []; // top-trader position ratio
  List<double> takerLs = []; // taker buy/sell volume ratio
  List<(double, double)> bids = [], asks = [];
  int? fearGreed;
  String fearGreedLabel = '';
  List<NewsItem> news = [];
  int fetchedAt = 0;
}

/// Support / resistance levels from clustered swing pivots.
class Levels {
  final List<double> supports; // nearest first
  final List<double> resistances; // nearest first
  const Levels(this.supports, this.resistances);
}

/// Turns candles + intel into scored factors.
/// Groups: Flow (accumulation/distribution), Derivatives, Order book,
/// Sentiment (fear & greed, news), Structure (swings, S/R, divergence,
/// candle patterns).
class IntelEngine {
  static const _bull = [
    'surge', 'soar', 'rally', 'record', 'all-time high', 'ath', 'approve',
    'approval', 'inflow', 'adopt', 'partnership', 'bullish', 'jumps', 'gains',
    'rebound', 'recover', 'buy', 'accumulat', 'upgrade', 'launch', 'etf win',
    'rate cut', 'breakout', 'climbs', 'rises'
  ];
  static const _bear = [
    'crash', 'plunge', 'tumble', 'slump', 'hack', 'exploit', 'ban', 'lawsuit',
    'sues', 'sued', 'outflow', 'liquidat', 'bearish', 'falls', 'drops', 'dump',
    'fraud', 'probe', 'investigation', 'sell-off', 'selloff', 'fear', 'warning',
    'delist', 'rate hike', 'collapse', 'slides', 'sink', 'loses'
  ];
  static const _names = {
    'BTC': ['bitcoin', 'btc'],
    'ETH': ['ethereum', 'ether', 'eth'],
    'SOL': ['solana', 'sol'],
    'BNB': ['bnb', 'binance coin'],
    'XRP': ['xrp', 'ripple'],
    'DOGE': ['dogecoin', 'doge'],
    'ADA': ['cardano', 'ada'],
    'AVAX': ['avalanche', 'avax'],
    'LINK': ['chainlink', 'link'],
    'TON': ['toncoin', 'ton'],
  };

  /// Score headlines by keywords and mark the ones about [base] (or market-wide).
  static List<NewsItem> scoreNews(
      List<(String, String, String, DateTime)> raw, String base) {
    final names = _names[base] ?? [base.toLowerCase()];
    return [
      for (final r in raw)
        () {
          final t = r.$1.toLowerCase();
          var s = 0;
          for (final w in _bull) {
            if (t.contains(w)) s++;
          }
          for (final w in _bear) {
            if (t.contains(w)) s--;
          }
          final rel = names.any((n) => RegExp('\\b$n\\b').hasMatch(t)) ||
              t.contains('crypto market');
          return NewsItem(r.$1, r.$2, r.$3, r.$4, s.clamp(-3, 3).toInt(), rel);
        }()
    ];
  }

  // ------------------------------------------------------------------

  static Levels levels(List<Candle> c, double atr) {
    final piv = <double>[];
    const w = 3;
    final start = math.max(w, c.length - 300);
    for (var i = start; i < c.length - w; i++) {
      var hi = true, lo = true;
      for (var k = i - w; k <= i + w; k++) {
        if (c[k].high > c[i].high) hi = false;
        if (c[k].low < c[i].low) lo = false;
      }
      if (hi) piv.add(c[i].high);
      if (lo) piv.add(c[i].low);
    }
    // cluster pivots within 0.5 ATR, keep clusters with 2+ touches
    piv.sort();
    final clusters = <(double, int)>[];
    for (final p in piv) {
      if (clusters.isNotEmpty && (p - clusters.last.$1).abs() < atr * 0.5) {
        final (v, n) = clusters.last;
        clusters[clusters.length - 1] = ((v * n + p) / (n + 1), n + 1);
      } else {
        clusters.add((p, 1));
      }
    }
    final price = c.last.close;
    final strong = clusters.where((e) => e.$2 >= 2).map((e) => e.$1).toList();
    final sup = strong.where((v) => v < price).toList()
      ..sort((a, b) => b.compareTo(a));
    final res = strong.where((v) => v > price).toList()..sort();
    return Levels(sup.take(3).toList(), res.take(3).toList());
  }

  static double _slope(List<double> v) {
    final n = v.length;
    if (n < 3) return 0;
    double sx = 0, sy = 0, sxy = 0, sxx = 0;
    for (var i = 0; i < n; i++) {
      sx += i;
      sy += v[i];
      sxy += i * v[i];
      sxx += i * i;
    }
    final d = n * sxx - sx * sx;
    return d == 0 ? 0 : (n * sxy - sx * sy) / d;
  }

  static List<Factor> analyse({
    required List<Candle> c,
    required List<double> rsi,
    required List<double> atr,
    required IntelData d,
    required Levels lv,
    required String base,
  }) {
    final f = <Factor>[];
    if (c.length < 60) return f;
    final n = c.length;
    final last = n - 2; // last CLOSED bar
    final price = c.last.close;
    final a = atr.last.isNaN ? price * 0.003 : atr.last;

    // ================= FLOW: accumulation / distribution =================
    // OBV vs price over 30 bars
    final obv = <double>[0];
    for (var i = 1; i < n; i++) {
      final dir = c[i].close > c[i - 1].close
          ? 1
          : c[i].close < c[i - 1].close
              ? -1
              : 0;
      obv.add(obv.last + dir * c[i].volume);
    }
    final obvS = _slope(obv.sublist(n - 30));
    final pxS = _slope([for (var i = n - 30; i < n; i++) c[i].close]);
    if (pxS < 0 && obvS > 0) {
      f.add(const Factor('Flow', 'Accumulation', 10,
          'Price drifting down but OBV rising — buyers absorbing the selling'));
    } else if (pxS > 0 && obvS < 0) {
      f.add(const Factor('Flow', 'Distribution', -10,
          'Price rising but OBV falling — sellers unloading into strength'));
    } else if (pxS > 0 && obvS > 0) {
      f.add(const Factor('Flow', 'Volume confirms up-move', 5,
          'Price and OBV rising together'));
    } else if (pxS < 0 && obvS < 0) {
      f.add(const Factor('Flow', 'Volume confirms down-move', -5,
          'Price and OBV falling together'));
    }

    // Chaikin money flow (20)
    double mfv = 0, vol = 0;
    for (var i = n - 20; i < n; i++) {
      final r = c[i].high - c[i].low;
      final double m = r == 0 ? 0.0 : ((c[i].close - c[i].low) - (c[i].high - c[i].close)) / r;
      mfv += m * c[i].volume;
      vol += c[i].volume;
    }
    final cmf = vol == 0 ? 0.0 : mfv / vol;
    if (cmf > 0.1) {
      f.add(Factor('Flow', 'Money flow positive', 6,
          'Chaikin money flow ${cmf.toStringAsFixed(2)} — closes near highs on volume'));
    } else if (cmf < -0.1) {
      f.add(Factor('Flow', 'Money flow negative', -6,
          'Chaikin money flow ${cmf.toStringAsFixed(2)} — closes near lows on volume'));
    }

    // Taker buy share (aggressive buyers vs sellers), last 20 bars
    double tb = 0, tv = 0;
    for (var i = n - 20; i < n; i++) {
      if (c[i].takerBuy.isNaN) continue;
      tb += c[i].takerBuy;
      tv += c[i].volume;
    }
    if (tv > 0) {
      final share = tb / tv;
      final pct = (share * 100).toStringAsFixed(0);
      if (share > 0.55) {
        f.add(Factor('Flow', 'Buyers aggressive', 6,
            '$pct% of volume is market buys (last 20 bars)'));
      } else if (share < 0.45) {
        f.add(Factor('Flow', 'Sellers aggressive', -6,
            '$pct% of volume is market buys (last 20 bars)'));
      } else {
        f.add(Factor('Flow', 'Balanced aggression', 0,
            '$pct% of volume is market buys'));
      }
    }

    // Volume spike on last closed bar
    double avgV = 0;
    for (var i = last - 20; i < last; i++) {
      avgV += c[i].volume;
    }
    avgV /= 20;
    if (avgV > 0 && c[last].volume > avgV * 2.5) {
      final up = c[last].close >= c[last].open;
      f.add(Factor('Flow', up ? 'Volume spike — buying' : 'Volume spike — selling',
          up ? 4 : -4,
          '${(c[last].volume / avgV).toStringAsFixed(1)}× average volume on the last bar'));
    }

    // ================= DERIVATIVES =================
    final oi = d.openInterest;
    if (oi.length >= 6) {
      final o0 = oi[oi.length - 6].$2, o1 = oi.last.$2;
      final oiChg = (o1 - o0) / o0 * 100;
      // price change over the same time window
      final t0 = oi[oi.length - 6].$1;
      final p0 = c.lastWhere((k) => k.openTime <= t0, orElse: () => c[n - 30]).close;
      final pChg = (price - p0) / p0 * 100;
      final o = oiChg.toStringAsFixed(2), p = pChg.toStringAsFixed(2);
      if (oiChg > 0.3 && pChg > 0.1) {
        f.add(Factor('Derivatives', 'New longs opening', 8,
            'Open interest +$o% while price +$p% — fresh money buying'));
      } else if (oiChg > 0.3 && pChg < -0.1) {
        f.add(Factor('Derivatives', 'New shorts opening', -8,
            'Open interest +$o% while price $p% — fresh money selling'));
      } else if (oiChg < -0.3 && pChg > 0.1) {
        f.add(Factor('Derivatives', 'Short squeeze / covering', 3,
            'Open interest $o% while price +$p% — shorts closing, rally may be weak'));
      } else if (oiChg < -0.3 && pChg < -0.1) {
        f.add(Factor('Derivatives', 'Long liquidation', -3,
            'Open interest $o% while price $p% — longs giving up, selling may exhaust'));
      } else {
        f.add(Factor('Derivatives', 'Open interest flat', 0,
            'OI ${oiChg >= 0 ? '+' : ''}$o%, price ${pChg >= 0 ? '+' : ''}$p%'));
      }
    }
    if (d.globalLs.isNotEmpty) {
      final r = d.globalLs.last;
      final rs = r.toStringAsFixed(2);
      if (r > 2.0) {
        f.add(Factor('Derivatives', 'Crowd very long', -6,
            'Long/short accounts $rs — crowded longs often get flushed'));
      } else if (r > 1.5) {
        f.add(Factor('Derivatives', 'Crowd leaning long', -3, 'Long/short accounts $rs'));
      } else if (r < 0.7) {
        f.add(Factor('Derivatives', 'Crowd very short', 6,
            'Long/short accounts $rs — squeeze fuel above'));
      } else if (r < 0.9) {
        f.add(Factor('Derivatives', 'Crowd leaning short', 3, 'Long/short accounts $rs'));
      } else {
        f.add(Factor('Derivatives', 'Crowd balanced', 0, 'Long/short accounts $rs'));
      }
      if (d.topLs.isNotEmpty) {
        final t = d.topLs.last;
        if (t > r * 1.1) {
          f.add(Factor('Derivatives', 'Big traders more long', 4,
              'Top traders ${t.toStringAsFixed(2)} vs crowd $rs'));
        } else if (t < r * 0.9) {
          f.add(Factor('Derivatives', 'Big traders more short', -4,
              'Top traders ${t.toStringAsFixed(2)} vs crowd $rs'));
        }
      }
    }
    if (d.takerLs.length >= 3) {
      final avg = d.takerLs.sublist(d.takerLs.length - 3).reduce((x, y) => x + y) / 3;
      if (avg > 1.15) {
        f.add(Factor('Derivatives', 'Futures takers buying', 4,
            'Taker buy/sell ratio ${avg.toStringAsFixed(2)}'));
      } else if (avg < 0.87) {
        f.add(Factor('Derivatives', 'Futures takers selling', -4,
            'Taker buy/sell ratio ${avg.toStringAsFixed(2)}'));
      }
    }

    // ================= ORDER BOOK =================
    if (d.bids.isNotEmpty && d.asks.isNotEmpty) {
      final mid = (d.bids.first.$1 + d.asks.first.$1) / 2;
      double bq = 0, aq = 0;
      (double, double) bigBid = (0.0, 0.0), bigAsk = (0.0, 0.0);
      for (final b in d.bids) {
        if (b.$1 < mid * 0.995) break;
        bq += b.$2;
        if (b.$2 > bigBid.$2) bigBid = b;
      }
      for (final x in d.asks) {
        if (x.$1 > mid * 1.005) break;
        aq += x.$2;
        if (x.$2 > bigAsk.$2) bigAsk = x;
      }
      if (aq > 0 && bq > 0) {
        final ratio = bq / aq;
        final rs = ratio.toStringAsFixed(2);
        if (ratio > 1.5) {
          f.add(Factor('Order book', 'Bid wall support', 5,
              'Bids outweigh asks ${rs}× within 0.5% — biggest bid ${bigBid.$1}'));
        } else if (ratio < 0.67) {
          f.add(Factor('Order book', 'Ask wall pressure', -5,
              'Asks outweigh bids ${(1 / ratio).toStringAsFixed(2)}× within 0.5% — biggest ask ${bigAsk.$1}'));
        } else {
          f.add(Factor('Order book', 'Book balanced', 0,
              'Bid/ask depth ratio $rs within 0.5%'));
        }
      }
    }

    // ================= SENTIMENT =================
    final fg = d.fearGreed;
    if (fg != null) {
      if (fg <= 20) {
        f.add(Factor('Sentiment', 'Extreme fear ($fg)', 5,
            'Contrarian: extreme fear often marks bottoms'));
      } else if (fg >= 80) {
        f.add(Factor('Sentiment', 'Extreme greed ($fg)', -5,
            'Contrarian: extreme greed often marks tops'));
      } else {
        f.add(Factor('Sentiment', 'Fear & Greed $fg', 0, d.fearGreedLabel));
      }
    }
    final recent = d.news
        .where((x) =>
            x.relevant && DateTime.now().toUtc().difference(x.time).inHours < 24)
        .toList();
    if (recent.isNotEmpty) {
      final s = recent.fold<int>(0, (t, x) => t + x.sentiment);
      final pts = s.clamp(-8, 8).toInt();
      final pos = recent.where((x) => x.sentiment > 0).length;
      final neg = recent.where((x) => x.sentiment < 0).length;
      f.add(Factor(
          'Sentiment',
          pts > 0
              ? 'News leaning bullish'
              : pts < 0
                  ? 'News leaning bearish'
                  : 'News neutral',
          pts,
          '${recent.length} headlines in 24h about $base/crypto: $pos positive, $neg negative'));
    }

    // ================= STRUCTURE =================
    // Swing structure from 3-bar fractals
    final highs = <double>[], lows = <double>[];
    for (var i = n - 60; i < n - 3; i++) {
      var hi = true, lo = true;
      for (var k = i - 3; k <= i + 3; k++) {
        if (k == i || k < 0 || k >= n) continue;
        if (c[k].high >= c[i].high) hi = false;
        if (c[k].low <= c[i].low) lo = false;
      }
      if (hi) highs.add(c[i].high);
      if (lo) lows.add(c[i].low);
    }
    if (highs.length >= 2 && lows.length >= 2) {
      final hh = highs.last > highs[highs.length - 2];
      final hl = lows.last > lows[lows.length - 2];
      if (hh && hl) {
        f.add(const Factor('Structure', 'Higher highs & higher lows', 6,
            'Uptrend structure intact'));
      } else if (!hh && !hl) {
        f.add(const Factor('Structure', 'Lower highs & lower lows', -6,
            'Downtrend structure intact'));
      } else {
        f.add(const Factor('Structure', 'Mixed swings', 0, 'Range / transition'));
      }
    }

    // Nearest support / resistance
    if (lv.supports.isNotEmpty) {
      final s = lv.supports.first;
      final dist = (price - s) / a;
      if (dist < 1.0) {
        f.add(Factor('Structure', 'Sitting on support', 3,
            'Support ${s.toStringAsFixed(2)} is ${dist.toStringAsFixed(1)} ATR below'));
      }
    }
    if (lv.resistances.isNotEmpty) {
      final r = lv.resistances.first;
      final dist = (r - price) / a;
      if (dist < 1.0) {
        f.add(Factor('Structure', 'Under resistance', -3,
            'Resistance ${r.toStringAsFixed(2)} is ${dist.toStringAsFixed(1)} ATR above'));
      }
    }

    // RSI divergence: compare last 15 bars with the 15 before
    if (!rsi[n - 30].isNaN) {
      double minA = double.infinity, minB = double.infinity;
      double maxA = -double.infinity, maxB = -double.infinity;
      double rMinA = 100, rMinB = 100, rMaxA = 0, rMaxB = 0;
      for (var i = n - 30; i < n - 15; i++) {
        if (c[i].low < minA) {
          minA = c[i].low;
          rMinA = rsi[i];
        }
        if (c[i].high > maxA) {
          maxA = c[i].high;
          rMaxA = rsi[i];
        }
      }
      for (var i = n - 15; i < n; i++) {
        if (c[i].low < minB) {
          minB = c[i].low;
          rMinB = rsi[i];
        }
        if (c[i].high > maxB) {
          maxB = c[i].high;
          rMaxB = rsi[i];
        }
      }
      if (minB < minA && rMinB > rMinA + 3) {
        f.add(const Factor('Structure', 'Bullish RSI divergence', 6,
            'Lower low in price, higher low in RSI — selling momentum fading'));
      } else if (maxB > maxA && rMaxB < rMaxA - 3) {
        f.add(const Factor('Structure', 'Bearish RSI divergence', -6,
            'Higher high in price, lower high in RSI — buying momentum fading'));
      }
    }

    // Candle pattern on the last closed bar
    final k = c[last], p = c[last - 1];
    final body = (k.close - k.open).abs();
    final range = k.high - k.low;
    if (range > 0) {
      final upper = k.high - math.max(k.open, k.close);
      final lower = math.min(k.open, k.close) - k.low;
      if (k.close > k.open && p.close < p.open && k.close >= p.open && k.open <= p.close) {
        f.add(const Factor('Structure', 'Bullish engulfing', 4, 'Last bar swallowed the prior red bar'));
      } else if (k.close < k.open && p.close > p.open && k.close <= p.open && k.open >= p.close) {
        f.add(const Factor('Structure', 'Bearish engulfing', -4, 'Last bar swallowed the prior green bar'));
      } else if (lower > body * 2 && upper < body && body / range < 0.4) {
        f.add(const Factor('Structure', 'Hammer', 3, 'Long lower wick — dip bought'));
      } else if (upper > body * 2 && lower < body && body / range < 0.4) {
        f.add(const Factor('Structure', 'Shooting star', -3, 'Long upper wick — rally sold'));
      }
    }
    return f;
  }

  /// Plain-English verdict from the strongest evidence on each side.
  static String verdict(Bias bias, int tech, int intel, List<Factor> f) {
    final bulls = f.where((x) => x.points > 0).toList()
      ..sort((a, b) => b.points.compareTo(a.points));
    final bears = f.where((x) => x.points < 0).toList()
      ..sort((a, b) => a.points.compareTo(b.points));
    String names(List<Factor> l) =>
        l.take(3).map((e) => e.name.toLowerCase()).join(', ');
    final b = StringBuffer();
    switch (bias) {
      case Bias.long:
        b.write('Leaning LONG. ');
      case Bias.short:
        b.write('Leaning SHORT. ');
      case Bias.wait:
        b.write('No clear edge — WAIT. ');
    }
    b.write('Chart trend ${tech >= 0 ? 'up' : 'down'} ($tech), '
        'market intel ${intel >= 0 ? '+' : ''}$intel. ');
    if (bulls.isNotEmpty) b.write('For: ${names(bulls)}. ');
    if (bears.isNotEmpty) b.write('Against: ${names(bears)}. ');
    if ((tech > 0 && intel < -10) || (tech < 0 && intel > 10)) {
      b.write('Chart and flow disagree — size down or wait for them to line up.');
    } else if (bias != Bias.wait) {
      b.write('Chart and flow agree.');
    }
    return b.toString().trim();
  }

  static double atrOf(List<Candle> c) {
    final a = Ind.atr(c);
    return a.last.isNaN ? c.last.close * 0.003 : a.last;
  }
}
