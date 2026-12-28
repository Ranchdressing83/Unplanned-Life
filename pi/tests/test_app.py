import os
from pathlib import Path

import pytest

os.environ["UNPLANNED_LOCAL"] = "1"
os.environ["UNPLANNED_CACHE"] = str(Path("/tmp/unplanned-life-test.sqlite"))
os.environ["UNPLANNED_ICS_FILE"] = str(Path(__file__).resolve().parents[2] / "sample" / "demo.ics")
os.environ["UNPLANNED_DASHBOARD_PASSWORD"] = "test-pass"
os.environ["UNPLANNED_SETTINGS"] = str(Path("/tmp/unplanned-missing-settings.json"))

from app import CACHE, app, refresh_calendar, seed_local_demo  # noqa: E402


@pytest.fixture
def client(tmp_path):
    cache_file = Path(os.environ["UNPLANNED_CACHE"])
    if cache_file.exists():
        cache_file.unlink()
    CACHE.path = cache_file
    CACHE._init()
    seed_local_demo()
    refresh_calendar()
    app.config["TESTING"] = True
    with app.test_client() as test_client:
        yield test_client


def test_glance_api_has_habits_and_events(client):
    payload = client.get("/api/glance").get_json()
    assert payload["timezone"] == "America/New_York"
    assert "workout" in payload["summary"]
    assert payload["summary"]["workout"]["streak"] >= 1
    titles = [event["title"] for event in payload["events"]]
    assert "Morning standup" in titles


def test_dashboard_requires_password(client):
    response = client.get("/api/dashboard")
    assert response.status_code == 401


def test_check_and_uncheck_habit(client):
    client.post("/login", data={"password": "test-pass"})
    today = client.get("/api/dashboard").get_json()["today"]
    checked = client.post("/api/habits", json={"date": today, "habit": "smoke", "done": True}).get_json()
    assert checked["marks"]["smoke"] is True
    unchecked = client.post("/api/habits", json={"date": today, "habit": "smoke", "done": False}).get_json()
    assert unchecked["marks"]["smoke"] is False


def test_display_and_day_override(client):
    client.post("/login", data={"password": "test-pass"})
    off = client.post("/api/settings", json={"displayOn": False}).get_json()
    assert off["settings"]["displayOn"] is False
    on = client.post("/api/settings", json={"displayOn": True}).get_json()
    assert on["settings"]["displayOn"] is True
    today = client.get("/api/dashboard").get_json()["today"]
    kept = client.post(
        "/api/settings",
        json={"dayOverride": {"date": today, "mode": "keep_on"}},
    ).get_json()
    assert kept["settings"]["dayOverrides"][today]["mode"] == "keep_on"
    look = client.post("/api/settings", json={"look": "habits"}).get_json()
    assert look["settings"]["look"] == "habits"
