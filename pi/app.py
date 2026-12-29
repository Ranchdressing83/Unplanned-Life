"""Local glance server and home Wi-Fi dashboard for the habit calendar."""

from __future__ import annotations

import calendar as calmod
import ipaddress
import threading
import time
from datetime import date, datetime, timedelta, timezone
from functools import wraps
from uuid import UUID
from zoneinfo import ZoneInfo

from flask import (
    Flask,
    jsonify,
    redirect,
    render_template,
    request,
    session,
    url_for,
)

from cache import Cache
from calendar_ics import calendar_window, events_by_date, fetch_events
from config import HABIT_LABELS, HABITS, cache_path, load_settings
from display_power import (
    WEEKDAYS,
    WALL_LOOKS,
    apply_screen_state,
    default_display_settings,
    normalize_settings,
    screen_state,
    validate_habit_appearance,
    validate_windows,
)
from finance_wall import FinanceWall
from firebase_sync import FirebaseSync
from glance_feeds import fetch_arrivals, fetch_precipitation
from habits import WEEKLY_WORKOUT_GOAL, WORKOUT_TYPES, canonical_date, summarize

SETTINGS = load_settings()
TZ = ZoneInfo(SETTINGS["timezone"])
CACHE = Cache(cache_path())
FIREBASE = FirebaseSync(SETTINGS)
FINANCE_WALL = FinanceWall(SETTINGS)
STATE_LOCK = threading.Lock()
DISPLAY_LOCK = threading.Lock()
POWER = {"status": "pending"}
FEEDS = {"subway": None, "precipitation": None}

app = Flask(__name__)
app.secret_key = SETTINGS.get("dashboard_password") or "local-dev-only"


def now_local() -> datetime:
    return datetime.now(TZ)


def today_local() -> date:
    return now_local().date()


def display_settings() -> dict:
    return normalize_settings(CACHE.get_json("display", default_display_settings()))


def calendar_snapshot() -> dict:
    return CACHE.get_json(
        "calendar",
        {"events": [], "fetchedAt": "", "stale": False, "error": ""},
    )


def refresh_calendar() -> None:
    source = SETTINGS.get("ics_url") or ""
    if not source:
        return
    try:
        today = today_local()
        events = fetch_events(source, SETTINGS["timezone"], today)
        start, end = (day.isoformat() for day in calendar_window(today))
        year_prefix = f"{today.year:04d}-"
        snapshot = {
            "events": [event for event in events
                       if any(start <= day <= end for day in (event["dates"] or [event["start_date"]]))],
            "yearEventDates": sorted({
                day for event in events for day in event["dates"] if day.startswith(year_prefix)
            }),
            "fetchedAt": now_local().isoformat(timespec="seconds"),
            "stale": False,
            "error": "",
        }
        CACHE.set_json("calendar", snapshot)
        if FIREBASE.enabled:
            try:
                FIREBASE.push_calendar_snapshot(snapshot)
            except Exception as exc:  # noqa: BLE001
                CACHE.set_json("firebase_error", str(exc))
    except Exception as exc:  # noqa: BLE001
        snapshot = calendar_snapshot()
        snapshot["stale"] = True
        snapshot["error"] = str(exc)
        CACHE.set_json("calendar", snapshot)


def sync_settings() -> None:
    with STATE_LOCK:
        CACHE.set_json("display", FIREBASE.pull_settings())


def sync_habits(since: str | None) -> str:
    with STATE_LOCK:
        days, cursor = FIREBASE.pull_habits(since)
        CACHE.replace_days(days)
        return cursor


def sync_open_tasks() -> None:
    with STATE_LOCK:
        CACHE.set_json("open_tasks", FIREBASE.pull_tasks(open_only=True))


def sync_away_days() -> None:
    with STATE_LOCK:
        CACHE.set_json("away_days", FIREBASE.pull_away_days())


def sync_starred_days() -> None:
    with STATE_LOCK:
        CACHE.set_json("starred_days", FIREBASE.pull_starred_days())


def apply_display() -> None:
    with DISPLAY_LOCK:
        state = screen_state(now_local(), display_settings())
        if not SETTINGS.get("apply_display_power"):
            POWER.update(state=state, status="disabled", method=None)
            return
        # Re-apply every cycle so a monitor that wakes itself, or an output
        # left disabled by an earlier blanking method, is corrected quickly.
        method = apply_screen_state(state, SETTINGS["display_output"])
        POWER.update(state=state, status="accepted" if method else "unavailable", method=method)


def periodically(seconds, action) -> None:
    while True:
        try:
            action()
        except Exception:
            app.logger.exception("Background refresh failed")
        time.sleep(seconds)


def firebase_loop() -> None:
    cursor = None
    last_activity = -60.0
    last_full = -21600.0
    errors = {}
    while True:
        now = time.monotonic()
        jobs = [("Settings", sync_settings)]
        if now - last_activity >= 30:
            last_activity = now
            jobs.extend([("Tasks", sync_open_tasks), ("Travel", sync_away_days), ("Stars", sync_starred_days)])
            full = cursor is None or now - last_full >= 21600
            try:
                cursor = sync_habits(None if full else cursor)
                if full:
                    last_full = now
                errors.pop("Habits", None)
            except Exception as exc:
                errors["Habits"] = str(exc)
        for name, sync in jobs:
            try:
                sync()
                errors.pop(name, None)
            except Exception as exc:
                errors[name] = str(exc)
        CACHE.set_json("firebase_error", " · ".join(f"{name}: {error}" for name, error in errors.items()))
        time.sleep(8)


def refresh_subway() -> None:
    try:
        FEEDS["subway"] = fetch_arrivals(int(time.time()))
    except Exception:
        FEEDS["subway"] = None


def refresh_precipitation() -> None:
    try:
        FEEDS["precipitation"] = fetch_precipitation(datetime.now(ZoneInfo("America/New_York")).date().isoformat())
    except Exception:
        FEEDS["precipitation"] = None


def listed_tasks(tasks: dict) -> list[dict]:
    return sorted(
        ({**item, "id": key} for key, item in tasks.items()),
        key=lambda item: (item.get("dueDate") or "9999-12-31", item["title"].casefold(), item["id"]),
    )


def wall_tasks() -> list[dict]:
    key = "open_tasks" if FIREBASE.enabled else "tasks"
    return [task for task in listed_tasks(CACHE.get_json(key, {})) if not task["completed"]]


def save_day_changes(day: str, changes: dict) -> dict:
    with STATE_LOCK:
        if FIREBASE.enabled:
            marks = FIREBASE.push_day_changes(day, changes)
            CACHE.replace_days({day: marks})
            return marks
        return CACHE.update_day(day, changes)


def editable_date(value) -> str:
    if canonical_date(value) > today_local():
        raise ValueError("Future days cannot be edited")
    return value


def login_required(view):
    @wraps(view)
    def wrapped(*args, **kwargs):
        password = SETTINGS.get("dashboard_password") or ""
        if not password:
            return view(*args, **kwargs)
        if session.get("ok"):
            return view(*args, **kwargs)
        if request.path.startswith("/api/"):
            return jsonify({"error": "sign in required"}), 401
        return redirect(url_for("login"))

    return wrapped


def month_cells(today: date, days: dict) -> list[dict]:
    weeks = calmod.Calendar(firstweekday=6).monthdatescalendar(today.year, today.month)
    grouped = events_by_date(calendar_snapshot().get("events") or [])
    cells = []
    for week in weeks:
        row = []
        for day in week:
            key = day.isoformat()
            marks = days.get(key) or {habit: False for habit in HABITS}
            row.append(
                {
                    "date": key,
                    "day": day.day,
                    "in_month": day.month == today.month,
                    "is_today": day == today,
                    "marks": marks,
                    "events": grouped.get(key) or [],
                }
            )
        cells.append(row)
    return cells


def glance_payload() -> dict:
    today = today_local()
    days = {day: {habit: marks[habit] for habit in HABITS} for day, marks in CACHE.all_days().items()}
    settings = display_settings()
    snap = calendar_snapshot()
    now = now_local()
    subway = FEEDS["subway"]
    if subway and abs(int(now.timestamp()) - subway["asOf"]) > 120:
        subway = None
    precipitation = FEEDS["precipitation"]
    if precipitation and precipitation["date"] != now.astimezone(ZoneInfo("America/New_York")).date().isoformat():
        precipitation = None
    password = SETTINGS.get("dashboard_password")
    address = ipaddress.ip_address(request.remote_addr or "0.0.0.0")
    kiosk = (getattr(address, "ipv4_mapped", None) or address).is_loopback
    private_wall = kiosk or session.get("ok") or not password
    return {
        "subway": subway,
        "precipitation": precipitation,
        "wallTasks": wall_tasks() if settings["showWallTasks"] and private_wall else [],
        "wallTasksLocked": settings["showWallTasks"] and not private_wall,
        "awayDays": CACHE.get_json("away_days", {}) if private_wall else {},
        "starredDays": CACHE.get_json("starred_days", {}) if private_wall else {},
        "yearEventDates": snap.get("yearEventDates") or [],
        "today": today.isoformat(),
        "now": now.isoformat(timespec="seconds"),
        "timezone": SETTINGS["timezone"],
        "month_label": today.strftime("%B %Y"),
        "look": settings["look"],
        "darkMode": settings.get("phoneDarkMode", settings["darkMode"])
        if settings["followPhoneTheme"] else settings["darkMode"],
        "hideSmoke": settings["hideSmoke"],
        "showWallTasks": settings["showWallTasks"],
        "displayOn": settings["displayOn"],
        "screen": screen_state(now, settings),
        "habits": list(HABITS),
        "habit_labels": HABIT_LABELS,
        "habitAppearance": settings.get("habitAppearance"),
        "summary": summarize(days, today),
        "weeklyWorkoutGoal": WEEKLY_WORKOUT_GOAL,
        "days": days,
        "weeks": month_cells(today, days),
        "events": snap.get("events") or [],
        "calendar_stale": bool(snap.get("stale")),
        "calendar_fetched_at": snap.get("fetchedAt") or "",
        "calendar_configured": bool(SETTINGS.get("ics_url")),
        "firebase_enabled": FIREBASE.enabled,
        "firebase_error": CACHE.get_json("firebase_error", ""),
    }


@app.route("/")
def glance():
    return render_template("glance.html")


@app.route("/login", methods=["GET", "POST"])
def login():
    error = ""
    if request.method == "POST":
        password = SETTINGS.get("dashboard_password") or ""
        if not password or request.form.get("password") == password:
            session["ok"] = True
            return redirect(url_for("dashboard"))
        error = "Wrong password"
    return render_template("login.html", error=error)


@app.route("/dashboard")
@login_required
def dashboard():
    return render_template("dashboard.html")


@app.route("/api/glance")
def api_glance():
    response = jsonify(glance_payload())
    response.cache_control.no_store = True
    return response


@app.route("/api/wall-finance")
def api_wall_finance():
    # Check the peer and host to keep finance off LAN routes, including DNS rebinding.
    try:
        address = ipaddress.ip_address(request.remote_addr or "")
    except ValueError:
        return "", 404
    if not (getattr(address, "ipv4_mapped", None) or address).is_loopback:
        return "", 404
    if request.host.split(":")[0] not in {"127.0.0.1", "localhost"}:
        return "", 404
    response = jsonify(FINANCE_WALL.payload())
    response.cache_control.no_store = True
    return response


@app.route("/api/dashboard")
@login_required
def api_dashboard():
    payload = glance_payload()
    payload["settings"] = display_settings()
    payload["days"] = CACHE.all_days()
    payload["displayPower"] = dict(POWER)
    payload["today_marks"] = CACHE.get_day(today_local().isoformat())
    return jsonify(payload)


@app.route("/api/habits", methods=["POST"])
@login_required
def api_habits():
    body = request.get_json(silent=True)
    if not isinstance(body, dict):
        return jsonify(error="Expected a habit update"), 400
    habit = body.get("habit")
    done = body.get("done")
    if habit not in HABITS or type(done) is not bool:
        return jsonify(error="Expected a habit and a check mark"), 400
    try:
        day = editable_date(body.get("date", today_local().isoformat()))
        changes = {habit: done}
        if habit == "workout":
            kind = body.get("workoutType")
            other = body.get("workoutOther") or ""
            if kind is not None and kind not in WORKOUT_TYPES:
                raise ValueError("Unknown workout type")
            if not isinstance(other, str) or len(other) > 120:
                raise ValueError("Workout details must be at most 120 characters")
            if not done or "workoutType" in body:
                changes.update(workoutType=kind if done else None,
                               workoutOther=other.strip() if done and kind == "other" else None)
        marks = save_day_changes(day, changes)
    except ValueError as exc:
        return jsonify(error=str(exc)), 400
    except Exception:
        app.logger.exception("Habit update failed")
        return jsonify(error="Could not save the habit"), 503
    return jsonify(date=day, marks=marks, summary=summarize(CACHE.all_days(), today_local()))


@app.route("/api/sleep/<day>", methods=["PUT"])
@login_required
def api_sleep(day):
    body = request.get_json(silent=True)
    if not isinstance(body, dict) or "sleepMinutes" not in body:
        return jsonify(error="Expected sleep minutes"), 400
    minutes = body["sleepMinutes"]
    if minutes is not None and (type(minutes) is not int or not 1 <= minutes <= 1440):
        return jsonify(error="Enter a duration from 1 minute to 24 hours"), 400
    try:
        day = editable_date(day)
        marks = save_day_changes(day, {"sleepMinutes": minutes})
    except ValueError as exc:
        return jsonify(error=str(exc)), 400
    except Exception:
        app.logger.exception("Sleep update failed")
        return jsonify(error="Could not save the sleep entry"), 503
    return jsonify(marks=marks)


@app.route("/api/away/<day>", methods=["PUT"])
@login_required
def api_away_day(day):
    body = request.get_json(silent=True)
    try:
        canonical_date(day)
        if not isinstance(body, dict) or body.keys() - {"away", "city"} or type(body.get("away")) is not bool:
            raise ValueError("Choose whether the day is out of town")
        city = body.get("city", "")
        if not isinstance(city, str) or len(city.strip()) > 80:
            raise ValueError("Enter a city of up to 80 characters")
        city = city.strip()
        entry = {"city": city} if body["away"] else None
        save_calendar_marker("away_days", FIREBASE.save_away_day, day, entry)
    except ValueError as exc:
        return jsonify(error=str(exc)), 400
    except Exception:
        app.logger.exception("Out-of-town update failed")
        return jsonify(error="Could not save the out-of-town day"), 503
    return jsonify(awayDay=entry)


@app.route("/api/starred/<day>", methods=["PUT"])
@login_required
def api_starred_day(day):
    body = request.get_json(silent=True)
    try:
        canonical_date(day)
        if not isinstance(body, dict) or body.keys() - {"starred", "reason"} or type(body.get("starred")) is not bool:
            raise ValueError("Choose whether to star the day")
        reason = body.get("reason", "")
        if not isinstance(reason, str) or len(reason.strip()) > 120:
            raise ValueError("Enter a reason of up to 120 characters")
        entry = {"reason": reason.strip()} if body["starred"] else None
        save_calendar_marker("starred_days", FIREBASE.save_starred_day, day, entry)
    except ValueError as exc:
        return jsonify(error=str(exc)), 400
    except Exception:
        app.logger.exception("Starred day update failed")
        return jsonify(error="Could not save the starred day"), 503
    return jsonify(starredDay=entry)


def save_calendar_marker(cache_key, save_remote, day, entry):
    with STATE_LOCK:
        days = CACHE.get_json(cache_key, {})
        if FIREBASE.enabled:
            save_remote(day, entry)
        if entry is None:
            days.pop(day, None)
        else:
            days[day] = entry
        CACHE.set_json(cache_key, days)


@app.route("/api/tasks", methods=["GET"])
@login_required
def api_tasks():
    try:
        tasks = FIREBASE.pull_tasks() if FIREBASE.enabled else CACHE.get_json("tasks", {})
        return jsonify(tasks=listed_tasks(tasks))
    except Exception:
        app.logger.exception("Task list failed")
        return jsonify(error="Could not load tasks"), 503


@app.route("/api/tasks/<uuid:task_id>", methods=["PATCH", "DELETE"])
@login_required
def api_task(task_id: UUID):
    task_id = str(task_id)
    try:
        with STATE_LOCK:
            tasks = CACHE.get_json("open_tasks" if FIREBASE.enabled else "tasks", {})
            if request.method == "DELETE":
                if FIREBASE.enabled:
                    FIREBASE.delete_task(task_id)
                tasks.pop(task_id, None)
                result = {}
            else:
                body = request.get_json(silent=True)
                if not isinstance(body, dict) or not body or body.keys() - {"title", "completed", "dueDate"}:
                    raise ValueError("Expected a task update")
                if "title" in body:
                    title = body["title"]
                    if not isinstance(title, str) or not 1 <= len(title.strip()) <= 160:
                        raise ValueError("Enter a task title of up to 160 characters")
                    body["title"] = title.strip()
                if "completed" in body and type(body["completed"]) is not bool:
                    raise ValueError("Expected a completion mark")
                if body.get("dueDate") is not None:
                    canonical_date(body["dueDate"])
                if FIREBASE.enabled:
                    item = FIREBASE.save_task(task_id, body)
                else:
                    item = {**tasks.get(task_id, {}), **body}
                    if not {"title", "completed"} <= item.keys():
                        return jsonify(error="Task was deleted"), 404
                if FIREBASE.enabled and item["completed"]:
                    tasks.pop(task_id, None)
                else:
                    tasks[task_id] = item
                result = {"task": {**item, "id": task_id}}
            CACHE.set_json("open_tasks" if FIREBASE.enabled else "tasks", tasks)
        return jsonify(result)
    except ValueError as exc:
        return jsonify(error=str(exc)), 400
    except Exception:
        app.logger.exception("Task update failed")
        return jsonify(error="Could not save the task change"), 503


@app.route("/api/settings", methods=["POST"])
@login_required
def api_settings():
    body = request.get_json(silent=True)
    if not isinstance(body, dict):
        return jsonify(error="Expected display settings"), 400
    if "look" in body and body["look"] not in WALL_LOOKS:
        return jsonify(error="Choose Month calendar, Year calendar, Habit board, or Clock, weather, and transit"), 400
    try:
        with STATE_LOCK:
            current = display_settings()
            fields = []
            weekday = None
            if "weeklyHours" in body:
                schedule = body["weeklyHours"]
                if not isinstance(schedule, dict) or set(schedule) != {"weekday", "windows"}:
                    raise ValueError("Expected a weekday and its windows")
                weekday = schedule["weekday"]
                if weekday not in WEEKDAYS:
                    raise ValueError("Unknown weekday")
                windows = schedule["windows"]
                if windows is None:
                    current["weeklyWindows"].pop(weekday, None)
                else:
                    current["weeklyWindows"][weekday] = validate_windows(windows)
            for key in ("look", "darkMode", "defaultWindows"):
                if key in body:
                    current[key] = body[key]
                    fields.append(key)
            for key in ("hideSmoke", "showWallTasks", "followPhoneTheme", "phoneDarkMode"):
                if key in body:
                    if type(body[key]) is not bool:
                        raise ValueError("Expected a visibility setting")
                    current[key] = body[key]
                    fields.append(key)
            if "habitAppearance" in body:
                current["habitAppearance"] = validate_habit_appearance(body["habitAppearance"])
                fields.append("habitAppearance")
            if "displayOn" in body:
                current["displayOn"] = bool(body["displayOn"])
                current["displayOnUntil"] = ""
                fields.extend(["displayOn", "displayOnUntil"])
            if body.get("power") in ("off", "on", "schedule"):
                power = body["power"]
                current["displayOn"] = power != "off"
                current["displayOnUntil"] = (
                    (datetime.now(timezone.utc) + timedelta(hours=1)).isoformat(timespec="seconds")
                    if power == "on" else ""
                )
                fields.extend(["displayOn", "displayOnUntil"])
            if isinstance(body.get("dayOverride"), dict):
                override = body["dayOverride"]
                day = override.get("date") or today_local().isoformat()
                mode = override.get("mode") or "default"
                if mode == "default":
                    current["dayOverrides"].pop(day, None)
                elif mode == "keep_on":
                    current["dayOverrides"][day] = {"mode": mode}
                elif mode == "custom":
                    windows = override.get("windows") or []
                    if not windows or any(
                        datetime.strptime(window[key], "%H:%M").strftime("%H:%M") != window[key]
                        for window in windows for key in ("start", "end")
                    ):
                        raise ValueError("Enter off hours in HH:MM format")
                    current["dayOverrides"][day] = {"mode": mode, "windows": windows}
                else:
                    raise ValueError("Unknown display schedule")
                fields.append("dayOverrides")
            saved = normalize_settings(current)
            if FIREBASE.enabled and fields:
                FIREBASE.push_settings(saved, list(dict.fromkeys(fields)))
            if FIREBASE.enabled and weekday:
                FIREBASE.push_weekday_hours(weekday, saved["weeklyWindows"].get(weekday))
            CACHE.set_json("display", saved)
    except (KeyError, TypeError, ValueError):
        return jsonify(error="Invalid display settings or hours"), 400
    except Exception:
        app.logger.exception("Display settings update failed")
        return jsonify(error="Could not save display settings"), 503
    if weekday or {"displayOn", "displayOnUntil", "defaultWindows", "dayOverrides"}.intersection(fields):
        apply_display()
    return jsonify(settings=saved, screen=screen_state(now_local(), saved), displayPower=dict(POWER))


@app.route("/api/settings", methods=["GET"])
@login_required
def api_read_settings():
    return jsonify(settings=display_settings())


@app.route("/api/calendar/refresh", methods=["POST"])
@login_required
def api_calendar_refresh():
    refresh_calendar()
    return jsonify(calendar_snapshot())


@app.route("/favicon.ico")
def favicon():
    return ("", 204)


@app.route("/health")
def health():
    return jsonify({"ok": True, "timezone": SETTINGS["timezone"]})


def seed_local_demo() -> None:
    if CACHE.all_days():
        return
    today = today_local()
    CACHE.set_habit(today.isoformat(), "workout", True)
    CACHE.set_habit(today.isoformat(), "read", True)
    yesterday = date.fromordinal(today.toordinal() - 1).isoformat()
    CACHE.set_habit(yesterday, "workout", True)
    CACHE.set_json("display", default_display_settings())


def main() -> None:
    import os

    CACHE.set_json("display", display_settings())
    if os.environ.get("UNPLANNED_LOCAL") == "1":
        seed_local_demo()
    jobs = [
        (20, apply_display),
        (30, refresh_subway),
        (120, refresh_precipitation),
        (10800, refresh_calendar),
    ]
    for seconds, action in jobs:
        threading.Thread(target=periodically, args=(seconds, action), daemon=True).start()
    if FINANCE_WALL.enabled:
        threading.Thread(target=periodically, args=(8, FINANCE_WALL.refresh), daemon=True).start()
    if FIREBASE.enabled:
        threading.Thread(target=firebase_loop, daemon=True).start()
    app.run(
        host=SETTINGS["listen_host"],
        port=SETTINGS["listen_port"],
        debug=False,
        use_reloader=False,
    )


if __name__ == "__main__":
    main()
