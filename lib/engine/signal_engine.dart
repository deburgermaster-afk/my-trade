import 'dart:math' as math;

import '../models.dart';
import 'indicators.dart';
import 'intel.dart';

/// Precomputed indicator arrays for one candle series.
class IndicatorPack {
  final List<Candle> candles;
  final List<double> emaFast, emaSlow, ema200, rsi, atr, vwap, adx;
  final List<double> macd, macdSignal, macdHist;
  final List<double> bbMid, bbUp, bbLo;
  final int fastP, slowP;

  IndicatorPack._(
      this.candles,
      this.fastP,
      this.slowP,
      this.emaFast,
      this.emaSlow,
      this.ema200,
      this.rsi,
      this.atr,
      this.vwap,
      this.adx,
      this.macd,
      this.macdSignal,
      this.macdHist,
      this.bbMid,
      this.bbUp,
      this.bbLo);

  factory IndicatorPack.build(List<Candle> c, TradeMode mode) {
    final cl = Ind.closes(c);
    final fastP = mode == TradeMode.scalp ? 9 : 20;
    final slowP = mode == TradeMode.scalp ? 21 : 50;
    final m = Ind.macd(cl);
    final bb = Ind.bollinger(cl);
    return IndicatorPack._(
      c,
      fastP,
      slowP,
      Ind.ema(cl, fastP),
      Ind.ema(cl, slowP),
      Ind.ema(cl, 200),
      Ind.rsi(cl),
      Ind.atr(c),
      Ind.vwap(c),
      Ind.adx(c),
      m[0],
      m[1],
      m[2],
      bb[0],
      bb[1],
      bb[2],
    );
  }
}

/// A historic flip marker drawn on the chart.
class SignalMarker {
  final int index;
  final Bias bias;
  const SignalMarker(this.index, this.bias);
}

/// Confluence signal engine. Each rule adds signed points; the sum is the
/// score (-100..100). Inspired by technical-analyst + vcp-intraday-entry
/// confluence, with risk framing from futures-position-sizer.
class SignalEngine {
  static const entryThreshold = 35;

  final TradeMode mode;
  final IndicatorPack ltf;
  final IndicatorPack? htf;
  final double fundingRate;
  final Regime? regime;
  final List<Factor> factors;
  final Levels? levels;

  SignalEngine({
    required this.mode,
    required this.ltf,
    this.htf,
    this.fundingRate = 0,
    this.regime,
    this.factors = const [],
    this.levels,
  });

  int _htfIndexFor(int openTime) {
    final h = htf;
    if (h == null || h.candles.isEmpty) return -1;
    var lo = 0, hi = h.candles.length - 1, ans = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (h.candles[mid].openTime <= openTime) {
        ans = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return ans;
  }

  /// Returns score and the human-readable reasons for bar [i].
  (int, List<String>, List<String>) scoreAt(int i, {bool explain = false}) {
    final p = ltf;
    final c = p.candles;
    final reasons = <String>[];
    final warns = <String>[];
    if (i < 30 || p.emaSlow[i].isNaN || p.rsi[i].isNaN) {
      return (0, reasons, warns);
    }
    final close = c[i].close;
    double s = 0;

    // 1. Fast/slow EMA trend (±20)
    if (p.emaFast[i] > p.emaSlow[i]) {
      s += 20;
      if (explain) reasons.add('EMA${p.fastP} above EMA${p.slowP} (+20)');
    } else {
      s -= 20;
      if (explain) reasons.add('EMA${p.fastP} below EMA${p.slowP} (−20)');
    }

    // 2. Long-term trend vs EMA200 (±10)
    if (!p.ema200[i].isNaN) {
      if (close > p.ema200[i]) {
        s += 10;
        if (explain) reasons.add('Price above EMA200 (+10)');
      } else {
        s -= 10;
        if (explain) reasons.add('Price below EMA200 (−10)');
      }
    }

    // 3. Higher-timeframe filter (±20)
    final h = htf;
    if (h != null) {
      final hi = _htfIndexFor(c[i].openTime);
      if (hi >= 1 && !h.emaSlow[hi].isNaN) {
        final up = h.candles[hi].close > h.emaSlow[hi] &&
            h.emaFast[hi] >= h.emaFast[hi - 1];
        final dn = h.candles[hi].close < h.emaSlow[hi] &&
            h.emaFast[hi] <= h.emaFast[hi - 1];
        if (up) {
          s += 20;
          if (explain) reasons.add('Higher timeframe trending up (+20)');
        } else if (dn) {
          s -= 20;
          if (explain) reasons.add('Higher timeframe trending down (−20)');
        } else if (explain) {
          reasons.add('Higher timeframe mixed (0)');
        }
      }
    }

    // 4. MACD momentum (±15)
    if (!p.macdHist[i].isNaN && !p.macdHist[i - 1].isNaN) {
      final hNow = p.macdHist[i], hPrev = p.macdHist[i - 1];
      if (hNow > 0 && hNow >= hPrev) {
        s += 15;
        if (explain) reasons.add('MACD histogram positive and rising (+15)');
      } else if (hNow < 0 && hNow <= hPrev) {
        s -= 15;
        if (explain) reasons.add('MACD histogram negative and falling (−15)');
      } else if (hNow > 0) {
        s += 5;
        if (explain) reasons.add('MACD positive but fading (+5)');
      } else {
        s -= 5;
        if (explain) reasons.add('MACD negative but fading (−5)');
      }
    }

    // 5. RSI (±10, exhaustion fades)
    final r = p.rsi[i];
    if (r >= 75) {
      s -= 8;
      if (explain) warns.add('RSI ${r.toStringAsFixed(0)} overbought — late long');
    } else if (r <= 25) {
      s += 8;
      if (explain) warns.add('RSI ${r.toStringAsFixed(0)} oversold — late short');
    } else if (r >= 52) {
      s += 10;
      if (explain) reasons.add('RSI ${r.toStringAsFixed(0)} bullish zone (+10)');
    } else if (r <= 48) {
      s -= 10;
      if (explain) reasons.add('RSI ${r.toStringAsFixed(0)} bearish zone (−10)');
    }

    // 6. VWAP for scalp / Bollinger mid for swing (±10)
    if (mode == TradeMode.scalp) {
      if (close > p.vwap[i]) {
        s += 10;
        if (explain) reasons.add('Above session VWAP (+10)');
      } else {
        s -= 10;
        if (explain) reasons.add('Below session VWAP (−10)');
      }
    } else if (!p.bbMid[i].isNaN) {
      if (close > p.bbMid[i]) {
        s += 10;
        if (explain) reasons.add('Above Bollinger mid (+10)');
      } else {
        s -= 10;
        if (explain) reasons.add('Below Bollinger mid (−10)');
      }
    }

    // 7. Funding contrarian (±10) — from crypto-regime-analyzer funding logic
    if (i == c.length - 1) {
      if (fundingRate > 0.0005) {
        s -= 10;
        if (explain) {
          warns.add('Funding ${(fundingRate * 100).toStringAsFixed(3)}% — longs crowded (−10)');
        }
      } else if (fundingRate < -0.0003) {
        s += 10;
        if (explain) {
          warns.add('Funding ${(fundingRate * 100).toStringAsFixed(3)}% — shorts crowded (+10)');
        }
      }
    }

    // 8. ADX chop filter
    final a = p.adx[i];
    if (!a.isNaN && a < 18) {
      s *= 0.6;
      if (explain) warns.add('ADX ${a.toStringAsFixed(0)} — choppy, score cut 40%');
    }

    return (s.round().clamp(-100, 100).toInt(), reasons, warns);
  }

  Bias _biasFor(int score) => score >= entryThreshold
      ? Bias.long
      : score <= -entryThreshold
          ? Bias.short
          : Bias.wait;

  /// Bars where the bias flipped into long or short.
  List<SignalMarker> markers() {
    final out = <SignalMarker>[];
    Bias prev = Bias.wait;
    for (var i = 30; i < ltf.candles.length; i++) {
      final b = _biasFor(scoreAt(i).$1);
      if (b != prev && b != Bias.wait) out.add(SignalMarker(i, b));
      prev = b;
    }
    return out;
  }

  /// Current suggestion with entry / stop / targets.
  Suggestion suggest() {
    final c = ltf.candles;
    final i = c.length - 1;
    final (tech, reasons, warns) = scoreAt(i, explain: true);
    final intel = factors.fold<int>(0, (a, f) => a + f.points).clamp(-45, 45).toInt();
    final score = factors.isEmpty
        ? tech
        : (tech * 0.65 + intel).round().clamp(-100, 100).toInt();
    var bias = _biasFor(score);
    final close = c[i].close;
    final atr = ltf.atr[i].isNaN ? close * 0.003 : ltf.atr[i];

    final atrMult = mode == TradeMode.scalp ? 1.5 : 2.0;
    final r1 = mode == TradeMode.scalp ? 1.5 : 2.0;
    final r2 = mode == TradeMode.scalp ? 2.5 : 4.0;

    // Direction for level drawing: bias, or the score's sign when waiting.
    final dirLong = bias == Bias.long || (bias == Bias.wait && score >= 0);

    // Stop beyond the recent swing, at least atrMult*ATR, at most 3*ATR.
    final look = math.min(10, c.length);
    double swingLo = double.infinity, swingHi = -double.infinity;
    for (var k = c.length - look; k < c.length; k++) {
      swingLo = math.min(swingLo, c[k].low);
      swingHi = math.max(swingHi, c[k].high);
    }
    double stopDist = atr * atrMult;
    final swingDist = dirLong ? close - swingLo : swingHi - close;
    if (swingDist > stopDist) stopDist = math.min(swingDist, atr * 3);
    // Prefer just beyond the nearest support/resistance if it is close by.
    final lv = levels;
    if (lv != null) {
      final key = dirLong
          ? (lv.supports.isEmpty ? null : lv.supports.first)
          : (lv.resistances.isEmpty ? null : lv.resistances.first);
      if (key != null) {
        final d = (close - key).abs() + atr * 0.25;
        if (d >= atr * 0.8 && d <= atr * 3) {
          stopDist = d;
          reasons.add('Stop placed beyond ${dirLong ? 'support' : 'resistance'} '
              '${key.toStringAsFixed(2)}');
        }
      }
    }
    final stop = dirLong ? close - stopDist : close + stopDist;
    final tp1 = dirLong ? close + stopDist * r1 : close - stopDist * r1;
    final tp2 = dirLong ? close + stopDist * r2 : close - stopDist * r2;

    if (lv != null) {
      final block = dirLong
          ? (lv.resistances.isEmpty ? null : lv.resistances.first)
          : (lv.supports.isEmpty ? null : lv.supports.first);
      if (block != null &&
          ((dirLong && block < tp1) || (!dirLong && block > tp1))) {
        warns.add('${dirLong ? 'Resistance' : 'Support'} at '
            '${block.toStringAsFixed(2)} sits before TP1 — price may stall there');
      }
    }

    // Fee check: taker ~0.05% each side.
    final stopPct = stopDist / close * 100;
    if (stopPct < 0.2) {
      warns.add('Stop is only ${stopPct.toStringAsFixed(2)}% away — '
          'round-trip fees (~0.10%) eat a big share of the risk');
    }

    var conf = score.abs();
    final rg = regime;
    if (rg != null) {
      if (bias == Bias.long && rg.zone == 'RISK_OFF') {
        warns.add('Regime RISK_OFF (${rg.score}) — long against the market');
        conf = (conf * 0.7).round();
      }
      if (bias == Bias.short && rg.zone == 'RISK_ON') {
        warns.add('Regime RISK_ON (${rg.score}) — short against the market');
        conf = (conf * 0.7).round();
      }
    }
    if (conf < entryThreshold && bias != Bias.wait) {
      warns.add('Confidence dropped below threshold — treat as WAIT');
      bias = Bias.wait;
    }

    return Suggestion(
      bias: bias,
      score: score,
      confidence: conf,
      entry: close,
      stop: stop,
      tp1: tp1,
      tp2: tp2,
      reasons: reasons,
      warnings: warns,
      techScore: tech,
      intelScore: intel,
      factors: factors,
      supports: lv?.supports ?? const [],
      resistances: lv?.resistances ?? const [],
      verdict: IntelEngine.verdict(bias, tech, intel, factors),
    );
  }
}

/// Chart-based crypto regime score (subset of crypto-regime-analyzer).
class RegimeEngine {
  static Regime compute(IndicatorPack htf, double fundingRate) {
    final c = htf.candles;
    final n = c.length;
    if (n < 60) return Regime(50, 'NEUTRAL', const {}, fundingRate);
    final close = c.last.close;
    final cl = Ind.closes(c);
    final e50 = Ind.ema(cl, 50), e200 = Ind.ema(cl, 200);

    // Trend structure (30)
    int trend = 50;
    final a50 = e50.last, a200 = e200.last;
    if (!a200.isNaN) {
      if (close > a50 && a50 > a200) {
        trend = 90;
      } else if (close > a200) {
        trend = 65;
      } else if (close < a50 && a50 < a200) {
        trend = 10;
      } else {
        trend = 35;
      }
    } else if (!a50.isNaN) {
      trend = close > a50 ? 70 : 30;
    }

    // Momentum: share of up bars over the last 30 (20)
    final look = math.min(30, n - 1);
    var ups = 0;
    for (var i = n - look; i < n; i++) {
      if (c[i].close > c[i - 1].close) ups++;
    }
    final momentum = (100 * ups / look).round();

    // Volatility percentile — high vol lowers health (15)
    final volPct = Ind.percentileRank(htf.atr, 120);
    final vol = (100 - volPct).round();

    // Funding regime — sane funding is healthy, extremes are not (20)
    final f = fundingRate * 100; // percent
    int funding;
    if (f.abs() <= 0.01) {
      funding = 80;
    } else if (f > 0 && f <= 0.03) {
      funding = 70;
    } else if (f > 0.03 && f <= 0.06) {
      funding = 40;
    } else if (f > 0.06) {
      funding = 15;
    } else if (f < 0 && f >= -0.03) {
      funding = 55;
    } else {
      funding = 35;
    }

    // Drawdown from window high (15)
    final hi = c.map((x) => x.high).reduce(math.max);
    final dd = (hi - close) / hi * 100;
    final ddScore = (100 - dd * 4).clamp(0.0, 100.0).round();

    final score = (trend * 0.30 +
            momentum * 0.20 +
            vol * 0.15 +
            funding * 0.20 +
            ddScore * 0.15)
        .round()
        .clamp(0, 100)
        .toInt();
    final zone = score >= 80
        ? 'RISK_ON'
        : score >= 40
            ? 'NEUTRAL'
            : 'RISK_OFF';
    return Regime(score, zone, {
      'Trend': trend,
      'Momentum': momentum,
      'Volatility': vol,
      'Funding': funding,
      'Drawdown': ddScore,
    }, fundingRate);
  }
}
