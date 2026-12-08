from scripts.validate_backtest_report import BacktestMetrics, validate_backtest_gates


def test_backtest_gate_pass():
    metrics = BacktestMetrics(
        profit_factor=1.52,
        max_drawdown_pct=6.4,
        total_trades=240,
        oos_profit_factor=1.34,
        is_oos_degradation_pct=11.8,
    )
    assert validate_backtest_gates(metrics) == []


def test_backtest_gate_reject_overfit():
    metrics = BacktestMetrics(
        profit_factor=2.40,
        max_drawdown_pct=4.0,
        total_trades=45,
        oos_profit_factor=0.95,
        is_oos_degradation_pct=60.4,
    )
    failures = validate_backtest_gates(metrics)
    assert len(failures) >= 3
