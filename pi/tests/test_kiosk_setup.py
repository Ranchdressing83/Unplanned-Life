from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def _read(relative: str) -> str:
    return (ROOT / relative).read_text(encoding="utf-8")


def test_kiosk_script_relaunches_chromium_and_clears_stale_locks():
    script = _read("scripts/start-kiosk.sh")
    assert "while true; do" in script
    assert "flock -n 9" in script
    assert "SingletonLock" in script
    assert "--disable-session-crashed-bubble" in script
    assert "--hide-crash-restore-bubble" in script
    assert "--no-first-run" in script
    assert "exec \"${BROWSER}\"" not in script
    assert "--ozone-platform=wayland" in script


def test_install_sets_up_labwc_linger_and_kiosk_service():
    script = _read("scripts/install-on-pi.sh")
    assert "unplanned-life-kiosk.service" in script
    assert "enable-linger" in script
    assert ".config/labwc" in script or "LABWC_DIR" in script
    assert "start-kiosk-session.sh" in script
    assert "wayfire.ini" in script
    assert "unplanned-life-kiosk.desktop" in script
    assert "Keeping existing" in script


def test_deploy_applies_setup_and_restarts_kiosk():
    script = _read("scripts/deploy-to-pi.sh")
    assert "./scripts/install-on-pi.sh" in script
    assert "unplanned-life-kiosk.service" in script
    assert "pi-deploy.local" in script
    assert "FirebaseConfig.plist" in script
    assert "settings.json" in script
    assert "cache.sqlite" not in script or "SQLite cache stay" in script
    assert "pranch.local" not in script
    assert "pranchero" not in script
    assert script.index("/health") < script.index("restart unplanned-life-kiosk.service")
    assert "is-active --quiet unplanned-life-kiosk.service" in script


def test_display_power_never_disables_wayland_output():
    source = _read("pi/display_power.py")
    assert "wlopm" in source
    assert '"--off"' in source
    assert '["wlr-randr", "--output", output, "--on" if on else "--off"]' not in source


def test_dashboard_explains_follow_schedule_off_hours():
    source = _read("pi/static/dashboard.js")
    assert "Follow schedule uses Eastern display hours" in source
    assert "stays off during an off window" in source


def test_local_rules_allow_starred_days():
    source = _read("firebase/firestore.rules")
    assert "match /starredDays/{day}" in source
    assert "request.resource.data.reason is string" in source
