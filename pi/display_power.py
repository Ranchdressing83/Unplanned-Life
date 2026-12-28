"""Decide whether the glance screen should be on, dim, or off."""

from __future__ import annotations

import subprocess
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
    if isinstance(raw.get("defaultWindows"), list) and raw["defaultWindows"]:
        settings["defaultWindows"] = raw["defaultWindows"]
    if isinstance(raw.get("dayOverrides"), dict):
        settings["dayOverrides"] = raw["dayOverrides"]
    return settings


def screen_state(now: datetime, settings: dict) -> str:
    settings = normalize_settings(settings)
    if not settings["displayOn"]:
        return "off"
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


def apply_screen_state(state: str) -> None:
    """Best-effort HDMI/backlight control on a Raspberry Pi."""
    if state == "off":
        _run(["vcgencmd", "display_power", "0"])
        _run(["xset", "dpms", "force", "off"])
        return
    _run(["vcgencmd", "display_power", "1"])
    _run(["xset", "dpms", "force", "on"])
    if state == "dim":
        _run(["xrandr", "--brightness", "0.3"])
    else:
        _run(["xrandr", "--brightness", "1"])


def _run(command: list[str]) -> None:
    try:
        subprocess.run(
            command,
            check=False,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            timeout=5,
        )
    except (FileNotFoundError, subprocess.TimeoutExpired, OSError):
        return
