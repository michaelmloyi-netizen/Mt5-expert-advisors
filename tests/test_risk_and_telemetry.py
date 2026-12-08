from pathlib import Path
from scripts.mt5_health_monitor import evaluate_live_guards, parse_telemetry_csv


def test_daily_loss_circuit_breaker():
    alerts = evaluate_live_guards(
        equity=9790.0,
        day_start_equity=10000.0,
        open_positions=1,
        max_open_positions=1,
        max_daily_loss_pct=2.0,
    )
    assert len(alerts) == 1
    assert "Daily drawdown breach" in alerts[0]


def test_parse_telemetry_csv(tmp_path: Path):
    log_file = tmp_path / "MarketShiftScalper_telemetry.csv"
    log_file.write_text(
        "timestamp_utc_srv,level,message,balance,equity\n"
        "2026.12.08 10:00:00,INFO,Initialized,10000.00,10000.00\n"
        "2026.12.08 10:15:00,ERROR,Attempt 1 failed,10000.00,10000.00\n",
        encoding="utf-8",
    )
    res = parse_telemetry_csv(log_file)
    assert res["exists"] is True
    assert res["rows"] == 2
    assert len(res["errors"]) == 1
