import csv
import os
from pathlib import Path
from typing import Dict, List


def parse_telemetry_csv(csv_path: Path) -> Dict[str, object]:
    if not csv_path.exists():
        return {"exists": False, "rows": 0, "errors": [], "last_row": None}

    errors: List[str] = []
    rows: List[Dict[str, str]] = []
    with csv_path.open("r", encoding="utf-8", errors="replace") as fh:
        reader = csv.DictReader(fh)
        for row in reader:
            rows.append(row)
            if row.get("level") in {"ERROR", "WARN"}:
                errors.append(f"{row.get('timestamp_utc_srv')} [{row.get('level')}] {row.get('message')}")

    return {
        "exists": True,
        "rows": len(rows),
        "errors": errors[-10:],
        "last_row": rows[-1] if rows else None,
    }


def evaluate_live_guards(
    equity: float,
    day_start_equity: float,
    open_positions: int,
    max_open_positions: int,
    max_daily_loss_pct: float,
) -> List[str]:
    alerts: List[str] = []
    if day_start_equity > 0:
        dd_pct = ((equity - day_start_equity) / day_start_equity) * 100.0
        if dd_pct <= -abs(max_daily_loss_pct):
            alerts.append(f"Daily drawdown breach: {dd_pct:.2f}% (limit -{max_daily_loss_pct:.2f}%)")
    if open_positions > max_open_positions:
        alerts.append(f"Open positions {open_positions} > max {max_open_positions}")
    return alerts


if __name__ == "__main__":
    default_csv = Path(os.getenv("MT5_TELEMETRY_CSV", "MarketShiftScalper_telemetry.csv"))
    summary = parse_telemetry_csv(default_csv)
    print(summary)
