"""Decide whether the glance screen should be on, dim, or off."""

from __future__ import annotations

import os
import subprocess
from pathlib import Path
from datetime import datetime


def _parse_hhmm(value: str) -> tuple[int, int]:
    hour, minute = value.split(":")
    return int(hour), int(minute)


def _minutes(value: str) -> int:
    hour, minute = _parse_hhmm(value)
    return hour * 60 + minute


def in_window(now: datetime, start: str, end: str) -> bool:
    current = now.hour * 60 + now.minute
    start_m = _minutes(start)
    end_m = _minutes(end)
    if start_m == end_m:
        return False
    if start_m < end_m:
        return start_m <= current < end_m
    return current >= start_m or current < end_m


def default_display_settings() -> dict:
    return {
        "look": "month",
        "darkMode": True,
        "displayOn": True,
        "displayOnUntil": "",
        "defaultWindows": [
            {"start": "00:00", "end": "07:00", "action": "off"},
            {"start": "10:00", "end": "18:00", "action": "off"},
        ],
        "dayOverrides": {},
    }


def normalize_settings(raw: dict | None) -> dict:
    settings = default_display_settings()
    if not raw:
        return settings
    if raw.get("look") in ("month", "habits"):
        settings["look"] = raw["look"]
    if "darkMode" in raw:
        settings["darkMode"] = bool(raw["darkMode"])
    if "displayOn" in raw:
        settings["displayOn"] = bool(raw["displayOn"])
    if isinstance(raw.get("displayOnUntil"), str):
        settings["displayOnUntil"] = raw["displayOnUntil"]
    if isinstance(raw.get("defaultWindows"), list) and raw["defaultWindows"]:
        settings["defaultWindows"] = raw["defaultWindows"]
    if isinstance(raw.get("dayOverrides"), dict):
        settings["dayOverrides"] = raw["dayOverrides"]
    return settings


def screen_state(now: datetime, settings: dict) -> str:
    settings = normalize_settings(settings)
    if not settings["displayOn"]:
        return "off"
    until = settings["displayOnUntil"]
    if until:
        try:
            end = datetime.fromisoformat(until.replace("Z", "+00:00"))
            if end.tzinfo is not None and now < end:
                return "on"
        except (ValueError, TypeError):
            pass
    day_key = now.date().isoformat()
    override = settings["dayOverrides"].get(day_key) or {}
    mode = override.get("mode") or "default"
    if mode == "keep_on":
        return "on"
    windows = settings["defaultWindows"]
    if mode == "custom" and isinstance(override.get("windows"), list):
        windows = override["windows"]
    for window in windows:
        start = window.get("start")
        end = window.get("end")
        if not start or not end:
            continue
        if in_window(now, start, end):
            action = window.get("action") or "off"
            return "dim" if action == "dim" else "off"
    return "on"


def apply_screen_state(state: str, output: str = "HDMI-A-1") -> str | None:
    """Return the control that accepted the request, or None if none worked."""
    on = state != "off"
    env = os.environ.copy()
    runtime = Path(env.setdefault("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}"))
    sockets = sorted(path.name for path in runtime.glob("wayland-*") if path.is_socket())
    if env.get("WAYLAND_DISPLAY") or sockets:
        env.setdefault("WAYLAND_DISPLAY", sockets[0] if sockets else "wayland-0")
        if _run(["wlr-randr", "--output", output, "--on" if on else "--off"], env) is not None:
            return "Wayland"
    env.setdefault("DISPLAY", ":0")
    if _run(["xset", "dpms", "force", "on" if on else "off"], env) is not None:
        return "X11 DPMS"
    value = "1" if on else "0"
    result = _run(["vcgencmd", "display_power", value], env)
    if result is not None and f"display_power={value}" in result:
        return "VideoCore"
    return None


def _run(command: list[str], env: dict) -> str | None:
    try:
        result = subprocess.run(command, capture_output=True, text=True, env=env, timeout=5)
        return result.stdout if result.returncode == 0 else None
    except (subprocess.TimeoutExpired, OSError):
        return None
