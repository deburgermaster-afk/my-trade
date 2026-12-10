import 'dart:math' as math;

import '../models.dart';

/// Technical indicators. Undefined values are double.nan.
class Ind {
  static List<double> closes(List<Candle> c) => [for (final x in c) x.close];

  static List<double> ema(List<double> v, int p) {
    final out = List<double>.filled(v.length, double.nan);
    if (v.length < p) return out;
    double sum = 0;
    for (var i = 0; i < p; i++) {
      sum += v[i];
    }
    var prev = sum / p;
    out[p - 1] = prev;
    final k = 2 / (p + 1);
    for (var i = p; i < v.length; i++) {
      prev = v[i] * k + prev * (1 - k);
      out[i] = prev;
    }
    return out;
  }

  static List<double> sma(List<double> v, int p) {
    final out = List<double>.filled(v.length, double.nan);
    double sum = 0;
    for (var i = 0; i < v.length; i++) {
      sum += v[i];
      if (i >= p) sum -= v[i - p];
      if (i >= p - 1) out[i] = sum / p;
    }
    return out;
  }

  /// Wilder RSI.
  static List<double> rsi(List<double> v, [int p = 14]) {
    final out = List<double>.filled(v.length, double.nan);
    if (v.length <= p) return out;
    double gain = 0, loss = 0;
    for (var i = 1; i <= p; i++) {
      final d = v[i] - v[i - 1];
      if (d >= 0) {
        gain += d;
      } else {
        loss -= d;
      }
    }
    gain /= p;
    loss /= p;
    out[p] = loss == 0 ? 100 : 100 - 100 / (1 + gain / loss);
    for (var i = p + 1; i < v.length; i++) {
      final d = v[i] - v[i - 1];
      gain = (gain * (p - 1) + (d > 0 ? d : 0)) / p;
      loss = (loss * (p - 1) + (d < 0 ? -d : 0)) / p;
      out[i] = loss == 0 ? 100 : 100 - 100 / (1 + gain / loss);
    }
    return out;
  }

  /// Wilder ATR.
  static List<double> atr(List<Candle> c, [int p = 14]) {
    final out = List<double>.filled(c.length, double.nan);
    if (c.length <= p) return out;
    final tr = <double>[0];
    for (var i = 1; i < c.length; i++) {
      final h = c[i].high, l = c[i].low, pc = c[i - 1].close;
      tr.add(math.max(h - l, math.max((h - pc).abs(), (l - pc).abs())));
    }
    double a = 0;
    for (var i = 1; i <= p; i++) {
      a += tr[i];
    }
    a /= p;
    out[p] = a;
    for (var i = p + 1; i < c.length; i++) {
      a = (a * (p - 1) + tr[i]) / p;
      out[i] = a;
    }
    return out;
  }

  /// MACD(12,26,9): returns [macd, signal, hist].
  static List<List<double>> macd(List<double> v,
      [int f = 12, int s = 26, int sig = 9]) {
    final ef = ema(v, f), es = ema(v, s);
    final line = List<double>.generate(v.length, (i) => ef[i] - es[i]);
    final firstValid = line.indexWhere((x) => !x.isNaN);
    final signal = List<double>.filled(v.length, double.nan);
    if (firstValid >= 0) {
      final e = ema(line.sublist(firstValid), sig);
      for (var i = 0; i < e.length; i++) {
        signal[firstValid + i] = e[i];
      }
    }
    final hist = List<double>.generate(v.length, (i) => line[i] - signal[i]);
    return [line, signal, hist];
  }

  /// Bollinger(20,2): returns [mid, upper, lower].
  static List<List<double>> bollinger(List<double> v,
      [int p = 20, double k = 2]) {
    final mid = sma(v, p);
    final up = List<double>.filled(v.length, double.nan);
    final lo = List<double>.filled(v.length, double.nan);
    for (var i = p - 1; i < v.length; i++) {
      double s = 0;
      for (var j = i - p + 1; j <= i; j++) {
        final d = v[j] - mid[i];
        s += d * d;
      }
      final sd = math.sqrt(s / p);
      up[i] = mid[i] + k * sd;
      lo[i] = mid[i] - k * sd;
    }
    return [mid, up, lo];
  }

  /// Session VWAP, resets at 00:00 UTC.
  static List<double> vwap(List<Candle> c) {
    final out = List<double>.filled(c.length, double.nan);
    double pv = 0, vol = 0;
    int day = -1;
    for (var i = 0; i < c.length; i++) {
      final d = c[i].openTime ~/ 86400000;
      if (d != day) {
        day = d;
        pv = 0;
        vol = 0;
      }
      final tp = (c[i].high + c[i].low + c[i].close) / 3;
      pv += tp * c[i].volume;
      vol += c[i].volume;
      out[i] = vol == 0 ? c[i].close : pv / vol;
    }
    return out;
  }

  /// ADX(14) trend strength.
  static List<double> adx(List<Candle> c, [int p = 14]) {
    final n = c.length;
    final out = List<double>.filled(n, double.nan);
    if (n < p * 2 + 1) return out;
    final pdm = List<double>.filled(n, 0), ndm = List<double>.filled(n, 0);
    final tr = List<double>.filled(n, 0);
    for (var i = 1; i < n; i++) {
      final up = c[i].high - c[i - 1].high;
      final dn = c[i - 1].low - c[i].low;
      pdm[i] = (up > dn && up > 0) ? up : 0;
      ndm[i] = (dn > up && dn > 0) ? dn : 0;
      tr[i] = math.max(c[i].high - c[i].low,
          math.max((c[i].high - c[i - 1].close).abs(),
              (c[i].low - c[i - 1].close).abs()));
    }
    double atr = 0, ps = 0, ns = 0;
    for (var i = 1; i <= p; i++) {
      atr += tr[i];
      ps += pdm[i];
      ns += ndm[i];
    }
    final dx = List<double>.filled(n, double.nan);
    for (var i = p; i < n; i++) {
      if (i > p) {
        atr = atr - atr / p + tr[i];
        ps = ps - ps / p + pdm[i];
        ns = ns - ns / p + ndm[i];
      }
      final double pdi = atr == 0 ? 0.0 : 100 * ps / atr;
      final double ndi = atr == 0 ? 0.0 : 100 * ns / atr;
      final s = pdi + ndi;
      dx[i] = s == 0 ? 0.0 : 100 * (pdi - ndi).abs() / s;
    }
    double a = 0;
    for (var i = p; i < p * 2; i++) {
      a += dx[i];
    }
    a /= p;
    out[p * 2 - 1] = a;
    for (var i = p * 2; i < n; i++) {
      a = (a * (p - 1) + dx[i]) / p;
      out[i] = a;
    }
    return out;
  }

  /// Percentile rank of the last value within the last [lookback] values.
  static double percentileRank(List<double> v, int lookback) {
    final valid = v.where((x) => !x.isNaN).toList();
    if (valid.length < 5) return 50;
    final w = valid.sublist(math.max(0, valid.length - lookback));
    final last = w.last;
    final below = w.where((x) => x < last).length;
    return 100 * below / w.length;
  }
}
