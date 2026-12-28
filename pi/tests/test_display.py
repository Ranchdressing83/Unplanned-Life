from datetime import datetime
from zoneinfo import ZoneInfo

from display_power import default_display_settings, screen_state

TZ = ZoneInfo("America/New_York")


def at(hour, minute=0):
    return datetime(2026, 12, 28, hour, minute, tzinfo=TZ)


def test_default_off_windows():
    settings = default_display_settings()
    assert screen_state(at(6, 59), settings) == "off"
    assert screen_state(at(7, 0), settings) == "on"
    assert screen_state(at(9, 59), settings) == "on"
    assert screen_state(at(10, 0), settings) == "off"
    assert screen_state(at(17, 59), settings) == "off"
    assert screen_state(at(18, 0), settings) == "on"
    assert screen_state(at(23, 0), settings) == "on"
    assert screen_state(at(0, 0), settings) == "off"


def test_manual_off_overrides_schedule():
    settings = default_display_settings()
    settings["displayOn"] = False
    assert screen_state(at(20), settings) == "off"


def test_keep_on_for_work_from_home_day():
    settings = default_display_settings()
    settings["dayOverrides"] = {"2026-12-28": {"mode": "keep_on"}}
    assert screen_state(at(12), settings) == "on"
    assert screen_state(at(3), settings) == "on"


def test_custom_windows_for_one_day():
    settings = default_display_settings()
    settings["dayOverrides"] = {
        "2026-12-28": {
            "mode": "custom",
            "windows": [{"start": "13:00", "end": "14:00", "action": "dim"}],
        }
    }
    assert screen_state(at(12), settings) == "on"
    assert screen_state(at(13, 30), settings) == "dim"
    assert screen_state(at(15), settings) == "on"
