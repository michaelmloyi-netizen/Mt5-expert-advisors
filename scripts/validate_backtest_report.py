from dataclasses import dataclass
from typing import List


@dataclass
class BacktestMetrics:
    profit_factor: float
    max_drawdown_pct: float
    total_trades: int
    oos_profit_factor: float
    is_oos_degradation_pct: float


def validate_backtest_gates(m: BacktestMetrics) -> List[str]:
    failures: List[str] = []
    if m.profit_factor < 1.35:
        failures.append(f"Profit factor {m.profit_factor:.2f} < 1.35")
    if m.max_drawdown_pct > 12.0:
        failures.append(f"Max drawdown {m.max_drawdown_pct:.2f}% > 12.0%")
    if m.total_trades < 100:
        failures.append(f"Sample size {m.total_trades} trades < 100")
    if m.oos_profit_factor < 1.15:
        failures.append(f"OOS profit factor {m.oos_profit_factor:.2f} < 1.15")
    if m.is_oos_degradation_pct > 35.0:
        failures.append(f"IS-to-OOS degradation {m.is_oos_degradation_pct:.1f}% > 35.0%")
    return failures
