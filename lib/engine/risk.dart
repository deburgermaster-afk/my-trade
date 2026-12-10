import 'dart:math' as math;

import '../models.dart';

// ---------------------------------------------------------------------------
// Position sizer — adapted from futures-position-sizer for USDT-M linear
// perpetuals (1 contract = 1 unit of base asset, so $/point = qty).
// ---------------------------------------------------------------------------

class SizeResult {
  final bool sized;
  final double qty, notional, margin, riskUsd, riskPct, liqPrice;
  final String? noTradeReason;
  final List<String> warnings;
  const SizeResult({
    required this.sized,
    required this.qty,
    required this.notional,
    required this.margin,
    required this.riskUsd,
    required this.riskPct,
    required this.liqPrice,
    this.noTradeReason,
    this.warnings = const [],
  });
}

class PositionSizer {
  static const maintMarginRate = 0.004; // tier-1 approx for majors

  static SizeResult size({
    required Bias side,
    required double entry,
    required double stop,
    required RiskSettings rs,
    required SymbolRules rules,
  }) {
    final warns = <String>[];
    SizeResult none(String why) => SizeResult(
        sized: false,
        qty: 0,
        notional: 0,
        margin: 0,
        riskUsd: 0,
        riskPct: 0,
        liqPrice: 0,
        noTradeReason: why,
        warnings: warns);

    if (side == Bias.wait) return none('No direction');
    final dist = (entry - stop).abs();
    if (dist <= 0) return none('Stop equals entry');
    if ((side == Bias.long && stop >= entry) ||
        (side == Bias.short && stop <= entry)) {
      return none('Stop is on the wrong side of entry');
    }
    final budget = rs.accountSize * rs.riskPct / 100;
    var qty = rules.roundQty(budget / dist);

    final maxNotional = rs.accountSize * rs.leverage * rs.maxNotionalPct / 100;
    if (qty * entry > maxNotional) {
      qty = rules.roundQty(maxNotional / entry);
      warns.add('Size capped by leverage/margin — actual risk is below budget');
    }
    if (qty < rules.minQty || qty <= 0) {
      return none('Risk budget \$${budget.toStringAsFixed(2)} buys less than '
          'the minimum qty ${rules.minQty}. Skip it, or pick a cheaper coin.');
    }
    final notional = qty * entry;
    if (notional < rules.minNotional) {
      return none('Order value \$${notional.toStringAsFixed(2)} is below '
          'Binance minimum \$${rules.minNotional.toStringAsFixed(0)}');
    }
    final riskUsd = qty * dist;
    final riskPct = riskUsd / rs.accountSize * 100;
    if (rs.riskPct > 2) warns.add('Risk above the 2% guideline');

    final lev = rs.leverage.toDouble();
    final liq = side == Bias.long
        ? entry * (1 - 1 / lev + maintMarginRate)
        : entry * (1 + 1 / lev - maintMarginRate);
    if ((side == Bias.long && liq >= stop) ||
        (side == Bias.short && liq <= stop)) {
      warns.add('Estimated liquidation (${liq.toStringAsFixed(rules.priceDecimals)}) '
          'is before your stop — lower leverage');
    }
    return SizeResult(
      sized: true,
      qty: qty,
      notional: notional,
      margin: notional / lev,
      riskUsd: riskUsd,
      riskPct: riskPct,
      liqPrice: liq,
      warnings: warns,
    );
  }
}

// ---------------------------------------------------------------------------
// Circuit breaker — from drawdown-circuit-breaker (daily loss + losing streak).
// ---------------------------------------------------------------------------

enum BreakerState { allowed, cooldown, halted }

class BreakerResult {
  final BreakerState state;
  final String message;
  final double todayPnl;
  final DateTime? until;
  const BreakerResult(this.state, this.message, this.todayPnl, [this.until]);
}

class CircuitBreaker {
  static BreakerResult check(List<JournalEntry> journal, RiskSettings rs,
      {DateTime? now}) {
    final t = now ?? DateTime.now();
    final dayStart = DateTime(t.year, t.month, t.day);
    final today = journal
        .where((j) =>
            DateTime.fromMillisecondsSinceEpoch(j.closedAt).isAfter(dayStart))
        .fold<double>(0, (a, j) => a + j.pnl);
    final limit = rs.accountSize * rs.maxDailyLossPct / 100;
    if (today <= -limit) {
      return BreakerResult(
          BreakerState.halted,
          'Daily loss limit hit (\$${today.toStringAsFixed(2)} ≤ −\$${limit.toStringAsFixed(2)}). '
          'No new trades until tomorrow.',
          today,
          dayStart.add(const Duration(days: 1)));
    }
    final sorted = [...journal]..sort((a, b) => b.closedAt.compareTo(a.closedAt));
    if (sorted.length >= rs.losingStreakN &&
        sorted.take(rs.losingStreakN).every((j) => j.pnl < 0)) {
      final last = DateTime.fromMillisecondsSinceEpoch(sorted.first.closedAt);
      final until = last.add(Duration(minutes: rs.cooldownMinutes));
      if (t.isBefore(until)) {
        return BreakerResult(
            BreakerState.cooldown,
            '${rs.losingStreakN} losses in a row — cooldown to stop revenge trading.',
            today,
            until);
      }
    }
    return BreakerResult(BreakerState.allowed, 'Trading allowed', today);
  }
}

// ---------------------------------------------------------------------------
// Pre-trade discipline gate — from pre-trade-discipline-gate.
// ---------------------------------------------------------------------------

enum GateDecision { go, review, noGo }

class GateResult {
  final GateDecision decision;
  final List<String> blocks; // NO_GO reasons
  final List<String> reviews; // REVIEW reasons
  const GateResult(this.decision, this.blocks, this.reviews);
}

class DisciplineGate {
  static GateResult check({
    required Bias side,
    required Suggestion? sug,
    required SizeResult size,
    required BreakerResult breaker,
    required bool hasOpenOnSymbol,
    required bool planConfirmed,
    required bool notRevenge,
  }) {
    final blocks = <String>[], reviews = <String>[];
    if (breaker.state == BreakerState.halted) blocks.add(breaker.message);
    if (breaker.state == BreakerState.cooldown) blocks.add(breaker.message);
    if (!size.sized) blocks.add(size.noTradeReason ?? 'Not sized');
    if (sug == null) {
      reviews.add('No signal loaded yet');
    } else if (sug.bias == Bias.wait) {
      reviews.add('Signal says WAIT — you are trading without confluence');
    } else if (sug.bias != side) {
      reviews.add('You are going ${side.name.toUpperCase()} against a '
          '${sug.bias.name.toUpperCase()} signal');
    }
    if (hasOpenOnSymbol) reviews.add('You already have a position on this symbol');
    if (!planConfirmed) reviews.add('Tick: entry, stop and targets are my plan');
    if (!notRevenge) reviews.add('Tick: this is not a revenge / FOMO trade');
    for (final w in size.warnings) {
      if (w.contains('liquidation')) reviews.add(w);
    }
    final d = blocks.isNotEmpty
        ? GateDecision.noGo
        : reviews.isNotEmpty
            ? GateDecision.review
            : GateDecision.go;
    return GateResult(d, blocks, reviews);
  }
}

// ---------------------------------------------------------------------------
// Exit manager — from exit-manager, extended to shorts + partial TP.
// ---------------------------------------------------------------------------

enum ExitKind { none, stop, tp1Partial, tp2, trail, timeout }

class ExitAction {
  final ExitKind kind;
  final double qty; // qty to close
  final double price;
  final String reason;
  const ExitAction(this.kind, this.qty, this.price, this.reason);
  static const none = ExitAction(ExitKind.none, 0, 0, '');
}

class ExitManager {
  /// Evaluate a position against the latest bar's high/low/close.
  /// Mutates [p.highest], [p.stop] and [p.tp1Hit] for trailing logic.
  static ExitAction evaluate(Position p, double high, double low, double close,
      RiskSettings rs, SymbolRules rules,
      {DateTime? now}) {
    final long = p.side == Bias.long;
    final risk = (p.entry - (p.tp1Hit ? p.entry : p.stop)).abs();
    final origRisk = (p.tp1 - p.entry).abs() /
        (p.mode == TradeMode.scalp ? 1.5 : 2.0); // R used when created

    // Update best price
    p.highest = long ? math.max(p.highest, high) : math.min(p.highest, low);

    // 1. Stop (incl. breakeven / trailed stop)
    if ((long && low <= p.stop) || (!long && high >= p.stop)) {
      final why = p.tp1Hit ? 'Trailing / breakeven stop' : 'Stop loss';
      return ExitAction(
          p.tp1Hit ? ExitKind.trail : ExitKind.stop, p.qty, p.stop, why);
    }
    // 2. TP2 — close the rest
    if ((long && high >= p.tp2) || (!long && low <= p.tp2)) {
      return ExitAction(ExitKind.tp2, p.qty, p.tp2, 'Take profit 2');
    }
    // 3. TP1 — close half, stop to breakeven
    if (!p.tp1Hit && ((long && high >= p.tp1) || (!long && low <= p.tp1))) {
      final half = rules.roundQty(p.qty / 2);
      p.tp1Hit = true;
      p.stop = rules.roundPrice(p.entry);
      if (half >= rules.minQty && half < p.qty) {
        return ExitAction(ExitKind.tp1Partial, half, p.tp1,
            'Take profit 1 — half closed, stop moved to breakeven');
      }
    }
    // 4. Trail after TP1 by one original R
    if (p.tp1Hit && origRisk > 0) {
      final trail = long ? p.highest - origRisk : p.highest + origRisk;
      if ((long && trail > p.stop) || (!long && trail < p.stop)) {
        p.stop = rules.roundPrice(trail);
      }
    }
    // 5. Timeout — stale trade with < 0.5R progress
    final t = now ?? DateTime.now();
    final age = t.difference(DateTime.fromMillisecondsSinceEpoch(p.openedAt));
    final limit = p.mode == TradeMode.scalp
        ? Duration(minutes: rs.scalpTimeoutMin)
        : Duration(hours: rs.swingTimeoutHours);
    final progress = long ? close - p.entry : p.entry - close;
    if (age > limit && progress < 0.5 * (risk == 0 ? origRisk : risk)) {
      return ExitAction(ExitKind.timeout, p.qty, close,
          'Timeout — no progress after ${p.mode == TradeMode.scalp ? '${rs.scalpTimeoutMin} min' : '${rs.swingTimeoutHours} h'}');
    }
    return ExitAction.none;
  }
}

// ---------------------------------------------------------------------------
// Performance stats — weekly-performance-digest style.
// ---------------------------------------------------------------------------

class Stats {
  final int trades, wins;
  final double net, avgWin, avgLoss, profitFactor, expectancy;
  const Stats(this.trades, this.wins, this.net, this.avgWin, this.avgLoss,
      this.profitFactor, this.expectancy);

  double get winRate => trades == 0 ? 0 : wins / trades * 100;

  static Stats of(List<JournalEntry> j) {
    if (j.isEmpty) return const Stats(0, 0, 0, 0, 0, 0, 0);
    final w = j.where((e) => e.pnl > 0).toList();
    final l = j.where((e) => e.pnl <= 0).toList();
    final gw = w.fold<double>(0, (a, e) => a + e.pnl);
    final gl = l.fold<double>(0, (a, e) => a + e.pnl).abs();
    return Stats(
      j.length,
      w.length,
      gw - gl,
      w.isEmpty ? 0 : gw / w.length,
      l.isEmpty ? 0 : gl / l.length,
      gl == 0 ? (gw > 0 ? 99 : 0) : gw / gl,
      (gw - gl) / j.length,
    );
  }
}
