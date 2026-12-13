import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../engine/risk.dart';
import '../models.dart';
import '../state/app_state.dart';
import 'home_page.dart' show TapText;
import 'theme.dart';

// ---------------------------------------------------------------------------
// shared bits
// ---------------------------------------------------------------------------

class KV extends StatelessWidget {
  final String k;
  final String v;
  final Color? color;
  final String? sub;
  const KV(this.k, this.v, {super.key, this.color, this.sub});

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: C.line, width: 0.6))),
        child: Row(children: [
          Text(k, style: const TextStyle(color: C.dim, fontSize: 14)),
          const Spacer(),
          if (sub != null)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Text(sub!, style: mono(12, color: C.dim)),
            ),
          Text(v, style: mono(15, color: color ?? C.text)),
        ]),
      );
}

class SectionTitle extends StatelessWidget {
  final String t;
  const SectionTitle(this.t, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
        child: Text(t,
            style: const TextStyle(
                color: C.dim,
                fontSize: 12,
                letterSpacing: 1.2,
                fontWeight: FontWeight.w600)),
      );
}

class Bullet extends StatelessWidget {
  final String t;
  final Color color;
  const Bullet(this.t, {super.key, this.color = C.text});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.only(top: 7, right: 10),
            child: Container(width: 5, height: 5, color: color),
          ),
          Expanded(
              child: Text(t, style: TextStyle(color: color, fontSize: 14.5))),
        ]),
      );
}

class BigButton extends StatelessWidget {
  final String label;
  final Color color;
  final VoidCallback? onTap;
  final bool outline;
  const BigButton(this.label,
      {super.key, required this.color, this.onTap, this.outline = false});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: SizedBox(
          height: 58,
          width: double.infinity,
          child: outline
              ? OutlinedButton(
                  onPressed: onTap,
                  style: OutlinedButton.styleFrom(
                      side: BorderSide(color: color, width: 1.5),
                      foregroundColor: color,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(6))),
                  child: Text(label,
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w700)),
                )
              : FilledButton(
                  onPressed: onTap,
                  style: FilledButton.styleFrom(
                      backgroundColor: color,
                      foregroundColor: C.bg,
                      disabledBackgroundColor: C.line,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(6))),
                  child: Text(label,
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w800)),
                ),
        ),
      );
}

String pct(double from, double to) {
  final p = (to - from) / from * 100;
  return '${p >= 0 ? '+' : ''}${p.toStringAsFixed(2)}%';
}

// ---------------------------------------------------------------------------
// SIGNAL
// ---------------------------------------------------------------------------

class SignalPanel extends StatelessWidget {
  final AppState state;
  final ValueChanged<Bias> onUse;
  const SignalPanel({super.key, required this.state, required this.onUse});

  @override
  Widget build(BuildContext context) {
    final s = state.suggestion;
    if (s == null) {
      return Center(
          child: Text(state.loading ? 'Reading the market…' : 'No signal yet',
              style: const TextStyle(color: C.dim)));
    }
    final col = biasColor(s.bias.name);
    final dec = state.decimals;
    final rg = state.regime;
    final word = s.bias == Bias.wait ? 'WAIT' : s.bias.name.toUpperCase();
    final age = DateTime.now()
        .difference(DateTime.fromMillisecondsSinceEpoch(state.lastUpdate))
        .inSeconds;
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(word,
                style: TextStyle(
                    color: col,
                    fontSize: 40,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1)),
            const SizedBox(width: 14),
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                  'score ${s.score >= 0 ? '+' : ''}${s.score}   confidence ${s.confidence}',
                  style: mono(13, color: C.dim)),
            ),
          ]),
        ),
        // score bar: -100 .. +100
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: LayoutBuilder(builder: (c, b) {
            final w = b.maxWidth;
            final mid = w / 2;
            final len = (s.score.abs() / 100) * mid;
            return SizedBox(
              height: 8,
              child: Stack(children: [
                Container(color: C.line),
                Positioned(
                    left: s.score >= 0 ? mid : mid - len,
                    width: len,
                    top: 0,
                    bottom: 0,
                    child: Container(color: s.score >= 0 ? C.up : C.down)),
                Positioned(
                    left: mid - 0.5,
                    width: 1,
                    top: 0,
                    bottom: 0,
                    child: Container(color: C.text)),
                Positioned(
                    left: mid + mid * 0.35 - 0.5,
                    width: 1,
                    top: 0,
                    bottom: 0,
                    child: Container(color: C.dim)),
                Positioned(
                    left: mid - mid * 0.35 - 0.5,
                    width: 1,
                    top: 0,
                    bottom: 0,
                    child: Container(color: C.dim)),
              ]),
            );
          }),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
              '${state.symbol} · ${state.interval} · ${state.mode.name} · updated ${age}s ago',
              style: mono(12, color: C.dim)),
        ),
        if (s.verdict.isNotEmpty)
          Container(
            margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                border: Border(left: BorderSide(color: col, width: 4)),
                color: col.withValues(alpha: 0.07)),
            child: Text(s.verdict,
                style: const TextStyle(fontSize: 14.5, height: 1.45)),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: Row(children: [
            _ScoreChip('Chart', s.techScore),
            const SizedBox(width: 18),
            _ScoreChip('Intel', s.intelScore),
            const SizedBox(width: 18),
            _ScoreChip('Final', s.score),
          ]),
        ),
        SectionTitle(s.bias == Bias.wait
            ? 'LEVELS IF IT TRIGGERS (${s.score >= 0 ? 'LONG' : 'SHORT'} SIDE)'
            : 'PLAN'),
        KV('Entry', s.entry.toStringAsFixed(dec)),
        KV('Stop loss', s.stop.toStringAsFixed(dec),
            color: C.down, sub: pct(s.entry, s.stop)),
        KV('Take profit 1 · ${s.rr1.toStringAsFixed(1)}R',
            s.tp1.toStringAsFixed(dec),
            color: C.up, sub: pct(s.entry, s.tp1)),
        KV('Take profit 2 · ${s.rr2.toStringAsFixed(1)}R',
            s.tp2.toStringAsFixed(dec),
            color: C.up, sub: pct(s.entry, s.tp2)),
        if (s.bias != Bias.wait) ...[
          const SizedBox(height: 8),
          BigButton(
            'USE THIS ${word} PLAN',
            color: col,
            onTap: () => onUse(s.bias),
          ),
        ],
        const SectionTitle('CHART (technical)'),
        for (final r in s.reasons) Bullet(r),
        for (final g in const [
          'Flow',
          'Derivatives',
          'Order book',
          'Structure',
          'Sentiment'
        ])
          if (s.factors.any((f) => f.group == g)) ...[
            SectionTitle(switch (g) {
              'Flow' => 'ACCUMULATION / DISTRIBUTION',
              'Derivatives' => 'FUTURES POSITIONING',
              'Order book' => 'ORDER BOOK',
              'Structure' => 'STRUCTURE & PATTERNS',
              _ => 'SENTIMENT & NEWS',
            }),
            for (final f in s.factors.where((f) => f.group == g))
              _FactorRow(f),
          ],
        if (s.supports.isNotEmpty || s.resistances.isNotEmpty) ...[
          const SectionTitle('KEY LEVELS'),
          for (var i = 0; i < s.resistances.length; i++)
            KV('Resistance R${i + 1}', s.resistances[i].toStringAsFixed(dec),
                color: C.purple, sub: pct(s.entry, s.resistances[i])),
          for (var i = 0; i < s.supports.length; i++)
            KV('Support S${i + 1}', s.supports[i].toStringAsFixed(dec),
                color: C.blue, sub: pct(s.entry, s.supports[i])),
        ],
        if (s.warnings.isNotEmpty) const SectionTitle('WATCH OUT'),
        for (final w in s.warnings) Bullet(w, color: C.accent),
        if (rg != null) ...[
          SectionTitle('MARKET REGIME · ${rg.zone}  ${rg.score}/100'),
          for (final e in rg.components.entries)
            _Meter(label: e.key, value: e.value),
        ],
        if (state.intel.news.isNotEmpty) ...[
          const SectionTitle('LATEST HEADLINES'),
          for (final n in state.intel.news.take(12)) _NewsRow(n),
        ],
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 20, 16, 0),
          child: Text(
            'Suggestions are rule-based readings of the chart, not financial '
            'advice. Futures with leverage can lose more than you expect — '
            'size small and keep the stop.',
            style: TextStyle(color: C.dim, fontSize: 12.5, height: 1.4),
          ),
        ),
      ],
    );
  }
}

class _Meter extends StatelessWidget {
  final String label;
  final int value;
  const _Meter({required this.label, required this.value});
  @override
  Widget build(BuildContext context) {
    final col = value >= 70
        ? C.up
        : value >= 40
            ? C.accent
            : C.down;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
      child: Row(children: [
        SizedBox(
            width: 96,
            child: Text(label,
                style: const TextStyle(color: C.dim, fontSize: 14))),
        Expanded(
          child: ClipRect(
            child: SizedBox(
              height: 6,
              child: Stack(children: [
                Container(color: C.line),
                FractionallySizedBox(
                    widthFactor: value / 100,
                    child: Container(color: col)),
              ]),
            ),
          ),
        ),
        SizedBox(
            width: 40,
            child: Text('$value',
                textAlign: TextAlign.right, style: mono(14, color: col))),
      ]),
    );
  }
}

class _ScoreChip extends StatelessWidget {
  final String label;
  final int v;
  const _ScoreChip(this.label, this.v);
  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: C.dim, fontSize: 12)),
          Text('${v > 0 ? '+' : ''}$v',
              style: mono(18,
                  color: v > 0
                      ? C.up
                      : v < 0
                          ? C.down
                          : C.dim,
                  w: FontWeight.w700)),
        ],
      );
}

class _FactorRow extends StatelessWidget {
  final Factor f;
  const _FactorRow(this.f);
  @override
  Widget build(BuildContext context) {
    final col = f.points > 0
        ? C.up
        : f.points < 0
            ? C.down
            : C.dim;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 40,
          child: Text(f.points == 0 ? '·' : '${f.points > 0 ? '+' : ''}${f.points}',
              style: mono(14, color: col, w: FontWeight.w700)),
        ),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(f.name, style: TextStyle(color: col == C.dim ? C.text : col, fontSize: 14.5, fontWeight: FontWeight.w600)),
            Text(f.detail, style: const TextStyle(color: C.dim, fontSize: 13, height: 1.35)),
          ]),
        ),
      ]),
    );
  }
}

class _NewsRow extends StatelessWidget {
  final NewsItem n;
  const _NewsRow(this.n);
  @override
  Widget build(BuildContext context) {
    final col = n.sentiment > 0
        ? C.up
        : n.sentiment < 0
            ? C.down
            : C.dim;
    final ago = DateTime.now().toUtc().difference(n.time);
    final when = ago.inMinutes < 60 ? '${ago.inMinutes}m' : '${ago.inHours}h';
    return InkWell(
      onTap: () => launchUrl(Uri.parse(n.link), mode: LaunchMode.externalApplication),
      child: Container(
        constraints: const BoxConstraints(minHeight: kTap),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.only(top: 6, right: 10),
            child: Container(width: 6, height: 6, color: col),
          ),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(n.title, style: TextStyle(fontSize: 14, color: n.relevant ? C.text : C.dim)),
              Text('${n.source} · $when ago${n.relevant ? ' · about this coin' : ''}',
                  style: const TextStyle(color: C.dim, fontSize: 12)),
            ]),
          ),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// TRADE
// ---------------------------------------------------------------------------

class TradePanel extends StatefulWidget {
  final AppState state;
  final Bias? preset;
  const TradePanel({super.key, required this.state, this.preset});

  @override
  State<TradePanel> createState() => _TradePanelState();
}

class _TradePanelState extends State<TradePanel> {
  late Bias side;
  bool plan = false;
  bool notRevenge = false;

  @override
  void initState() {
    super.initState();
    final b = widget.preset ?? widget.state.suggestion?.bias ?? Bias.long;
    side = b == Bias.wait ? Bias.long : b;
  }

  Future<bool> _confirm(String title, List<String> lines,
      {String ok = 'Proceed', Color okColor = C.accent}) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: C.panel,
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final l in lines)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(l, style: const TextStyle(fontSize: 15)),
                ),
            ],
          ),
        ),
        actions: [
          SizedBox(
            height: kTap,
            child: TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Cancel')),
          ),
          SizedBox(
            height: kTap,
            child: FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: okColor, foregroundColor: C.bg),
                onPressed: () => Navigator.pop(c, true),
                child: Text(ok)),
          ),
        ],
      ),
    );
    return r == true;
  }

  Future<void> _submit(SizeResult size, GateResult gate) async {
    final s = widget.state;
    final dec = s.decimals;
    final stop = s.lastPrice - (side == Bias.long ? 1 : -1) *
        (s.suggestion?.riskPerUnit ?? 0);
    if (gate.decision == GateDecision.review) {
      final ok = await _confirm('Review before entry', [
        ...gate.reviews.map((e) => '• $e'),
        '',
        'Proceed anyway?'
      ]);
      if (!ok) return;
    }
    if (s.exec == ExecMode.live) {
      final ok = await _confirm(
        'Place a LIVE order?',
        [
          '${side.name.toUpperCase()} ${size.qty} ${s.symbol} at market',
          'Stop ≈ ${stop.toStringAsFixed(dec)}  ·  risk ${fmtUsd(size.riskUsd)}',
          'Margin ${fmtUsd(size.margin)} at ${s.risk.leverage}x',
          'This uses real money on your Binance account.',
        ],
        ok: 'Place live order',
        okColor: C.down,
      );
      if (!ok) return;
    }
    final err = await s.openTrade(side);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(err ??
            '${s.exec.name.toUpperCase()} ${side.name.toUpperCase()} opened — stop and targets set')));
    if (err == null) {
      setState(() {
        plan = false;
        notRevenge = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final sug = s.suggestion;
    if (sug == null) {
      return const Center(
          child: Text('Waiting for data…', style: TextStyle(color: C.dim)));
    }
    final dec = s.decimals;
    final size = s.sizeFor(side);
    final entry = s.lastPrice;
    final dist = sug.riskPerUnit;
    final stop = side == Bias.long ? entry - dist : entry + dist;
    final (tp1, tp2) = s.targetsFor(side, entry, stop);
    final gate = s.gateFor(side, size, plan: plan, notRevenge: notRevenge);
    final gateCol = switch (gate.decision) {
      GateDecision.go => C.up,
      GateDecision.review => C.accent,
      GateDecision.noGo => C.down,
    };
    final gateWord = switch (gate.decision) {
      GateDecision.go => 'GO',
      GateDecision.review => 'REVIEW',
      GateDecision.noGo => 'NO-GO',
    };
    final base = s.symbol.replaceAll('USDT', '');

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
          child: Row(children: [
            Expanded(
              child: _SideButton(
                label: 'LONG',
                color: C.up,
                selected: side == Bias.long,
                onTap: () => setState(() => side = Bias.long),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _SideButton(
                label: 'SHORT',
                color: C.down,
                selected: side == Bias.short,
                onTap: () => setState(() => side = Bias.short),
              ),
            ),
          ]),
        ),
        if (sug.bias != Bias.wait && sug.bias != side)
          Bullet('Signal is ${sug.bias.name.toUpperCase()} — you picked the other side',
              color: C.accent),
        const SectionTitle('LEVELS'),
        KV('Entry (market)', entry.toStringAsFixed(dec)),
        KV('Stop loss', stop.toStringAsFixed(dec),
            color: C.down, sub: pct(entry, stop)),
        KV('TP1 · half off, stop → breakeven', tp1.toStringAsFixed(dec),
            color: C.up, sub: pct(entry, tp1)),
        KV('TP2 · rest', tp2.toStringAsFixed(dec),
            color: C.up, sub: pct(entry, tp2)),
        const SectionTitle('SIZE  (futures-position-sizer)'),
        if (size.sized) ...[
          KV('Quantity', '${size.qty.toStringAsFixed(s.rules.qtyDecimals)} $base'),
          KV('Order value', fmtUsd(size.notional)),
          KV('Margin @ ${s.risk.leverage}x', fmtUsd(size.margin)),
          KV('Risk if stopped', fmtUsd(size.riskUsd),
              color: C.down, sub: '${size.riskPct.toStringAsFixed(2)}%'),
          KV('Est. liquidation', size.liqPrice.toStringAsFixed(dec),
              color: C.dim),
        ] else
          Bullet(size.noTradeReason ?? 'Cannot size', color: C.down),
        for (final w in size.warnings) Bullet(w, color: C.accent),
        const SectionTitle('DISCIPLINE CHECK  (pre-trade gate)'),
        _Check(
          label: 'Entry, stop and targets above are my plan',
          value: plan,
          onChanged: (v) => setState(() => plan = v),
        ),
        _Check(
          label: 'Not a revenge or FOMO trade',
          value: notRevenge,
          onChanged: (v) => setState(() => notRevenge = v),
        ),
        Container(
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
              border: Border(left: BorderSide(color: gateCol, width: 4)),
              color: gateCol.withValues(alpha: 0.08)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(gateWord,
                style: TextStyle(
                    color: gateCol, fontSize: 18, fontWeight: FontWeight.w800)),
            for (final b in gate.blocks)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('✕ $b', style: const TextStyle(color: C.down)),
              ),
            for (final r in gate.reviews)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('• $r', style: const TextStyle(color: C.accent)),
              ),
            if (gate.decision == GateDecision.go)
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text('All checks passed', style: TextStyle(color: C.up)),
              ),
          ]),
        ),
        const SizedBox(height: 6),
        BigButton(
          s.busy
              ? 'PLACING…'
              : '${s.exec == ExecMode.paper ? 'PAPER ' : s.exec == ExecMode.testnet ? 'TESTNET ' : ''}'
                  '${side.name.toUpperCase()} ${size.sized ? size.qty.toStringAsFixed(s.rules.qtyDecimals) : ''} $base',
          color: side == Bias.long ? C.up : C.down,
          onTap: (gate.decision == GateDecision.noGo || s.busy || !size.sized)
              ? null
              : () => _submit(size, gate),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(
            s.exec == ExecMode.paper
                ? 'Paper mode: simulated fills on live Binance prices, 0.05% fee each side.'
                : 'Sends a market order, then a stop-market and take-profit orders '
                    'through Binance\'s algo-order endpoint.',
            style: const TextStyle(color: C.dim, fontSize: 12.5, height: 1.4),
          ),
        ),
      ],
    );
  }
}

class _SideButton extends StatelessWidget {
  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;
  const _SideButton(
      {required this.label,
      required this.color,
      required this.selected,
      required this.onTap});
  @override
  Widget build(BuildContext context) => SizedBox(
        height: 58,
        child: Material(
          color: selected ? color : Colors.transparent,
          shape: RoundedRectangleBorder(
              side: BorderSide(color: color, width: 1.5),
              borderRadius: BorderRadius.circular(6)),
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: onTap,
            child: Center(
              child: Text(label,
                  style: TextStyle(
                      color: selected ? C.bg : color,
                      fontSize: 18,
                      fontWeight: FontWeight.w800)),
            ),
          ),
        ),
      );
}

class _Check extends StatelessWidget {
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;
  const _Check(
      {required this.label, required this.value, required this.onChanged});
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: () => onChanged(!value),
        child: Container(
          constraints: const BoxConstraints(minHeight: kTap),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            Icon(value ? Icons.check_box : Icons.check_box_outline_blank,
                color: value ? C.accent : C.dim, size: 28),
            const SizedBox(width: 12),
            Expanded(
                child: Text(label, style: const TextStyle(fontSize: 15))),
          ]),
        ),
      );
}

// ---------------------------------------------------------------------------
// POSITIONS
// ---------------------------------------------------------------------------

class PositionsPanel extends StatelessWidget {
  final AppState state;
  const PositionsPanel({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final s = state;
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        if (s.positions.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text('No open positions',
                style: TextStyle(color: C.dim, fontSize: 15)),
          ),
        for (final p in s.positions) _PositionRow(state: s, p: p),
        const SectionTitle('ACTIVITY'),
        if (s.log.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Text('Nothing yet', style: TextStyle(color: C.dim)),
          ),
        for (final l in s.log)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text(l, style: mono(12.5, color: C.dim)),
          ),
      ],
    );
  }
}

class _PositionRow extends StatelessWidget {
  final AppState state;
  final Position p;
  const _PositionRow({required this.state, required this.p});

  @override
  Widget build(BuildContext context) {
    final s = state;
    final here = p.symbol == s.symbol;
    final r = s.rulesMap[p.symbol] ?? s.rules;
    final dec = r.priceDecimals;
    final pnl = here ? p.pnlAt(s.lastPrice) + p.realized : p.realized;
    final col = p.side == Bias.long ? C.up : C.down;
    return Container(
      decoration: BoxDecoration(
          border: Border(
              left: BorderSide(color: col, width: 3),
              bottom: const BorderSide(color: C.line))),
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      child: Row(children: [
        Expanded(
          child: InkWell(
            onTap: here ? null : () => s.selectSymbol(p.symbol),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text('${p.side.name.toUpperCase()} ${p.symbol}',
                    style: TextStyle(
                        color: col, fontWeight: FontWeight.w800, fontSize: 15)),
                const SizedBox(width: 8),
                Text('${p.exec.name} · ${p.mode.name} · ${p.leverage}x',
                    style: mono(11.5, color: C.dim)),
              ]),
              const SizedBox(height: 4),
              Text(
                  'qty ${p.qty}  entry ${p.entry.toStringAsFixed(dec)}  '
                  'SL ${p.stop.toStringAsFixed(dec)}${p.tp1Hit ? ' (BE/trail)' : ''}',
                  style: mono(12.5, color: C.text)),
              Text(
                  'TP1 ${p.tp1.toStringAsFixed(dec)}${p.tp1Hit ? ' ✓' : ''}  TP2 ${p.tp2.toStringAsFixed(dec)}',
                  style: mono(12.5, color: C.dim)),
              const SizedBox(height: 2),
              Text(
                  here
                      ? 'P&L ${fmtUsd(pnl)}'
                      : 'Realized ${fmtUsd(pnl)} · tap to open chart',
                  style: mono(14,
                      color: pnl >= 0 ? C.up : C.down, w: FontWeight.w700)),
            ]),
          ),
        ),
        SizedBox(
          width: 86,
          height: kTap,
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
                foregroundColor: C.text,
                side: const BorderSide(color: C.line)),
            onPressed: () async {
              final err = await s.closeTrade(p.id);
              if (err != null && context.mounted) {
                ScaffoldMessenger.of(context)
                    .showSnackBar(SnackBar(content: Text(err)));
              }
            },
            child: const Text('Close'),
          ),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// JOURNAL
// ---------------------------------------------------------------------------

class JournalPanel extends StatelessWidget {
  final AppState state;
  const JournalPanel({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final s = state;
    final st = s.stats;
    final br = s.breaker;
    final brCol = switch (br.state) {
      BreakerState.allowed => C.up,
      BreakerState.cooldown => C.accent,
      BreakerState.halted => C.down,
    };
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Container(
          margin: const EdgeInsets.fromLTRB(16, 14, 16, 4),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
              border: Border(left: BorderSide(color: brCol, width: 4)),
              color: brCol.withValues(alpha: 0.08)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('CIRCUIT BREAKER · ${br.state.name.toUpperCase()}',
                style: TextStyle(color: brCol, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(br.message),
            Text('Today ${fmtUsd(br.todayPnl)}', style: mono(13, color: C.dim)),
            if (br.until != null)
              Text(
                  'Until ${br.until!.hour.toString().padLeft(2, '0')}:${br.until!.minute.toString().padLeft(2, '0')}',
                  style: mono(13, color: C.dim)),
          ]),
        ),
        const SectionTitle('PERFORMANCE'),
        KV('Trades', '${st.trades}'),
        KV('Win rate', '${st.winRate.toStringAsFixed(0)}%'),
        KV('Net P&L', fmtUsd(st.net), color: st.net >= 0 ? C.up : C.down),
        KV('Avg win / avg loss',
            '${fmtUsd(st.avgWin)} / ${fmtUsd(-st.avgLoss)}'),
        KV('Profit factor', st.profitFactor.toStringAsFixed(2)),
        KV('Expectancy / trade', fmtUsd(st.expectancy),
            color: st.expectancy >= 0 ? C.up : C.down),
        const SectionTitle('CLOSED TRADES'),
        if (s.journal.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Text('No closed trades yet', style: TextStyle(color: C.dim)),
          ),
        for (final j in s.journal.take(200))
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: C.line, width: 0.6))),
            child: Row(children: [
              Expanded(
                child:
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                      '${j.side.name.toUpperCase()} ${j.symbol} · ${j.exec.name}',
                      style: TextStyle(
                          color: j.side == Bias.long ? C.up : C.down,
                          fontWeight: FontWeight.w700)),
                  Text(
                      '${j.entry.toStringAsFixed(s.rulesMap[j.symbol]?.priceDecimals ?? 2)} → '
                      '${j.exit.toStringAsFixed(s.rulesMap[j.symbol]?.priceDecimals ?? 2)}  ·  '
                      '${j.exitReason.split(' —').first}',
                      style: mono(12, color: C.dim)),
                ]),
              ),
              Text(fmtUsd(j.pnl),
                  style: mono(15,
                      color: j.pnl >= 0 ? C.up : C.down, w: FontWeight.w700)),
            ]),
          ),
        if (s.journal.isNotEmpty)
          BigButton('Clear journal', color: C.dim, outline: true, onTap: () async {
            final ok = await showDialog<bool>(
              context: context,
              builder: (c) => AlertDialog(
                backgroundColor: C.panel,
                title: const Text('Clear all closed trades?'),
                content: const Text(
                    'This also resets the circuit breaker history. It cannot be undone.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c, false),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: () => Navigator.pop(c, true),
                      child: const Text('Clear')),
                ],
              ),
            );
            if (ok == true) s.clearJournal();
          }),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// SETTINGS
// ---------------------------------------------------------------------------

class SettingsPanel extends StatefulWidget {
  final AppState state;
  const SettingsPanel({super.key, required this.state});
  @override
  State<SettingsPanel> createState() => _SettingsPanelState();
}

class _SettingsPanelState extends State<SettingsPanel> {
  late final Map<String, TextEditingController> c;

  @override
  void initState() {
    super.initState();
    final s = widget.state;
    final r = s.risk;
    c = {
      'account': TextEditingController(text: _n(r.accountSize)),
      'risk': TextEditingController(text: _n(r.riskPct)),
      'daily': TextEditingController(text: _n(r.maxDailyLossPct)),
      'streak': TextEditingController(text: '${r.losingStreakN}'),
      'cool': TextEditingController(text: '${r.cooldownMinutes}'),
      'stime': TextEditingController(text: '${r.scalpTimeoutMin}'),
      'wtime': TextEditingController(text: '${r.swingTimeoutHours}'),
      'tk': TextEditingController(text: s.testKey),
      'ts': TextEditingController(text: s.testSecret),
      'lk': TextEditingController(text: s.liveKey),
      'ls': TextEditingController(text: s.liveSecret),
      'px': TextEditingController(text: s.proxyUrl),
    };
  }

  @override
  void dispose() {
    for (final x in c.values) {
      x.dispose();
    }
    super.dispose();
  }

  String _n(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  Widget _num(String key, String label, void Function(double v) apply,
      {String? suffix}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: TextField(
        controller: c[key],
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        style: mono(16),
        decoration: InputDecoration(labelText: label, suffixText: suffix),
        onChanged: (t) {
          final v = double.tryParse(t);
          if (v != null && v > 0) widget.state.updateRisk((_) => apply(v));
        },
      ),
    );
  }

  Widget _secret(String key, String label) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: TextField(
          controller: c[key],
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          style: mono(14),
          decoration: InputDecoration(labelText: label),
          onChanged: (t) {
            final s = widget.state;
            switch (key) {
              case 'tk':
                s.setKeys(tk: t);
              case 'ts':
                s.setKeys(ts: t);
              case 'lk':
                s.setKeys(lk: t);
              case 'ls':
                s.setKeys(ls: t);
            }
          },
        ),
      );

  Future<void> _setExec(ExecMode e) async {
    final s = widget.state;
    if (e == ExecMode.live) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: C.panel,
          title: const Text('Switch to LIVE trading?'),
          content: const Text(
              'Orders will use real funds on your Binance futures account. '
              'Try the same settings on Paper or Testnet first. Live mode '
              'switches back to Paper whenever the app reloads.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Stay')),
            FilledButton(
                style: FilledButton.styleFrom(backgroundColor: C.down),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Go live')),
          ],
        ),
      );
      if (ok != true) return;
    }
    await s.setExec(e);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final r = s.risk;
    return ListView(
      padding: const EdgeInsets.only(bottom: 40),
      children: [
        const SectionTitle('EXECUTION'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(children: [
            for (final e in ExecMode.values)
              Expanded(
                child: TapText(
                  label: e.name.toUpperCase(),
                  selected: s.exec == e,
                  color: e == ExecMode.live
                      ? C.down
                      : e == ExecMode.testnet
                          ? C.blue
                          : C.accent,
                  onTap: () => _setExec(e),
                ),
              ),
          ]),
        ),
        const SectionTitle('RISK  (small-account defaults)'),
        _num('account', 'Account size used for sizing', (v) => r.accountSize = v,
            suffix: 'USDT'),
        _num('risk', 'Risk per trade', (v) => r.riskPct = v.clamp(0.1, 5.0),
            suffix: '%'),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          child: Row(children: [
            const Text('Leverage', style: TextStyle(color: C.dim)),
            const Spacer(),
            Text('${r.leverage}x', style: mono(16, w: FontWeight.w700)),
          ]),
        ),
        Slider(
          value: r.leverage.toDouble(),
          min: 1,
          max: 20,
          divisions: 19,
          label: '${r.leverage}x',
          onChanged: (v) => s.updateRisk((x) => x.leverage = v.round()),
        ),
        _num('daily', 'Max daily loss (circuit breaker)',
            (v) => r.maxDailyLossPct = v,
            suffix: '%'),
        _num('streak', 'Losing streak before cooldown',
            (v) => r.losingStreakN = v.round(),
            suffix: 'trades'),
        _num('cool', 'Cooldown length', (v) => r.cooldownMinutes = v.round(),
            suffix: 'min'),
        _num('stime', 'Scalp timeout (no progress)',
            (v) => r.scalpTimeoutMin = v.round(),
            suffix: 'min'),
        _num('wtime', 'Swing timeout (no progress)',
            (v) => r.swingTimeoutHours = v.round(),
            suffix: 'hours'),
        const SectionTitle('BINANCE TESTNET KEYS'),
        _secret('tk', 'Testnet API key'),
        _secret('ts', 'Testnet API secret'),
        const SectionTitle('BINANCE LIVE KEYS'),
        _secret('lk', 'Live API key (futures enabled, NO withdrawals)'),
        _secret('ls', 'Live API secret'),
        const SectionTitle('CORS PROXY (optional)'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            controller: c['px'],
            autocorrect: false,
            style: mono(14),
            decoration: const InputDecoration(
                labelText: 'https://your-worker.workers.dev',
                helperText: 'Leave empty — the app talks to Binance directly'),
            onChanged: (t) => widget.state.setProxy(t),
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 14, 16, 0),
          child: Text(
            'Keys are stored only in this browser (local storage). Create a key '
            'with Futures trading on and Withdrawals off, and restrict it to '
            'your IP. Anyone with access to this browser profile can read them.',
            style: TextStyle(color: C.dim, fontSize: 12.5, height: 1.4),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// SETUP — exactly what to enter in the Binance Futures app
// ---------------------------------------------------------------------------

class SetupPanel extends StatefulWidget {
  final AppState state;
  const SetupPanel({super.key, required this.state});
  @override
  State<SetupPanel> createState() => _SetupPanelState();
}

class _SetupPanelState extends State<SetupPanel> {
  Bias? sideOverride;
  bool limitEntry = false;

  void _copy(String v) {
    Clipboard.setData(ClipboardData(text: v));
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Copied $v'), duration: const Duration(seconds: 1)));
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final sug = s.suggestion;
    if (sug == null) {
      return const Center(
          child: Text('Waiting for data…', style: TextStyle(color: C.dim)));
    }
    final dec = s.decimals;
    final r = s.rules;
    final noEdge = sug.bias == Bias.wait;
    final side = sideOverride ??
        (noEdge ? (sug.score >= 0 ? Bias.long : Bias.short) : sug.bias);
    final long = side == Bias.long;
    final entry = sug.entry;
    final dist = sug.riskPerUnit;
    final stop = r.roundPrice(long ? entry - dist : entry + dist);
    final (t1, t2) = s.targetsFor(side, entry, stop);
    final tp1 = r.roundPrice(t1), tp2 = r.roundPrice(t2);
    final size = s.sizeFor(side);
    final qty = size.sized ? size.qty : 0.0;
    final half = r.roundQty(qty / 2);
    final qs = qty.toStringAsFixed(r.qtyDecimals);
    final hs = half.toStringAsFixed(r.qtyDecimals);
    final base = s.base;
    final rewardTp1 = (tp1 - entry).abs() * half;
    final rewardTp2 = (tp2 - entry).abs() * (qty - half);
    final fees = entry * qty * 0.0005 * 2;
    final br = s.breaker;
    final col = long ? C.up : C.down;
    final word = long ? 'LONG' : 'SHORT';
    final timeout = s.mode == TradeMode.scalp
        ? '${s.risk.scalpTimeoutMin} minutes'
        : '${s.risk.swingTimeoutHours} hours';

    Widget step(int n, String title, String value,
        {String? note, bool copy = true, Color? color}) {
      return Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
        decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: C.line, width: 0.6))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
              width: 30,
              child: Text('$n', style: mono(15, color: C.accent, w: FontWeight.w700))),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(color: C.dim, fontSize: 13)),
              const SizedBox(height: 2),
              Text(value,
                  style: mono(17, color: color ?? C.text, w: FontWeight.w700)),
              if (note != null)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(note,
                      style: const TextStyle(color: C.dim, fontSize: 12.5, height: 1.35)),
                ),
            ]),
          ),
          if (copy)
            SizedBox(
              width: kTap,
              height: kTap,
              child: IconButton(
                tooltip: 'Copy',
                icon: const Icon(Icons.copy, size: 20, color: C.dim),
                onPressed: () => _copy(value.split(' ').first),
              ),
            ),
        ]),
      );
    }

    final plan = StringBuffer()
      ..writeln('${s.symbol} Perpetual — $word (${s.mode.name}, ${s.interval})')
      ..writeln('Margin: Isolated · Leverage: ${s.risk.leverage}x · One-way mode')
      ..writeln(limitEntry
          ? 'Entry: LIMIT ${entry.toStringAsFixed(dec)}'
          : 'Entry: MARKET (~${entry.toStringAsFixed(dec)})')
      ..writeln('Size: $qs $base (≈${fmtUsd(size.notional)}, margin ${fmtUsd(size.margin)})')
      ..writeln('Stop loss: ${stop.toStringAsFixed(dec)} (Mark price)')
      ..writeln('Take profit 1: ${tp1.toStringAsFixed(dec)} for $hs $base (reduce-only)')
      ..writeln('Take profit 2: ${tp2.toStringAsFixed(dec)} for the rest')
      ..writeln('After TP1: move stop to ${entry.toStringAsFixed(dec)} (breakeven)')
      ..writeln('Time stop: close if not +0.5R after $timeout')
      ..writeln('Risk ${fmtUsd(size.riskUsd)} · fees ≈${fmtUsd(fees)}');

    return ListView(
      padding: const EdgeInsets.only(bottom: 30),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
          child: Text('What to enter in Binance → Futures → USDⓈ-M',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        ),
        if (noEdge && sideOverride == null)
          Bullet('The signal says WAIT. This is the ${word.toLowerCase()} plan if '
              'you still want in — better to wait for LONG or SHORT.', color: C.accent),
        if (br.state != BreakerState.allowed) Bullet(br.message, color: C.down),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Row(children: [
            Expanded(
              child: _SideButton(
                  label: 'LONG',
                  color: C.up,
                  selected: long,
                  onTap: () => setState(() => sideOverride = Bias.long)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _SideButton(
                  label: 'SHORT',
                  color: C.down,
                  selected: !long,
                  onTap: () => setState(() => sideOverride = Bias.short)),
            ),
          ]),
        ),
        _Check(
            label: 'Use a limit order at entry (cheaper fees, may not fill)',
            value: limitEntry,
            onChanged: (v) => setState(() => limitEntry = v)),
        const SectionTitle('BEFORE YOU ORDER'),
        step(1, 'Contract', '${s.symbol} Perpetual',
            note: 'Futures tab → USDⓈ-M → search $base'),
        step(2, 'Margin mode', 'Isolated',
            copy: false,
            note: 'Tap "Cross" at the top of the order panel → Isolated. '
                'Limits the loss to this trade\'s margin.'),
        step(3, 'Leverage', '${s.risk.leverage}x',
            note: 'Tap the leverage button (e.g. 20x) and slide to ${s.risk.leverage}x'),
        step(4, 'Position mode', 'One-way',
            copy: false,
            note: '⋯ → Preferences → Position mode → One-way (only once)'),
        const SectionTitle('THE ORDER'),
        step(5, 'Order type', limitEntry ? 'Limit' : 'Market', copy: false),
        if (limitEntry)
          step(6, 'Price', entry.toStringAsFixed(dec),
              note: 'Cancel it if it hasn\'t filled within a few candles'),
        step(limitEntry ? 7 : 6, 'Size (switch the unit to $base)', '$qs $base',
            note: size.sized
                ? '≈ ${fmtUsd(size.notional)} position · ${fmtUsd(size.margin)} margin · '
                    'risks ${fmtUsd(size.riskUsd)} (${size.riskPct.toStringAsFixed(2)}%)'
                : size.noTradeReason),
        step(limitEntry ? 8 : 7, 'Tick TP/SL → Stop loss (trigger: Mark)',
            stop.toStringAsFixed(dec),
            color: C.down, note: '${pct(entry, stop)} from entry · Market execution'),
        step(limitEntry ? 9 : 8, 'Tick TP/SL → Take profit (trigger: Mark)',
            tp2.toStringAsFixed(dec),
            color: C.up, note: '${pct(entry, tp2)} · this closes the remainder'),
        step(limitEntry ? 10 : 9, 'Press', long ? 'Buy / Long' : 'Sell / Short',
            copy: false, color: col),
        const SectionTitle('RIGHT AFTER IT FILLS'),
        step(limitEntry ? 11 : 10, 'Positions → TP/SL → Partial position · TP1 price',
            tp1.toStringAsFixed(dec),
            color: C.up, note: 'Quantity $hs $base (half) · ${pct(entry, tp1)}'),
        step(limitEntry ? 12 : 11, 'Partial TP quantity', '$hs $base'),
        const SectionTitle('MANAGING THE TRADE'),
        step(limitEntry ? 13 : 12, 'When TP1 fills, edit stop loss to',
            entry.toStringAsFixed(dec),
            note: 'Breakeven — the rest of the trade is now free'),
        step(limitEntry ? 14 : 13, 'Time stop', 'Close if not +0.5R after $timeout',
            copy: false, note: 'Stale trades usually turn into losers'),
        step(limitEntry ? 15 : 14, 'Get out early if',
            long ? 'A candle closes below ${stop.toStringAsFixed(dec)}' : 'A candle closes above ${stop.toStringAsFixed(dec)}',
            copy: false,
            note: 'Or the signal flips to ${long ? 'SHORT' : 'LONG'} with high confidence'),
        const SectionTitle('THE NUMBERS'),
        KV('Risk if stopped', fmtUsd(size.riskUsd), color: C.down),
        KV('Profit at TP1 (half)', fmtUsd(rewardTp1), color: C.up),
        KV('Profit at TP2 (rest)', fmtUsd(rewardTp2), color: C.up),
        KV('Round-trip fees ≈', fmtUsd(fees), color: C.dim),
        KV('Est. liquidation', size.liqPrice.toStringAsFixed(dec), color: C.dim),
        if (sug.warnings.isNotEmpty) ...[
          const SectionTitle('THINK TWICE'),
          for (final w in sug.warnings) Bullet(w, color: C.accent),
        ],
        const SizedBox(height: 10),
        BigButton('COPY WHOLE PLAN', color: C.accent, onTap: () {
          Clipboard.setData(ClipboardData(text: plan.toString()));
          ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Plan copied')));
        }),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(
            'Menu names can differ slightly between Binance app versions. '
            'Prices move — re-check the entry before you press.',
            style: TextStyle(color: C.dim, fontSize: 12.5, height: 1.4),
          ),
        ),
      ],
    );
  }
}
