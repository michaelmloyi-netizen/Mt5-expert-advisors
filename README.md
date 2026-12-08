# MarketShiftScalper — Production MQL5 Scalping EA & Composio Orchestration

Production-grade MetaTrader 5 (MT5) Expert Advisor and Python/Composio orchestration suite implementing a multi-timeframe **Market Shift Scalping Model** (**H1** structure & bias, **M15** supply/demand zones & equilibrium location, **M5** liquidity sweep + candle-body-close market shift + retracement entry with $\ge 2\text{R}$ targeting) inspired by the strategy in `https://youtu.be/AZXmHorgbz8?si=AZbH8r4X5c97OszX`.

> **Demo-First & Risk Disclaimer:** Algorithmic trading—especially high-volatility instruments such as **XAUUSD (Gold)**—carries substantial financial risk, including rapid slippage, spread expansion, liquidity gaps, and loss of capital. Always validate on a **Demo account** and in MT5 Strategy Tester (**Every tick based on real ticks**) before running on a live or prop-firm account. Never commit broker account credentials or secrets to Git.

---

## Repository Structure

* `.github/workflows/ci-mt5-composio.yml` — GitHub Actions CI/CD workflow running Python unit tests, compiling MQL5 on Windows runners when `metaeditor64.exe` is present, packaging artifacts, and triggering Composio orchestration.
* `Experts/MarketShiftScalper/MarketShiftScalper.mq5` — Main EA entry point wiring initialization, bar-close signal evaluation, tick-level position risk management, and execution guards.
* `Experts/MarketShiftScalper/Include/StrategyEngine.mqh` — Deterministic H1 structure detector, M15 zone/equilibrium evaluator, and M5 liquidity-sweep + market-shift signal generator.
* `Experts/MarketShiftScalper/Include/RiskManager.mqh` — Dynamic lot sizing normalized to broker volume constraints, daily loss/profit circuit breakers, daily trade caps, break-even shifts, and ATR step trailing stops.
* `Experts/MarketShiftScalper/Include/ExecutionGuard.mqh` — Spread filter, session window filter, high-volatility/news spike guard, order retry/error classification, and consecutive-error halt breaker.
* `Experts/MarketShiftScalper/Include/TelemetryLogger.mqh` — Structured console and CSV telemetry writer (`MQL5/Files/MarketShiftScalper_telemetry.csv`).
* `Experts/MarketShiftScalper/Presets/XAUUSD_M15_Conservative.set` — Conservative preset (`0.50%` risk/trade, strict spread & session filters).
* `Experts/MarketShiftScalper/Presets/XAUUSD_M15_Balanced.set` — Balanced preset (`0.75%` risk/trade, `2.0R` minimum reward, `2.0%` max daily loss, `5.0%` max daily profit lock).
* `scripts/composio_orchestrator.py` — Python orchestration client for compiling MQL5 locally/in CI and dispatching actions/alerts via Composio (`composio-core` with offline dry-run fallback).
* `scripts/mt5_health_monitor.py` — Telemetry CSV parser and live equity/drawdown/position guardrail evaluator.
* `scripts/validate_backtest_report.py` — Automated backtest report & walk-forward gate validator.
* `tests/test_risk_and_telemetry.py` & `tests/test_strategy_math.py` — Pytest unit and integration test suites.

---

## Quick Start: Install & Run on MetaTrader 5

1. **Copy Files to MT5 Data Directory:**
   * In MT5, select **File -> Open Data Folder**.
   * Copy `Experts/MarketShiftScalper/MarketShiftScalper.mq5` and `Experts/MarketShiftScalper/Include/` into `MQL5/Experts/MarketShiftScalper/`.
   * Copy `Experts/MarketShiftScalper/Presets/*.set` into `MQL5/Profiles/Tester/`.
2. **Compile in MetaEditor:**
   * Open `MarketShiftScalper.mq5` in MetaEditor (`F4`) and press **Compile** (`F7`). Verify `0 errors`.
3. **Handle Broker Symbol Suffixes:**
   * Brokers often name gold `XAUUSD.pro`, `XAUUSDm`, `XAUUSD.raw`, or `XAUUSD#`. Attach the EA to your broker's exact chart or set `InpSymbolSuffix` (e.g., `.pro`) so `SymbolSelect` activates the right contract.
4. **Enable Algorithmic Trading:**
   * In MT5: **Tools -> Options -> Expert Advisors -> Allow algorithmic trading**.
   * In the EA inputs dialog: enable **Allow Algo Trading** and assign a unique `InpMagicNumber` per chart/strategy instance.

---

## CI/CD & Required GitHub Secrets

* `COMPOSIO_API_KEY` — API key used by `scripts/composio_orchestrator.py` during `main` or `v*` tag pushes.
* `COMPOSIO_ALERT_ACTION` *(optional)* — Composio action slug (defaults to `GITHUB_CREATE_AN_ISSUE`).
* `GITHUB_TARGET_REPO` *(optional)* — `owner/repo` string when creating GitHub issues via Composio.
* `MT5_TELEMETRY_CSV` *(optional)* — Path to the exported MT5 telemetry CSV file.
