import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models.dart';
import '../state/app_state.dart';
import 'chart.dart';
import 'panels.dart';
import 'theme.dart';

class HomePage extends StatefulWidget {
  final AppState state;
  const HomePage({super.key, required this.state});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int tab = 0;
  Bias? presetSide;

  static const tabs = ['SIGNAL', 'SETUP', 'TRADE', 'POSITIONS', 'JOURNAL', 'SETTINGS'];

  void goTrade(Bias side) => setState(() {
        presetSide = side;
        tab = 2;
      });

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        return Scaffold(
          body: SafeArea(
            child: LayoutBuilder(builder: (context, box) {
              final wide = box.maxWidth >= 1000;
              final panel = _Panel(
                state: s,
                tab: tab,
                onTab: (i) => setState(() => tab = i),
                presetSide: presetSide,
                onUseSignal: goTrade,
              );
              if (wide) {
                return Row(children: [
                  Expanded(
                    child: Column(children: [
                      _Header(state: s),
                      Expanded(child: ChartView(state: s)),
                    ]),
                  ),
                  Container(width: 1, color: C.line),
                  SizedBox(width: 420, child: panel),
                ]);
              }
              return Column(children: [
                _Header(state: s),
                SizedBox(
                    height: (box.maxHeight * 0.42).clamp(260.0, 520.0),
                    child: ChartView(state: s)),
                Container(height: 1, color: C.line),
                Expanded(child: panel),
              ]);
            }),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------

class _Header extends StatelessWidget {
  final AppState state;
  const _Header({required this.state});

  Future<void> _addSymbol(BuildContext context) async {
    final ctrl = TextEditingController();
    final r = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: C.panel,
        title: const Text('Add symbol'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(
              labelText: 'e.g. ADAUSDT or XAUUSD', hintText: 'USDT perpetual'),
          onSubmitted: (v) => Navigator.pop(c, v),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(c, ctrl.text),
              child: const Text('Add')),
        ],
      ),
    );
    if (r == null || r.trim().isEmpty) return;
    var sym = r.trim().toUpperCase();
    if (sym == 'XAUUSD' || sym == 'GOLD') sym = 'XAUUSDT';
    if (sym == 'XAGUSD' || sym == 'SILVER') sym = 'XAGUSDT';
    if (!sym.endsWith('USDT')) sym = '${sym}USDT';
    if (state.rulesMap.isNotEmpty && !state.rulesMap.containsKey(sym)) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('$sym is not a USDT perpetual on Binance')));
      }
      return;
    }
    await state.selectSymbol(sym);
  }

  @override
  Widget build(BuildContext context) {
    final s = state;
    final up = s.change24 >= 0;
    final execColor = s.exec == ExecMode.live
        ? C.down
        : s.exec == ExecMode.testnet
            ? C.blue
            : C.dim;
    return Container(
      color: C.bg,
      child: Column(children: [
        // Symbols row
        SizedBox(
          height: kTap,
          child: Row(children: [
            Expanded(
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                children: [
                  for (final f in s.favourites)
                    TapText(
                      label: displaySymbol(f),
                      selected: f == s.symbol,
                      onTap: () => s.selectSymbol(f),
                      onLongPress: () => s.removeFavourite(f),
                    ),
                  SizedBox(
                    width: kTap,
                    child: IconButton(
                      tooltip: 'Add symbol',
                      icon: const Icon(Icons.add, color: C.dim),
                      onPressed: () => _addSymbol(context),
                    ),
                  ),
                ],
              ),
            ),
            if (s.loading)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 10),
                child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2)),
              ),
            TapText(
              label: 'RESEARCH',
              selected: false,
              color: C.accent,
              onTap: () => launchUrl(Uri.base.resolve('/research'),
                  webOnlyWindowName: '_self'),
            ),
            SizedBox(
              width: kTap,
              height: kTap,
              child: IconButton(
                tooltip: 'Refresh',
                icon: const Icon(Icons.refresh, color: C.dim),
                onPressed: s.refresh,
              ),
            ),
          ]),
        ),
        // Price strip
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(displaySymbol(s.symbol), style: mono(13, color: C.dim)),
            const SizedBox(width: 10),
            Text(s.lastPrice == 0 ? '—' : s.lastPrice.toStringAsFixed(s.decimals),
                style: mono(24,
                    color: s.candles.isNotEmpty &&
                            s.candles.last.close >= s.candles.last.open
                        ? C.up
                        : C.down,
                    w: FontWeight.w700)),
            const SizedBox(width: 10),
            Text('${up ? '+' : ''}${s.change24.toStringAsFixed(2)}%',
                style: mono(14, color: up ? C.up : C.down)),
            const Spacer(),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text('Funding ${(s.fundingRate * 100).toStringAsFixed(4)}%',
                  style: mono(11, color: C.dim)),
              Text('Vol ${fmtVol(s.quoteVol)}  ${s.streaming ? '● live' : '○ poll'}',
                  style: mono(11, color: s.streaming ? C.up : C.dim)),
            ]),
          ]),
        ),
        // Mode + intervals + exec
        SizedBox(
          height: kTap,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            children: [
              TapText(
                  label: 'SCALP',
                  selected: s.mode == TradeMode.scalp,
                  onTap: () => s.setMode(TradeMode.scalp)),
              TapText(
                  label: 'SWING',
                  selected: s.mode == TradeMode.swing,
                  onTap: () => s.setMode(TradeMode.swing)),
              Container(
                  width: 1,
                  margin: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
                  color: C.line),
              for (final i in s.intervals)
                TapText(
                    label: i,
                    selected: i == s.interval,
                    onTap: () => s.selectInterval(i)),
              Container(
                  width: 1,
                  margin: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
                  color: C.line),
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Text(s.exec.name.toUpperCase(),
                      style: mono(13, color: execColor, w: FontWeight.w700)),
                ),
              ),
            ],
          ),
        ),
        if (s.error != null)
          Container(
            width: double.infinity,
            color: C.down.withValues(alpha: 0.15),
            padding: const EdgeInsets.all(10),
            child: Text(s.error!, style: const TextStyle(color: C.down)),
          ),
        Container(height: 1, color: C.line),
      ]),
    );
  }
}

/// Text tab with a thumb-sized hit area and underline when selected.
class TapText extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final Color? color;
  const TapText({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.onLongPress,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final col = color ?? C.accent;
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        constraints: const BoxConstraints(minWidth: kTap, minHeight: kTap),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
                color: selected ? col : Colors.transparent, width: 2.5),
          ),
        ),
        child: Text(label,
            style: mono(14,
                color: selected ? C.text : C.dim,
                w: selected ? FontWeight.w700 : FontWeight.w500)),
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class _Panel extends StatelessWidget {
  final AppState state;
  final int tab;
  final ValueChanged<int> onTab;
  final Bias? presetSide;
  final ValueChanged<Bias> onUseSignal;
  const _Panel({
    required this.state,
    required this.tab,
    required this.onTab,
    required this.presetSide,
    required this.onUseSignal,
  });

  @override
  Widget build(BuildContext context) {
    final n = state.positions.length;
    return Column(children: [
      SizedBox(
        height: kTap,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            for (var i = 0; i < _HomePageState.tabs.length; i++)
              TapText(
                label: i == 3 && n > 0
                    ? '${_HomePageState.tabs[i]} ($n)'
                    : _HomePageState.tabs[i],
                selected: i == tab,
                onTap: () => onTab(i),
              ),
          ],
        ),
      ),
      Container(height: 1, color: C.line),
      Expanded(
        child: switch (tab) {
          0 => SignalPanel(state: state, onUse: onUseSignal),
          1 => SetupPanel(state: state),
          2 => TradePanel(
              key: ValueKey('trade-$presetSide-${state.symbol}'),
              state: state,
              preset: presetSide),
          3 => PositionsPanel(state: state),
          4 => JournalPanel(state: state),
          _ => SettingsPanel(state: state),
        },
      ),
    ]);
  }
}
