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


def test_past_habits_workout_details_and_sleep_are_independent(client):
    from datetime import date, timedelta

    client.post("/login", data={"password": "test-pass"})
    today = date.fromisoformat(client.get("/api/dashboard").get_json()["today"])
    yesterday = (today - timedelta(days=1)).isoformat()
    tomorrow = (today + timedelta(days=1)).isoformat()

    assert client.post("/api/habits", json={"date": tomorrow, "habit": "read", "done": True}).status_code == 400
    assert client.put(f"/api/sleep/{tomorrow}", json={"sleepMinutes": 480}).status_code == 400
    assert client.post("/api/habits", json={"date": "2026-02-30", "habit": "read", "done": True}).status_code == 400

    for day in (yesterday, today.isoformat()):
        result = client.post("/api/habits", json={"date": day, "habit": "noSpend", "done": True}).get_json()
    assert result["summary"]["noSpend"]["streak"] == 2
    assert client.post("/api/habits", json={"date": yesterday, "habit": "noSpend", "done": False}).get_json()[
        "summary"
    ]["noSpend"]["streak"] == 1

    assert client.put(f"/api/sleep/{yesterday}", json={"sleepMinutes": 0}).status_code == 400
    assert client.put(f"/api/sleep/{yesterday}", json={"sleepMinutes": 455}).get_json()["marks"]["sleepMinutes"] == 455
    workout = {"date": yesterday, "habit": "workout", "done": True, "workoutType": "other", "workoutOther": "Row"}
    assert client.post("/api/habits", json=workout).get_json()["marks"]["workoutOther"] == "Row"
    workout["done"] = False
    cleared = client.post("/api/habits", json=workout).get_json()["marks"]
    assert "workoutType" not in cleared
    assert cleared["sleepMinutes"] == 455
    assert "sleepMinutes" not in client.get("/api/glance").get_json()["days"][yesterday]
    assert "sleepMinutes" not in client.put(f"/api/sleep/{yesterday}", json={"sleepMinutes": None}).get_json()["marks"]


def test_task_changes_reach_wall_and_keep_completed_tasks_in_controller(client):
    from datetime import date, timedelta
    from uuid import uuid4

    assert client.get("/api/tasks").status_code == 401
    client.post("/login", data={"password": "test-pass"})
    day = date.fromisoformat(client.get("/api/dashboard").get_json()["today"])
    ids = [str(uuid4()) for _ in range(4)]
    dates = [(day - timedelta(days=1)).isoformat(), day.isoformat(), (day + timedelta(days=1)).isoformat(), None]
    for index, (task_id, due) in enumerate(zip(ids, dates)):
        response = client.patch(f"/api/tasks/{task_id}", json={"title": f"Task {index}", "completed": False, "dueDate": due})
        assert response.status_code == 200

    def wall_ids():
        return [task["id"] for task in client.get("/api/glance").get_json()["wallTasks"]]

    assert wall_ids() == ids[:2]
    task = f"/api/tasks/{ids[0]}"
    assert client.patch(task, json={"completed": True}).get_json()["task"]["completed"] is True
    assert wall_ids() == [ids[1]]
    assert len(client.get("/api/tasks").get_json()["tasks"]) == 4
    assert client.patch(task, json={"title": "Edited", "dueDate": day.isoformat()}).get_json()["task"]["completed"]
    assert client.patch(task, json={"completed": False}).get_json()["task"]["title"] == "Edited"
    assert wall_ids() == ids[:2]

    with app.test_client() as guest:
        assert guest.get("/api/glance", environ_overrides={"REMOTE_ADDR": "192.0.2.1"}).get_json()["wallTasks"] == []
        assert len(guest.get("/api/glance").get_json()["wallTasks"]) == 2
    assert client.delete(task).status_code == 200
    assert client.patch(task, json={"completed": False}).status_code == 404
    assert wall_ids() == [ids[1]]
