// Core data models.

enum TradeMode { scalp, swing }

enum ExecMode { paper, testnet, live }

enum Bias { long, short, wait }

class Candle {
  final int openTime;
  final double open, high, low, close, volume;
  final double takerBuy; // taker buy base volume (aggressive buyers)
  final bool closed;
  const Candle(this.openTime, this.open, this.high, this.low, this.close,
      this.volume,
      {this.closed = true, this.takerBuy = double.nan});

  factory Candle.fromRest(List<dynamic> k) => Candle(
        (k[0] as num).toInt(),
        double.parse(k[1].toString()),
        double.parse(k[2].toString()),
        double.parse(k[3].toString()),
        double.parse(k[4].toString()),
        double.parse(k[5].toString()),
        takerBuy: k.length > 9 ? double.parse(k[9].toString()) : double.nan,
      );

  factory Candle.fromWs(Map<String, dynamic> k) => Candle(
        (k['t'] as num).toInt(),
        double.parse(k['o'].toString()),
        double.parse(k['h'].toString()),
        double.parse(k['l'].toString()),
        double.parse(k['c'].toString()),
        double.parse(k['v'].toString()),
        closed: k['x'] == true,
        takerBuy: double.tryParse('${k['V']}') ?? double.nan,
      );
}

/// Exchange filters for a symbol (from /fapi/v1/exchangeInfo).
class SymbolRules {
  final String symbol;
  final double stepSize, minQty, tickSize, minNotional;
  const SymbolRules(
      this.symbol, this.stepSize, this.minQty, this.tickSize, this.minNotional);

  static const fallback = SymbolRules('', 0.001, 0.001, 0.01, 5);

  int get qtyDecimals => _decimals(stepSize);
  int get priceDecimals => _decimals(tickSize);

  double roundQty(double q) {
    final steps = (q / stepSize).floorToDouble();
    return double.parse((steps * stepSize).toStringAsFixed(qtyDecimals));
  }

  double roundPrice(double p) {
    final steps = (p / tickSize).roundToDouble();
    return double.parse((steps * tickSize).toStringAsFixed(priceDecimals));
  }

  static int _decimals(double v) {
    var s = v.toStringAsFixed(10);
    s = s.replaceFirst(RegExp(r'0+$'), '');
    final i = s.indexOf('.');
    return i < 0 ? 0 : s.length - i - 1;
  }
}

/// One scored piece of evidence (port of edge-signal-aggregator idea).
class Factor {
  final String group; // Flow, Derivatives, Order book, Sentiment, Structure
  final String name;
  final int points; // + bullish, - bearish, 0 info
  final String detail;
  const Factor(this.group, this.name, this.points, this.detail);
}

class NewsItem {
  final String title, link, source;
  final DateTime time;
  final int sentiment; // + bullish, - bearish
  final bool relevant; // mentions this coin
  const NewsItem(this.title, this.link, this.source, this.time, this.sentiment,
      this.relevant);
}

/// One suggestion produced by the signal engine.
class Suggestion {
  final Bias bias;
  final int score; // -100..100, sign = direction
  final int confidence; // 0..100
  final double entry, stop, tp1, tp2;
  final List<String> reasons;
  final List<String> warnings;
  final int techScore, intelScore;
  final List<Factor> factors;
  final List<double> supports, resistances;
  final String verdict;
  const Suggestion({
    this.techScore = 0,
    this.intelScore = 0,
    this.factors = const [],
    this.supports = const [],
    this.resistances = const [],
    this.verdict = '',
    required this.bias,
    required this.score,
    required this.confidence,
    required this.entry,
    required this.stop,
    required this.tp1,
    required this.tp2,
    required this.reasons,
    required this.warnings,
  });

  double get riskPerUnit => (entry - stop).abs();
  double get rr1 => riskPerUnit == 0 ? 0 : (tp1 - entry).abs() / riskPerUnit;
  double get rr2 => riskPerUnit == 0 ? 0 : (tp2 - entry).abs() / riskPerUnit;
}

/// Crypto regime (port of crypto-regime-analyzer, chart-based subset).
class Regime {
  final int score; // 0..100, 100 = risk-on
  final String zone; // RISK_ON / NEUTRAL / RISK_OFF
  final Map<String, int> components;
  final double fundingRate; // last funding, fraction
  const Regime(this.score, this.zone, this.components, this.fundingRate);
}

class Position {
  final String id;
  final String symbol;
  final Bias side; // long or short
  double qty;
  final double entry;
  double stop;
  final double tp1, tp2;
  final int leverage;
  final int openedAt;
  final TradeMode mode;
  final ExecMode exec;
  double highest; // best price seen in trade direction
  bool tp1Hit;
  double realized;

  Position({
    required this.id,
    required this.symbol,
    required this.side,
    required this.qty,
    required this.entry,
    required this.stop,
    required this.tp1,
    required this.tp2,
    required this.leverage,
    required this.openedAt,
    required this.mode,
    required this.exec,
    double? highest,
    this.tp1Hit = false,
    this.realized = 0,
  }) : highest = highest ?? entry;

  double pnlAt(double price) =>
      (side == Bias.long ? price - entry : entry - price) * qty;

  double marginUsed() => entry * qty / leverage;

  Map<String, dynamic> toJson() => {
        'id': id,
        'symbol': symbol,
        'side': side.name,
        'qty': qty,
        'entry': entry,
        'stop': stop,
        'tp1': tp1,
        'tp2': tp2,
        'leverage': leverage,
        'openedAt': openedAt,
        'mode': mode.name,
        'exec': exec.name,
        'highest': highest,
        'tp1Hit': tp1Hit,
        'realized': realized,
      };

  factory Position.fromJson(Map<String, dynamic> j) => Position(
        id: j['id'],
        symbol: j['symbol'],
        side: Bias.values.byName(j['side']),
        qty: (j['qty'] as num).toDouble(),
        entry: (j['entry'] as num).toDouble(),
        stop: (j['stop'] as num).toDouble(),
        tp1: (j['tp1'] as num).toDouble(),
        tp2: (j['tp2'] as num).toDouble(),
        leverage: j['leverage'],
        openedAt: j['openedAt'],
        mode: TradeMode.values.byName(j['mode']),
        exec: ExecMode.values.byName(j['exec']),
        highest: (j['highest'] as num).toDouble(),
        tp1Hit: j['tp1Hit'] == true,
        realized: (j['realized'] as num?)?.toDouble() ?? 0,
      );
}

/// Closed trade journal entry (port of trader-memory-core idea).
class JournalEntry {
  final String symbol;
  final Bias side;
  final double entry, exit, qty, pnl;
  final int openedAt, closedAt;
  final String exitReason;
  final TradeMode mode;
  final ExecMode exec;
  const JournalEntry({
    required this.symbol,
    required this.side,
    required this.entry,
    required this.exit,
    required this.qty,
    required this.pnl,
    required this.openedAt,
    required this.closedAt,
    required this.exitReason,
    required this.mode,
    required this.exec,
  });

  Map<String, dynamic> toJson() => {
        'symbol': symbol,
        'side': side.name,
        'entry': entry,
        'exit': exit,
        'qty': qty,
        'pnl': pnl,
        'openedAt': openedAt,
        'closedAt': closedAt,
        'exitReason': exitReason,
        'mode': mode.name,
        'exec': exec.name,
      };

  factory JournalEntry.fromJson(Map<String, dynamic> j) => JournalEntry(
        symbol: j['symbol'],
        side: Bias.values.byName(j['side']),
        entry: (j['entry'] as num).toDouble(),
        exit: (j['exit'] as num).toDouble(),
        qty: (j['qty'] as num).toDouble(),
        pnl: (j['pnl'] as num).toDouble(),
        openedAt: j['openedAt'],
        closedAt: j['closedAt'],
        exitReason: j['exitReason'],
        mode: TradeMode.values.byName(j['mode']),
        exec: ExecMode.values.byName(j['exec']),
      );
}

/// User risk settings.
class RiskSettings {
  double accountSize; // USDT used for sizing
  double riskPct; // % of account risked per trade
  int leverage;
  double maxDailyLossPct; // circuit breaker
  int losingStreakN; // cooldown trigger
  int cooldownMinutes;
  double maxNotionalPct; // cap: notional / (account*leverage)
  int scalpTimeoutMin; // close stale scalp after N minutes
  int swingTimeoutHours;

  RiskSettings({
    this.accountSize = 100,
    this.riskPct = 1.0,
    this.leverage = 5,
    this.maxDailyLossPct = 3.0,
    this.losingStreakN = 3,
    this.cooldownMinutes = 30,
    this.maxNotionalPct = 90,
    this.scalpTimeoutMin = 30,
    this.swingTimeoutHours = 72,
  });

  Map<String, dynamic> toJson() => {
        'accountSize': accountSize,
        'riskPct': riskPct,
        'leverage': leverage,
        'maxDailyLossPct': maxDailyLossPct,
        'losingStreakN': losingStreakN,
        'cooldownMinutes': cooldownMinutes,
        'maxNotionalPct': maxNotionalPct,
        'scalpTimeoutMin': scalpTimeoutMin,
        'swingTimeoutHours': swingTimeoutHours,
      };

  factory RiskSettings.fromJson(Map<String, dynamic> j) => RiskSettings(
        accountSize: (j['accountSize'] as num?)?.toDouble() ?? 100,
        riskPct: (j['riskPct'] as num?)?.toDouble() ?? 1,
        leverage: (j['leverage'] as num?)?.toInt() ?? 5,
        maxDailyLossPct: (j['maxDailyLossPct'] as num?)?.toDouble() ?? 3,
        losingStreakN: (j['losingStreakN'] as num?)?.toInt() ?? 3,
        cooldownMinutes: (j['cooldownMinutes'] as num?)?.toInt() ?? 30,
        maxNotionalPct: (j['maxNotionalPct'] as num?)?.toDouble() ?? 90,
        scalpTimeoutMin: (j['scalpTimeoutMin'] as num?)?.toInt() ?? 30,
        swingTimeoutHours: (j['swingTimeoutHours'] as num?)?.toInt() ?? 72,
      );
}

/// TradFi perpetuals on Binance Futures (gold, silver, FX, stocks).
const tradFiSymbols = {'XAUUSDT', 'XAGUSDT'};
bool isTradFiSymbol(String s) => tradFiSymbols.contains(s);

/// Name shown in the app: gold as XAUUSD, crypto without the USDT.
String displaySymbol(String s) => switch (s) {
      'XAUUSDT' => 'XAUUSD',
      'XAGUSDT' => 'XAGUSD',
      _ => s.replaceAll('USDT', ''),
    };
