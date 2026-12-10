import 'dart:math' as math;

import 'package:drew_trader/engine/indicators.dart';
import 'package:drew_trader/engine/risk.dart';
import 'package:drew_trader/engine/signal_engine.dart';
import 'package:drew_trader/models.dart';
import 'package:flutter_test/flutter_test.dart';

List<Candle> trend(int n, double start, double step, {int seed = 1}) {
  final rnd = math.Random(seed);
  final out = <Candle>[];
  var p = start;
  for (var i = 0; i < n; i++) {
    final o = p;
    p = p + step + (rnd.nextDouble() - 0.5) * step.abs() * 2;
    final h = math.max(o, p) + step.abs();
    final l = math.min(o, p) - step.abs();
    out.add(Candle(i * 60000, o, h, l, p, 100 + rnd.nextDouble() * 50));
  }
  return out;
}

void main() {
  test('EMA and RSI are defined after warm-up', () {
    final c = trend(300, 100, 0.2);
    final e = Ind.ema(Ind.closes(c), 21);
    expect(e[19].isNaN, true);
    expect(e[25].isNaN, false);
    final r = Ind.rsi(Ind.closes(c));
    expect(r.last, greaterThan(50));
  });

  test('uptrend gives a LONG, downtrend a SHORT', () {
    for (final (step, want) in [(0.3, Bias.long), (-0.3, Bias.short)]) {
      final c = trend(500, 300, step);
      final h = trend(300, 300, step * 15);
      final eng = SignalEngine(
        mode: TradeMode.scalp,
        ltf: IndicatorPack.build(c, TradeMode.scalp),
        htf: IndicatorPack.build(h, TradeMode.scalp),
      );
      final s = eng.suggest();
      expect(s.bias, want);
      if (want == Bias.long) {
        expect(s.stop, lessThan(s.entry));
        expect(s.tp1, greaterThan(s.entry));
      } else {
        expect(s.stop, greaterThan(s.entry));
        expect(s.tp1, lessThan(s.entry));
      }
    }
  });

  test('sizer risks the budget and respects step size', () {
    final rs = RiskSettings(accountSize: 100, riskPct: 1, leverage: 10);
    const rules = SymbolRules('BTCUSDT', 0.001, 0.001, 0.1, 5);
    final r = PositionSizer.size(
        side: Bias.long, entry: 60000, stop: 59700, rs: rs, rules: rules);
    // $1 risk / $300 stop = 0.0033 -> below min qty 0.001? no: 0.003
    expect(r.sized, true);
    expect(r.qty, 0.003);
    expect(r.riskUsd, closeTo(0.9, 1e-9));
  });

  test('circuit breaker halts after daily loss', () {
    final rs = RiskSettings(accountSize: 100, maxDailyLossPct: 3);
    final now = DateTime.now().millisecondsSinceEpoch;
    final j = [
      JournalEntry(
          symbol: 'BTCUSDT',
          side: Bias.long,
          entry: 1,
          exit: 1,
          qty: 1,
          pnl: -3.5,
          openedAt: now,
          closedAt: now,
          exitReason: 'Stop loss',
          mode: TradeMode.scalp,
          exec: ExecMode.paper),
    ];
    expect(CircuitBreaker.check(j, rs).state, BreakerState.halted);
  });

  test('exit manager hits TP1 then moves stop to breakeven', () {
    final rs = RiskSettings();
    const rules = SymbolRules('X', 0.001, 0.001, 0.01, 5);
    final p = Position(
        id: '1',
        symbol: 'X',
        side: Bias.long,
        qty: 0.01,
        entry: 100,
        stop: 99,
        tp1: 101.5,
        tp2: 102.5,
        leverage: 5,
        openedAt: DateTime.now().millisecondsSinceEpoch,
        mode: TradeMode.scalp,
        exec: ExecMode.paper);
    final a = ExitManager.evaluate(p, 101.6, 100.5, 101.4, rs, rules);
    expect(a.kind, ExitKind.tp1Partial);
    expect(p.stop, 100);
  });
}
