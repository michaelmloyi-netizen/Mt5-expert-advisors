import json
import os
import subprocess
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, Optional

try:
    from composio import ComposioToolSet
except ImportError:
    ComposioToolSet = None  # type: ignore


class MT5ComposioOrchestrator:
    """Orchestrates MT5 build/health artifacts and dispatches Composio actions."""

    def __init__(self, api_key: Optional[str] = None, entity_id: str = "default") -> None:
        self.api_key = api_key or os.getenv("COMPOSIO_API_KEY", "")
        self.entity_id = entity_id
        self.toolset = (
            ComposioToolSet(api_key=self.api_key, entity_id=self.entity_id)
            if (ComposioToolSet and self.api_key)
            else None
        )

    def compile_mql5(self, metaeditor_path: str, mq5_file: str, log_file: str) -> bool:
        cmd = [metaeditor_path, f"/compile:{mq5_file}", f"/log:{log_file}"]
        proc = subprocess.run(cmd, capture_output=True, text=True, check=False)
        log_text = Path(log_file).read_text(errors="replace") if Path(log_file).exists() else ""
        has_errors = "0 errors" not in log_text.lower() and proc.returncode != 0
        return not has_errors

    def trigger_action(self, action: str, params: Dict[str, Any]) -> Dict[str, Any]:
        payload = {
            "timestamp": datetime.now(timezone.utc).isoformat(),
            "action": action,
            "params": params,
        }
        if not self.toolset:
            return {"status": "dry_run", "payload": payload}
        result = self.toolset.execute_action(action=action, params=params)
        return {"status": "executed", "payload": payload, "result": result}

    def notify_status(self, title: str, details: str, severity: str = "INFO") -> Dict[str, Any]:
        issue_action = os.getenv("COMPOSIO_ALERT_ACTION", "GITHUB_CREATE_AN_ISSUE")
        if issue_action == "GITHUB_CREATE_AN_ISSUE" and os.getenv("GITHUB_TARGET_REPO"):
            owner, repo = os.getenv("GITHUB_TARGET_REPO").split("/", 1)
            return self.trigger_action(
                issue_action,
                {
                    "owner": owner,
                    "repo": repo,
                    "title": f"[{severity}] {title}",
                    "body": f"{details}\n\nGenerated at {datetime.now(timezone.utc).isoformat()}",
                },
            )
        return self.trigger_action(
            issue_action,
            {"title": title, "details": details, "severity": severity},
        )


if __name__ == "__main__":
    orch = MT5ComposioOrchestrator()
    res = orch.notify_status(
        title="MarketShiftScalper Telemetry Check",
        details="Orchestrator health probe completed.",
        severity="INFO",
    )
    print(json.dumps(res, indent=2))
