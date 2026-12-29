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
    assert payload["weeklyWorkoutGoal"] == 4
    assert payload["summary"]["workout"]["streak"] >= 1
    titles = [event["title"] for event in payload["events"]]
    assert "Morning standup" in titles


def test_dashboard_requires_password(client):
    response = client.get("/api/dashboard")
    assert response.status_code == 401
    assert client.get("/api/settings").status_code == 401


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
    powered_off = client.post("/api/settings", json={"power": "off"}).get_json()
    assert powered_off["settings"]["displayOn"] is False
    assert powered_off["screen"] == "off"
    scheduled = client.post("/api/settings", json={"power": "schedule"}).get_json()
    assert scheduled["settings"]["displayOn"] is True
    assert scheduled["settings"]["displayOnUntil"] == ""
    from app import now_local
    from display_power import screen_state
    assert scheduled["screen"] == screen_state(now_local(), scheduled["settings"])
    today = client.get("/api/dashboard").get_json()["today"]
    kept = client.post(
        "/api/settings",
        json={"dayOverride": {"date": today, "mode": "keep_on"}},
    ).get_json()
    assert kept["settings"]["dayOverrides"][today]["mode"] == "keep_on"
    look = client.post("/api/settings", json={"look": "habits"}).get_json()
    assert look["settings"]["look"] == "habits"
    clock = client.post("/api/settings", json={"look": "clock"}).get_json()
    assert clock["settings"]["look"] == "clock"
    assert client.get("/api/glance").get_json()["look"] == "clock"
    assert client.get("/api/glance").get_json()["look"] != "14:48"


def test_weekly_hours_api_can_edit_and_reset_each_weekday(client):
    client.post("/login", data={"password": "test-pass"})
    windows = [{"start": "09:00", "end": "17:00", "action": "off"}]
    for weekday, value in (("monday", windows), ("saturday", [])):
        result = client.post("/api/settings", json={"weeklyHours": {"weekday": weekday, "windows": value}})
        assert result.status_code == 200
    saved = client.get("/api/settings").get_json()["settings"]
    assert saved["weeklyWindows"] == {"monday": windows, "saturday": []}
    invalid = [{"start": "25:00", "end": "17:00", "action": "off"}]
    assert client.post(
        "/api/settings", json={"weeklyHours": {"weekday": "monday", "windows": invalid}},
    ).status_code == 400
    result = client.post("/api/settings", json={"weeklyHours": {"weekday": "saturday", "windows": None}})
    assert result.get_json()["settings"]["weeklyWindows"] == {"monday": windows}


def test_habit_appearance_reaches_wall_without_changing_saved_marks(client):
    client.post("/login", data={"password": "test-pass"})
    original = client.get("/api/glance").get_json()
    appearance = {
        "names": {"workout": " Training "},
        "colors": {"workout": "coral"},
        "order": ["read", "workout", "drink", "smoke", "noSpend"],
    }
    saved = client.post("/api/settings", json={"habitAppearance": appearance})
    assert saved.status_code == 200
    appearance["names"]["workout"] = "Training"
    assert saved.get_json()["settings"]["habitAppearance"] == appearance

    updated = client.get("/api/glance").get_json()
    assert updated["habitAppearance"] == appearance
    assert updated["days"] == original["days"]
    assert updated["summary"] == original["summary"]
    invalid = {**appearance, "order": ["workout"] * 5}
    assert client.post("/api/settings", json={"habitAppearance": invalid}).status_code == 400
    assert client.get("/api/glance").get_json()["habitAppearance"] == appearance


def test_hiding_smoke_preserves_recorded_marks(client):
    client.post("/login", data={"password": "test-pass"})
    today = client.get("/api/glance").get_json()["today"]
    client.post("/api/habits", json={"date": today, "habit": "smoke", "done": True})

    hidden = client.post("/api/settings", json={"hideSmoke": True, "look": "year"}).get_json()["settings"]
    assert hidden["hideSmoke"] is True
    response = client.get("/api/glance")
    assert response.cache_control.no_store
    wall = response.get_json()
    assert wall["hideSmoke"] is True
    assert wall["look"] == "year"
    assert wall["days"][today]["smoke"] is True
    assert client.post("/api/settings", json={"look": "invalid"}).status_code == 400
    assert client.get("/api/glance").get_json()["look"] == "year"

    client.post("/api/settings", json={"hideSmoke": False})
    dashboard = client.get("/api/dashboard").get_json()
    assert dashboard["hideSmoke"] is False
    assert dashboard["today_marks"]["smoke"] is True
    assert client.get("/api/settings").get_json()["settings"]["hideSmoke"] is False


def test_wall_theme_follows_phone_with_manual_override(client):
    client.post("/login", data={"password": "test-pass"})
    assert client.get("/api/glance").get_json()["darkMode"] is True
    assert client.get("/api/settings").get_json()["settings"]["followPhoneTheme"] is False
    client.post("/api/settings", json={"darkMode": False})
    assert client.get("/api/glance").get_json()["darkMode"] is False
    client.post("/api/settings", json={"followPhoneTheme": True, "darkMode": True, "phoneDarkMode": False})
    assert client.get("/api/glance").get_json()["darkMode"] is False
    client.post("/api/settings", json={"followPhoneTheme": False})
    assert client.get("/api/glance").get_json()["darkMode"] is True
    client.post("/api/settings", json={"followPhoneTheme": True, "phoneDarkMode": True})
    assert client.get("/api/glance").get_json()["darkMode"] is True


def test_out_of_town_day_can_be_planned_with_or_without_a_city(client):
    day = "2028-02-29"
    assert client.put(f"/api/away/{day}", json={"away": True}).status_code == 401
    client.post("/login", data={"password": "test-pass"})
    assert client.put("/api/away/2027-02-29", json={"away": True}).status_code == 400
    assert client.put(f"/api/away/{day}", json={"away": True}).get_json()["awayDay"] == {"city": ""}
    assert client.put(f"/api/away/{day}", json={"away": True, "city": " Montréal "}).get_json()["awayDay"] == {
        "city": "Montréal",
    }
    assert client.get("/api/glance").get_json()["awayDays"][day] == {"city": "Montréal"}
    assert day not in client.get("/api/dashboard").get_json()["days"]
    with app.test_client() as guest:
        assert guest.get("/api/glance", environ_overrides={"REMOTE_ADDR": "192.0.2.1"}).get_json()["awayDays"] == {}
    assert client.put(f"/api/away/{day}", json={"away": False}).get_json()["awayDay"] is None
    assert client.get("/api/glance").get_json()["awayDays"] == {}


def test_starred_day_reason_and_travel_are_independent_and_private(client):
    day = "2032-02-29"
    path = f"/api/starred/{day}"
    assert client.put(path, json={"starred": True}).status_code == 401
    client.post("/login", data={"password": "test-pass"})
    client.put(f"/api/away/{day}", json={"away": True, "city": "Montréal"})
    assert client.put("/api/starred/2031-02-29", json={"starred": True}).status_code == 400
    assert client.put(path, json={"starred": True, "reason": "x" * 121}).status_code == 400
    assert client.put(path, json={"starred": True}).get_json()["starredDay"] == {"reason": ""}
    assert client.put(path, json={"starred": True, "reason": "  Weekend trip  "}).get_json()["starredDay"] == {
        "reason": "Weekend trip",
    }
    assert client.get("/api/dashboard").get_json()["starredDays"][day] == {"reason": "Weekend trip"}
    with app.test_client() as guest:
        local_wall = guest.get("/api/glance").get_json()
        assert local_wall["starredDays"][day] == {"reason": "Weekend trip"}
        assert guest.get("/api/glance", environ_overrides={"REMOTE_ADDR": "192.0.2.1"}).get_json()["starredDays"] == {}
    assert client.put(path, json={"starred": False}).get_json()["starredDay"] is None
    wall = client.get("/api/glance").get_json()
    assert wall["starredDays"] == {}
    assert wall["awayDays"][day] == {"city": "Montréal"}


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

    assert wall_ids() == ids
    assert client.post("/api/settings", json={"showWallTasks": False}).status_code == 200
    assert wall_ids() == []
    assert len(client.get("/api/tasks").get_json()["tasks"]) == 4
    assert client.post("/api/settings", json={"showWallTasks": True}).status_code == 200
    assert wall_ids() == ids
    task = f"/api/tasks/{ids[0]}"
    assert client.patch(task, json={"completed": True}).get_json()["task"]["completed"] is True
    assert wall_ids() == ids[1:]

    assert len(client.get("/api/tasks").get_json()["tasks"]) == 4
    assert client.patch(task, json={"title": "Edited", "dueDate": day.isoformat()}).get_json()["task"]["completed"]
    assert client.patch(task, json={"completed": False}).get_json()["task"]["title"] == "Edited"
    assert wall_ids() == ids

    with app.test_client() as guest:
        remote = guest.get("/api/glance", environ_overrides={"REMOTE_ADDR": "192.0.2.1"}).get_json()
        assert remote["wallTasks"] == []
        assert remote["wallTasksLocked"] is True
        loopback = guest.get("/api/glance", environ_overrides={"REMOTE_ADDR": "::ffff:127.0.0.1"}).get_json()
        assert len(loopback["wallTasks"]) == 4
    assert client.delete(task).status_code == 200
    assert client.patch(task, json={"completed": False}).status_code == 404
    assert wall_ids() == ids[1:]

def test_habit_sync_failure_does_not_prevent_wall_task_sync(client, monkeypatch):
    import app as server

    class EndIteration(Exception):
        pass

    def fail_habit_sync(since):
        raise RuntimeError("Habit sync unavailable")

    def stop_loop(seconds):
        raise EndIteration

    tasks = {"task": {"title": "Pick up groceries", "completed": False, "dueDate": None}}
    monkeypatch.setattr(server.FIREBASE, "enabled", True)
    monkeypatch.setattr(server.FIREBASE, "pull_habits", fail_habit_sync)
    monkeypatch.setattr(server.FIREBASE, "pull_tasks", lambda open_only: tasks)
    monkeypatch.setattr(server.FIREBASE, "pull_away_days", lambda: {})
    monkeypatch.setattr(server.FIREBASE, "pull_starred_days", lambda: {"2032-02-29": {"reason": "Trip"}})
    monkeypatch.setattr(server, "sync_settings", lambda: None)
    monkeypatch.setattr(server.time, "sleep", stop_loop)
    with pytest.raises(EndIteration):
        server.firebase_loop()

    wall = client.get("/api/glance").get_json()
    assert [task["title"] for task in wall["wallTasks"]] == ["Pick up groceries"]
    assert wall["starredDays"]["2032-02-29"] == {"reason": "Trip"}
    assert "Habit sync unavailable" in wall["firebase_error"]


def test_finance_wall_rejects_lan_and_nonlocal_hosts(client, monkeypatch):
    from app import FINANCE_WALL

    monkeypatch.setattr(FINANCE_WALL, "payload", lambda: {"enabled": True, "secret_total": 1200})
    path = "/api/wall-finance"
    assert client.get(path, base_url="http://127.0.0.1").get_json()["secret_total"] == 1200
    assert client.get(path, base_url="http://foreign.test").status_code == 404
    assert client.get(path, environ_overrides={"REMOTE_ADDR": "192.0.2.1"}).status_code == 404
    assert "secret_total" not in client.get("/api/glance").get_json()


def test_wall_refreshes_entry_coverage_without_needing_a_transaction(monkeypatch):
    from unittest.mock import Mock
    from finance_wall import FinanceWall

    wall = FinanceWall({})
    wall.owner = "owner"
    revision = "first"
    through = ""

    def firestore(_method, url):
        result = Mock()
        if url.endswith("/wall"):
            result.status_code = 200
            result.json.return_value = {"fields": {"enabled": {"booleanValue": True}}}
        elif url.endswith("/revision"):
            result.status_code = 200
            result.json.return_value = {"updateTime": revision}
        else:
            result.status_code = 200 if through else 404
            result.json.return_value = {"fields": {"through": {"stringValue": through}}}
        return result

    monkeypatch.setattr(wall.client, "_request", firestore)
    monkeypatch.setattr(wall.client, "_base", lambda: "https://example.test")
    monkeypatch.setattr(wall.client, "_collection", lambda _path: {})
    wall.refresh()
    assert wall.payload()["data"]["enteredThrough"] == ""
    revision, through = "second", "2027-01-12"
    wall.refresh()
    assert wall.payload()["data"]["enteredThrough"] == "2027-01-12"
    assert wall.payload()["data"]["entries"] == []
    revision, through = "third", ""
    wall.refresh()
    assert wall.payload()["data"]["enteredThrough"] == ""
