# Drew Trader

A Flutter web app for Binance USDT-M perpetual futures. It has two modes:

- **Scalp**: 1m / 3m / 5m / 15m charts, filtered by a higher timeframe (1m uses 15m).
- **Swing**: 1h / 4h / 1d charts, for longer holds (4h uses 1d).

Every tap (symbol, mode, timeframe or exec mode) reloads the data and redraws the chart. The redraw includes candles, EMAs, VWAP or Bollinger bands, RSI, the arrows where the signal flipped, the suggested entry, stop, TP1 and TP2 with shaded risk/reward zones, and your open positions.

## Run it

```bash
cd drew_trader
flutter create . --platforms web --project-name drew_trader   # adds any missing platform files; keep the existing web/index.html
flutter pub get
flutter test                 # engine tests
flutter run -d chrome        # dev
flutter build web --release  # output in build/web, deploy to Vercel / Cloudflare Pages / Netlify
```

## Where the claude-trading-skills ideas live

| Skill in tradermonty/claude-trading-skills | In the app |
|---|---|
| crypto-regime-analyzer | `RegimeEngine`: 0–100 score from trend, momentum, volatility, funding and drawdown, with RISK_ON / NEUTRAL / RISK_OFF zones |
| technical-analyst / vcp-intraday-entry | `SignalEngine`: confluence score from EMA trend, EMA200, higher-timeframe filter, MACD, RSI, VWAP/BB, funding and an ADX chop filter |
| futures-position-sizer | `PositionSizer`: qty = risk $ ÷ stop distance, rounded to Binance step size, plus a leverage cap, minimum notional check and liquidation warning |
| drawdown-circuit-breaker | `CircuitBreaker`: daily loss limit and a cooldown after a losing streak |
| pre-trade-discipline-gate | `DisciplineGate`: GO / REVIEW / NO-GO before every order |
| exit-manager | `ExitManager`: stop, TP1 (half off, stop to breakeven), trailing after TP1, TP2, and a timeout for stale trades |
| trader-memory-core / weekly-performance-digest | Journal tab: win rate, profit factor, expectancy |

## Execution modes

- **Paper** (default) simulates fills on live Binance prices and charges a 0.05% fee on each side. The app always starts in Paper after a reload.
- **Testnet** uses testnet.binancefuture.com and needs testnet API keys.
- **Live** places real orders. It sends a market entry, then a STOP_MARKET (closePosition) and TAKE_PROFIT_MARKET orders through `POST /fapi/v1/algoOrder`. Binance moved conditional orders there in December 2025, and the old `/fapi/v1/order` path rejects them.

API keys are stored only in browser local storage. Use a key with **Futures enabled, Withdrawals disabled**, restricted to your IP.

## Hosting on Cloudflare Pages

**Automatic (GitHub Actions):** each push to `main` builds the app and deploys it to the Pages project `my-trade` (https://my-trade.pages.dev). Add these repo secrets:
`CLOUDFLARE_API_TOKEN`, which needs the Cloudflare Pages: Edit permission, and optionally `CLOUDFLARE_ACCOUNT_ID`.

**Or with the dashboard:** 
Connect this repo in Cloudflare → Workers & Pages → Create → Pages → Connect to Git, then use:

- Build command: `bash cf-build.sh`
- Build output directory: `build/web`

`functions/` deploys with it as a same-origin proxy (`/live/fapi/...`, `/testnet/fapi/...`), so there are no CORS problems. When the app is hosted, it uses this proxy automatically. On localhost it calls Binance directly. `tools/binance-proxy-worker.js` is a standalone alternative.

## Touch-screen fixes (carried over from Drew)

- Mouse, touch, trackpad and stylus can all drag-scroll (`AnyPointerScrollBehavior`).
- Overscroll glow is off, and so are browser pinch-zoom, double-tap zoom, pull-to-refresh, long-press text selection and the context menu (`web/index.html`).
- Every tap target is at least 52 px, and the trade buttons are 58 px tall.
- Chart: drag to pan, pinch to zoom, tap for the crosshair, long-press and drag to move it, double-tap to reset. The mouse wheel zooms.
- The chart is never inside a scroll view, so its gestures don't fight the page.

## Notes

- Suggestions are rule-based readings of the chart, not financial advice.
- On 1m charts, fees (about 0.10% round trip) are a large share of a tight stop. The app warns when the stop is under 0.2% away.
- Long-press a symbol to remove it from favourites.
