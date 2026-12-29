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


def test_follow_schedule_after_manual_off_honors_off_windows():
    settings = default_display_settings()
    settings["displayOn"] = False
    assert screen_state(at(10, 11), settings) == "off"
    settings["displayOn"] = True
    settings["displayOnUntil"] = ""
    assert screen_state(at(9, 0), settings) == "on"
    assert screen_state(at(10, 11), settings) == "off"
    assert screen_state(at(18, 0), settings) == "on"
    settings["weeklyWindows"] = {
        "monday": [
            {"start": "00:00", "end": "07:00", "action": "off"},
            {"start": "10:00", "end": "18:00", "action": "off"},
        ],
    }
    tuesday_morning = at(10, 11).replace(day=29)
    assert tuesday_morning.strftime("%A") == "Tuesday"
    assert screen_state(tuesday_morning, settings) == "off"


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


def test_temporary_wake_resumes_existing_schedule():
    from datetime import timedelta

    settings = default_display_settings()
    settings["displayOnUntil"] = (at(11) + timedelta(hours=1)).isoformat()
    assert screen_state(at(11), settings) == "on"
    assert screen_state(at(12), settings) == "off"
    settings["displayOn"] = False
    assert screen_state(at(11), settings) == "off"


def test_recurring_hours_are_independent_and_date_overrides_win():
    settings = default_display_settings()
    settings["weeklyWindows"] = {
        "monday": [{"start": "08:00", "end": "09:00", "action": "off"}],
        "saturday": [],
    }
    assert screen_state(at(8), settings) == "off"
    assert screen_state(at(10), settings) == "on"
    assert screen_state(at(10).replace(day=29), settings) == "off"
    assert screen_state(at(10).replace(day=26), settings) == "on"
    assert screen_state(at(8).replace(year=2027, month=1, day=4), settings) == "off"
    settings["dayOverrides"]["2026-12-28"] = {"mode": "keep_on"}
    assert screen_state(at(8), settings) == "on"


def test_recurring_overnight_window_starts_on_selected_day():
    settings = default_display_settings()
    settings["weeklyWindows"] = {
        "sunday": [{"start": "22:00", "end": "08:00", "action": "off"}],
        "monday": [],
    }
    assert screen_state(at(2).replace(day=27), settings) == "on"
    assert screen_state(at(22).replace(day=27), settings) == "off"
    assert screen_state(at(7, 59), settings) == "off"
    assert screen_state(at(8), settings) == "on"
    settings["dayOverrides"]["2026-12-27"] = {"mode": "keep_on"}
    assert screen_state(at(7, 59), settings) == "on"


def _wayland_listing(output="HDMI-A-2", enabled="yes"):
    return f'{output} "Test monitor"\n  Enabled: {enabled}\n'


def test_wayland_command_blanks_without_disabling_output(monkeypatch):
    import display_power

    commands = []

    def fake_run(command, env):
        commands.append(command)
        if command == ["wlr-randr"]:
            return _wayland_listing()
        return ""

    monkeypatch.setenv("WAYLAND_DISPLAY", "wayland-1")
    monkeypatch.setattr(display_power, "_run", fake_run)

    assert display_power.apply_screen_state("off", "HDMI-A-2") == "Wayland"
    assert display_power.apply_screen_state("on", "HDMI-A-2") == "Wayland"
    assert ["wlr-randr", "--output", "HDMI-A-2", "--off"] not in commands
    assert commands == [
        ["wlr-randr"],
        ["wlopm", "--off", "HDMI-A-2"],
        ["wlr-randr"],
        ["wlopm", "--on", "HDMI-A-2"],
    ]


def test_wayland_on_recovers_output_left_disabled(monkeypatch):
    import display_power

    commands = []
    enabled = {"value": "no"}

    def fake_run(command, env):
        commands.append(command)
        if command == ["wlr-randr"]:
            return _wayland_listing(enabled=enabled["value"])
        if command == ["wlr-randr", "--output", "HDMI-A-2", "--on"]:
            enabled["value"] = "yes"
            return ""
        return ""

    monkeypatch.setenv("WAYLAND_DISPLAY", "wayland-1")
    monkeypatch.setattr(display_power, "_run", fake_run)

    assert display_power.apply_screen_state("on", "HDMI-A-2") == "Wayland"
    assert commands == [
        ["wlr-randr"],
        ["wlr-randr", "--output", "HDMI-A-2", "--on"],
        ["wlopm", "--on", "HDMI-A-2"],
    ]


def test_wayland_failure_does_not_report_videocore_success(monkeypatch):
    import display_power

    commands = []

    def fake_run(command, env):
        commands.append(command)
        if command == ["wlr-randr"]:
            return _wayland_listing()
        if command[0] == "wlopm":
            return None
        if command[0] == "vcgencmd":
            return "display_power=1"
        return ""

    monkeypatch.setenv("WAYLAND_DISPLAY", "wayland-1")
    monkeypatch.setattr(display_power, "_run", fake_run)

    assert display_power.apply_screen_state("on", "HDMI-A-2") is None
    assert all(command[0] != "vcgencmd" for command in commands)
    assert all(command[0] != "xset" for command in commands)


def test_x11_still_uses_dpms_when_wayland_is_absent(monkeypatch):
    import display_power

    commands = []
    monkeypatch.delenv("WAYLAND_DISPLAY", raising=False)
    monkeypatch.setattr(display_power.Path, "glob", lambda self, pattern: [])
    monkeypatch.setattr(
        display_power,
        "_run",
        lambda command, env: commands.append(command) or "",
    )

    assert display_power.apply_screen_state("off") == "X11 DPMS"
    assert commands == [["xset", "dpms", "force", "off"]]
