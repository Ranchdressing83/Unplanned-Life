"""Load private settings from outside git, with safe defaults."""

from __future__ import annotations

import json
import os
from pathlib import Path

DEFAULT_TIMEZONE = "America/New_York"
DEFAULT_WINDOWS = [
    {"start": "00:00", "end": "07:00", "action": "off"},
    {"start": "10:00", "end": "18:00", "action": "off"},
]
HABITS = ("workout", "read", "drink", "smoke", "noSpend")
HABIT_LABELS = {
    "workout": "Workout",
    "read": "Read",
    "drink": "Drink",
    "smoke": "Smoke",
    "noSpend": "No Spend Day",
}

PLACEHOLDER_MARKERS = (
    "PASTE_OUTLOOK_ICS_URL_HERE",
    "YOUR_FIREBASE_",
    "YOUR_SIGN_IN_",
    "CHANGE_ME",
)


def default_settings_path() -> Path:
    env = os.environ.get("UNPLANNED_SETTINGS")
    if env:
        return Path(env).expanduser()
    return Path.home() / ".config" / "unplanned-life" / "settings.json"


def cache_path() -> Path:
    env = os.environ.get("UNPLANNED_CACHE")
    if env:
        return Path(env).expanduser()
    local = Path(__file__).resolve().parent / "data" / "cache.sqlite"
    if os.environ.get("UNPLANNED_LOCAL") == "1":
        return local
    return Path.home() / ".local" / "share" / "unplanned-life" / "cache.sqlite"


def _is_placeholder(value: object) -> bool:
    if not isinstance(value, str) or not value.strip():
        return True
    return any(marker in value for marker in PLACEHOLDER_MARKERS)


def load_settings(path: Path | None = None) -> dict:
    settings_path = path or default_settings_path()
    data: dict = {}
    if settings_path.is_file():
        with settings_path.open(encoding="utf-8") as handle:
            loaded = json.load(handle)
        if isinstance(loaded, dict):
            data = loaded

    ics_url = os.environ.get("UNPLANNED_ICS_URL") or data.get("ics_url") or ""
    ics_file = os.environ.get("UNPLANNED_ICS_FILE")
    if ics_file:
        ics_url = str(Path(ics_file).expanduser().resolve())

    firebase = data.get("firebase") if isinstance(data.get("firebase"), dict) else {}
    finance_wall = data.get("finance_wall") if isinstance(data.get("finance_wall"), dict) else {}
    password = os.environ.get("UNPLANNED_DASHBOARD_PASSWORD") or data.get(
        "dashboard_password"
    )

    return {
        "path": str(settings_path),
        "timezone": data.get("timezone") or DEFAULT_TIMEZONE,
        "ics_url": "" if _is_placeholder(ics_url) else str(ics_url).strip(),
        "dashboard_password": "" if _is_placeholder(password) else str(password),
        "listen_host": data.get("listen_host") or "0.0.0.0",
        "listen_port": int(data.get("listen_port") or 5000),
        "apply_display_power": bool(data.get("apply_display_power")),
        "display_output": data.get("display_output") or "HDMI-A-1",
        "finance_wall": {key: "" if _is_placeholder(finance_wall.get(key)) else finance_wall[key]
                         for key in ("owner_uid", "email", "password")},
        "firebase": {
            "project_id": ""
            if _is_placeholder(firebase.get("project_id"))
            else str(firebase.get("project_id") or ""),
            "api_key": ""
            if _is_placeholder(firebase.get("api_key"))
            else str(firebase.get("api_key") or ""),
            "owner_email": ""
            if _is_placeholder(firebase.get("owner_email"))
            else str(firebase.get("owner_email") or ""),
            "owner_password": ""
            if _is_placeholder(firebase.get("owner_password"))
            else str(firebase.get("owner_password") or ""),
            "service_account_path": str(firebase.get("service_account_path") or ""),
        },
    }


def firebase_configured(settings: dict) -> bool:
    fb = settings.get("firebase") or {}
    if not fb.get("project_id"):
        return False
    if fb.get("service_account_path") and Path(fb["service_account_path"]).is_file():
        return True
    return bool(fb.get("api_key") and fb.get("owner_email") and fb.get("owner_password"))
