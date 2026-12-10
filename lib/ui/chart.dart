import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../engine/signal_engine.dart';
import '../models.dart';
import '../state/app_state.dart';
import 'theme.dart';

/// Candlestick chart with indicators, signal markers and trade levels.
/// Touch: one finger drags, two fingers pinch-zoom, tap = crosshair,
/// long-press-drag = move crosshair, double-tap = reset.
class ChartView extends StatefulWidget {
  final AppState state;
  const ChartView({super.key, required this.state});

  @override
  State<ChartView> createState() => _ChartViewState();
}

class _ChartViewState extends State<ChartView> {
  double visible = 90;
  double offset = -6; // bars from the right edge (negative = empty space)
  int? cross;
  double? crossY;

  double _startVisible = 90, _startOffset = 0, _startX = 0;
  double _width = 1;

  String _key = '';

  void _reset() => setState(() {
        visible = widget.state.mode == TradeMode.scalp ? 90 : 120;
        offset = -6;
        cross = null;
      });

  int _indexAt(double dx) {
    final n = widget.state.candles.length;
    final chartW = _width - _ChartPainter.axisW;
    final barW = chartW / visible;
    final endIdx = n - 1 - offset;
    final i = (endIdx - (chartW - dx) / barW + 0.5).floor();
    return i.clamp(0, math.max(0, n - 1)).toInt();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    // New symbol/interval → reset zoom so the levels are in view.
    final k = '${s.symbol}|${s.interval}';
    if (k != _key) {
      _key = k;
      visible = s.mode == TradeMode.scalp ? 90 : 120;
      offset = -6;
      cross = null;
    }
    return LayoutBuilder(builder: (context, box) {
      _width = box.maxWidth;
      final n = s.candles.length;
      return Listener(
        onPointerSignal: (e) {
          if (e is PointerScrollEvent) {
            setState(() {
              visible = (visible * (e.scrollDelta.dy > 0 ? 1.1 : 0.9))
                  
                  .clamp(20.0, 400.0);
            });
          }
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onScaleStart: (d) {
            _startVisible = visible;
            _startOffset = offset;
            _startX = d.localFocalPoint.dx;
          },
          onScaleUpdate: (d) {
            setState(() {
              final chartW = _width - _ChartPainter.axisW;
              visible = (_startVisible / d.scale).clamp(20.0, 400.0);
              final barW = chartW / visible;
              offset = (_startOffset + (d.localFocalPoint.dx - _startX) / barW)
                  .clamp(-visible * 0.6, math.max(0, n - 20).toDouble());
            });
          },
          onTapUp: (d) => setState(() {
            final i = _indexAt(d.localPosition.dx);
            if (cross == i) {
              cross = null;
            } else {
              cross = i;
              crossY = d.localPosition.dy;
            }
          }),
          onLongPressStart: (d) => setState(() {
            cross = _indexAt(d.localPosition.dx);
            crossY = d.localPosition.dy;
          }),
          onLongPressMoveUpdate: (d) => setState(() {
            cross = _indexAt(d.localPosition.dx);
            crossY = d.localPosition.dy;
          }),
          onDoubleTap: _reset,
          child: RepaintBoundary(
            child: CustomPaint(
              size: Size(box.maxWidth, box.maxHeight),
              painter: _ChartPainter(
                state: s,
                visible: visible,
                offset: offset,
                cross: cross,
                crossY: crossY,
                version: s.lastUpdate,
              ),
            ),
          ),
        ),
      );
    });
  }
}

class _ChartPainter extends CustomPainter {
  static const axisW = 68.0;
  final AppState state;
  final double visible, offset;
  final int? cross;
  final double? crossY;
  final int version;

  _ChartPainter({
    required this.state,
    required this.visible,
    required this.offset,
    required this.cross,
    required this.crossY,
    required this.version,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final c = state.candles;
    final p = state.pack;
    canvas.drawRect(Offset.zero & size, Paint()..color = C.bg);
    if (c.length < 2 || p == null) {
      _text(canvas, state.loading ? 'Loading…' : (state.error ?? 'No data'),
          Offset(16, size.height / 2), C.dim, 15);
      return;
    }
    final dec = state.decimals;
    final chartW = size.width - axisW;
    final rsiH = size.height * 0.2;
    final priceH = size.height - rsiH - 18;
    final barW = chartW / visible;
    final endIdx = c.length - 1 - offset;
    final first = math.max(0, (endIdx - visible).floor());
    final last = math.min(c.length - 1, endIdx.ceil());
    if (last <= first) return;
    double x(int i) => chartW - (endIdx - i + 0.5) * barW;

    // ---- price range (always include trade levels so they are drawn) ----
    double lo = double.infinity, hi = -double.infinity;
    for (var i = first; i <= last; i++) {
      lo = math.min(lo, c[i].low);
      hi = math.max(hi, c[i].high);
    }
    final sug = state.suggestion;
    final levels = <(double, String, Color, bool)>[];
    if (sug != null) {
      final b = sug.bias.name;
      final dirTag = b == 'wait' ? 'IF ${sug.score >= 0 ? 'LONG' : 'SHORT'}' : '';
      levels.add((sug.entry, 'ENTRY $dirTag', C.text, true));
      levels.add((sug.stop, 'STOP', C.down, true));
      levels.add((sug.tp1, 'TP1', C.up, true));
      levels.add((sug.tp2, 'TP2', C.up, true));
    }
    for (final pos in state.positions.where((e) => e.symbol == state.symbol)) {
      levels.add((pos.entry, '${pos.side.name.toUpperCase()} ${pos.qty}',
          pos.side == Bias.long ? C.up : C.down, false));
      levels.add((pos.stop, 'POS SL', C.down, false));
      if (!pos.tp1Hit) levels.add((pos.tp1, 'POS TP1', C.up, false));
      levels.add((pos.tp2, 'POS TP2', C.up, false));
    }
    for (final l in levels) {
      lo = math.min(lo, l.$1);
      hi = math.max(hi, l.$1);
    }
    final pad = (hi - lo) * 0.06;
    lo -= pad;
    hi += pad;
    double y(double v) => priceH * (1 - (v - lo) / (hi - lo));

    // ---- grid + axis ----
    final grid = Paint()
      ..color = C.line
      ..strokeWidth = 1;
    for (var g = 0; g <= 5; g++) {
      final v = lo + (hi - lo) * g / 5;
      final yy = y(v);
      canvas.drawLine(Offset(0, yy), Offset(chartW, yy), grid);
      _text(canvas, v.toStringAsFixed(dec), Offset(chartW + 6, yy - 8), C.dim,
          11);
    }
    canvas.drawLine(Offset(chartW, 0), Offset(chartW, size.height), grid);

    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, chartW, size.height));

    // ---- Bollinger (swing) / VWAP (scalp) ----
    if (state.mode == TradeMode.swing) {
      _line(canvas, p.bbUp, first, last, x, y, C.purple.withValues(alpha: 0.5), 1);
      _line(canvas, p.bbLo, first, last, x, y, C.purple.withValues(alpha: 0.5), 1);
    } else {
      _line(canvas, p.vwap, first, last, x, y, C.purple, 1.4);
    }

    // ---- volume ----
    double maxV = 0;
    for (var i = first; i <= last; i++) {
      maxV = math.max(maxV, c[i].volume);
    }
    final volH = priceH * 0.16;
    for (var i = first; i <= last; i++) {
      final up = c[i].close >= c[i].open;
      final h = maxV == 0 ? 0.0 : c[i].volume / maxV * volH;
      canvas.drawRect(
          Rect.fromLTWH(x(i) - barW * 0.35, priceH - h, barW * 0.7, h),
          Paint()..color = (up ? C.up : C.down).withValues(alpha: 0.18));
    }

    // ---- candles ----
    final bodyW = math.max(1.0, barW * 0.7);
    for (var i = first; i <= last; i++) {
      final k = c[i];
      final up = k.close >= k.open;
      final paint = Paint()..color = up ? C.up : C.down;
      final cx = x(i);
      canvas.drawLine(Offset(cx, y(k.high)), Offset(cx, y(k.low)),
          paint..strokeWidth = math.max(1.0, barW * 0.1));
      final top = y(math.max(k.open, k.close));
      final bot = y(math.min(k.open, k.close));
      canvas.drawRect(
          Rect.fromLTRB(cx - bodyW / 2, top, cx + bodyW / 2, math.max(bot, top + 1)),
          paint);
    }

    // ---- EMAs ----
    _line(canvas, p.ema200, first, last, x, y, C.dim, 1.2);
    _line(canvas, p.emaSlow, first, last, x, y, C.blue, 1.6);
    _line(canvas, p.emaFast, first, last, x, y, C.accent, 1.6);

    // ---- signal flip markers ----
    for (final SignalMarker m in state.markers) {
      if (m.index < first || m.index > last) continue;
      final k = c[m.index];
      final long = m.bias == Bias.long;
      final cx = x(m.index);
      final yy = long ? y(k.low) + 10 : y(k.high) - 10;
      final s = math.max(5.0, math.min(9.0, barW * 0.6));
      final path = Path();
      if (long) {
        path
          ..moveTo(cx, yy)
          ..lineTo(cx - s, yy + s * 1.6)
          ..lineTo(cx + s, yy + s * 1.6);
      } else {
        path
          ..moveTo(cx, yy)
          ..lineTo(cx - s, yy - s * 1.6)
          ..lineTo(cx + s, yy - s * 1.6);
      }
      path.close();
      canvas.drawPath(path, Paint()..color = long ? C.up : C.down);
    }

    // ---- risk/reward zones for the current suggestion ----
    if (sug != null) {
      final x0 = x(last) - barW * 2;
      canvas.drawRect(
          Rect.fromLTRB(x0, y(math.max(sug.entry, sug.stop)), chartW,
              y(math.min(sug.entry, sug.stop))),
          Paint()..color = C.down.withValues(alpha: 0.10));
      canvas.drawRect(
          Rect.fromLTRB(x0, y(math.max(sug.entry, sug.tp2)), chartW,
              y(math.min(sug.entry, sug.tp2))),
          Paint()..color = C.up.withValues(alpha: 0.08));
    }
    canvas.restore();

    // ---- support / resistance from swing clusters ----
    final lvs = state.levels;
    if (lvs != null) {
      var k = 1;
      for (final v in lvs.supports) {
        if (v > lo && v < hi) {
          _dashed(canvas, Offset(0, y(v)), Offset(chartW, y(v)),
              C.blue.withValues(alpha: 0.7), 1);
          _text(canvas, 'S$k ${v.toStringAsFixed(dec)}', Offset(6, y(v) - 15),
              C.blue, 10.5);
        }
        k++;
      }
      k = 1;
      for (final v in lvs.resistances) {
        if (v > lo && v < hi) {
          _dashed(canvas, Offset(0, y(v)), Offset(chartW, y(v)),
              C.purple.withValues(alpha: 0.7), 1);
          _text(canvas, 'R$k ${v.toStringAsFixed(dec)}', Offset(6, y(v) - 15),
              C.purple, 10.5);
        }
        k++;
      }
    }

    // ---- level lines with right-side tags ----
    for (final l in levels) {
      final yy = y(l.$1);
      _dashed(canvas, Offset(0, yy), Offset(chartW, yy), l.$3, l.$4 ? 1.2 : 1.6);
      _tag(canvas, '${l.$2} ${l.$1.toStringAsFixed(dec)}', chartW - 4, yy, l.$3,
          rightAlign: true);
    }

    // ---- last price tag ----
    final lp = c.last.close;
    final lpUp = c.last.close >= c.last.open;
    final ly = y(lp);
    canvas.drawRect(Rect.fromLTWH(chartW, ly - 10, axisW, 20),
        Paint()..color = lpUp ? C.up : C.down);
    _text(canvas, lp.toStringAsFixed(dec), Offset(chartW + 5, ly - 8), C.bg, 11,
        bold: true);

    // ---- RSI panel ----
    final rTop = priceH + 18;
    double ry(double v) => rTop + rsiH * (1 - v / 100);
    canvas.drawLine(Offset(0, rTop), Offset(size.width, rTop), grid);
    for (final g in [30.0, 50.0, 70.0]) {
      _dashed(canvas, Offset(0, ry(g)), Offset(chartW, ry(g)),
          g == 50 ? C.line : C.dim.withValues(alpha: 0.5), 1);
      _text(canvas, g.toStringAsFixed(0), Offset(chartW + 6, ry(g) - 7), C.dim, 10);
    }
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, rTop, chartW, rsiH));
    _line(canvas, p.rsi, first, last, x, ry, C.purple, 1.4);
    canvas.restore();
    final rNow = p.rsi.last;
    _text(canvas, 'RSI ${rNow.isNaN ? '—' : rNow.toStringAsFixed(1)}',
        Offset(6, rTop + 4), C.dim, 11);

    // ---- legend ----
    _text(
        canvas,
        'EMA${p.fastP}  EMA${p.slowP}  EMA200  ${state.mode == TradeMode.scalp ? 'VWAP' : 'BB'}',
        const Offset(8, 6),
        C.dim,
        11);

    // ---- crosshair ----
    final ci = cross;
    if (ci != null && ci >= first && ci <= last) {
      final k = c[ci];
      final cx = x(ci);
      final ch = Paint()
        ..color = C.text.withValues(alpha: 0.5)
        ..strokeWidth = 1;
      canvas.drawLine(Offset(cx, 0), Offset(cx, size.height), ch);
      final cy = crossY;
      if (cy != null && cy < priceH) {
        canvas.drawLine(Offset(0, cy), Offset(chartW, cy), ch);
        final v = lo + (1 - cy / priceH) * (hi - lo);
        canvas.drawRect(Rect.fromLTWH(chartW, cy - 10, axisW, 20),
            Paint()..color = C.line);
        _text(canvas, v.toStringAsFixed(dec), Offset(chartW + 5, cy - 8), C.text,
            11);
      }
      final t = DateTime.fromMillisecondsSinceEpoch(k.openTime);
      final ts =
          '${t.day}/${t.month} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
      final chg = (k.close - k.open) / k.open * 100;
      final r = p.rsi[ci];
      final info = '$ts  O ${k.open.toStringAsFixed(dec)}  H ${k.high.toStringAsFixed(dec)}  '
          'L ${k.low.toStringAsFixed(dec)}  C ${k.close.toStringAsFixed(dec)}  '
          '${chg >= 0 ? '+' : ''}${chg.toStringAsFixed(2)}%  RSI ${r.isNaN ? '—' : r.toStringAsFixed(0)}';
      final tp = _painter(info, C.text, 12);
      canvas.drawRect(Rect.fromLTWH(4, 24, tp.width + 12, tp.height + 8),
          Paint()..color = C.panel.withValues(alpha: 0.95));
      tp.paint(canvas, const Offset(10, 28));
    }
  }

  void _line(Canvas canvas, List<double> v, int a, int b,
      double Function(int) x, double Function(double) y, Color col, double w) {
    final path = Path();
    var started = false;
    for (var i = a; i <= b && i < v.length; i++) {
      if (v[i].isNaN) continue;
      final o = Offset(x(i), y(v[i]));
      if (!started) {
        path.moveTo(o.dx, o.dy);
        started = true;
      } else {
        path.lineTo(o.dx, o.dy);
      }
    }
    canvas.drawPath(
        path,
        Paint()
          ..color = col
          ..strokeWidth = w
          ..style = PaintingStyle.stroke);
  }

  void _dashed(Canvas canvas, Offset a, Offset b, Color col, double w) {
    final p = Paint()
      ..color = col
      ..strokeWidth = w;
    const dash = 6.0, gap = 4.0;
    var xx = a.dx;
    while (xx < b.dx) {
      canvas.drawLine(Offset(xx, a.dy), Offset(math.min(xx + dash, b.dx), a.dy), p);
      xx += dash + gap;
    }
  }

  void _tag(Canvas canvas, String s, double right, double yy, Color col,
      {bool rightAlign = false}) {
    final tp = _painter(s, C.bg, 11, bold: true);
    final w = tp.width + 10;
    final rect = Rect.fromLTWH(right - w, yy - 9, w, 18);
    canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(3)),
        Paint()..color = col);
    tp.paint(canvas, Offset(rect.left + 5, yy - tp.height / 2));
  }

  TextPainter _painter(String s, Color col, double size, {bool bold = false}) =>
      TextPainter(
        text: TextSpan(
            text: s,
            style: TextStyle(
                color: col,
                fontSize: size,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
                fontFeatures: tnum)),
        textDirection: TextDirection.ltr,
      )..layout();

  void _text(Canvas canvas, String s, Offset o, Color col, double size,
      {bool bold = false}) {
    _painter(s, col, size, bold: bold).paint(canvas, o);
  }

  @override
  bool shouldRepaint(covariant _ChartPainter old) => true;
}
