"""Local glance server and home Wi-Fi dashboard for the habit calendar."""

from __future__ import annotations

import calendar as calmod
import json
import threading
import time
from datetime import date, datetime
from functools import wraps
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
from calendar_ics import events_by_date, fetch_events
from config import HABIT_LABELS, HABITS, cache_path, load_settings
from display_power import (
    apply_screen_state,
    default_display_settings,
    normalize_settings,
    screen_state,
)
from firebase_sync import FirebaseSync
from habits import summarize

SETTINGS = load_settings()
TZ = ZoneInfo(SETTINGS["timezone"])
CACHE = Cache(cache_path())
FIREBASE = FirebaseSync(SETTINGS)
STATE_LOCK = threading.Lock()

app = Flask(__name__)
app.secret_key = SETTINGS.get("dashboard_password") or "local-dev-only"


def now_local() -> datetime:
    return datetime.now(TZ)


def today_local() -> date:
    return now_local().date()


def display_settings() -> dict:
    return normalize_settings(CACHE.get_json("display", default_display_settings()))


def save_display_settings(settings: dict) -> dict:
    settings = normalize_settings(settings)
    CACHE.set_json("display", settings)
    if FIREBASE.enabled:
        try:
            FIREBASE.push_settings(settings)
        except Exception as exc:  # noqa: BLE001
            CACHE.set_json("firebase_error", str(exc))
    return settings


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
        events = fetch_events(source, SETTINGS["timezone"], today_local())
        snapshot = {
            "events": events,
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


def pull_firebase() -> None:
    if not FIREBASE.enabled:
        return
    try:
        days = FIREBASE.pull_habits()
        for day, marks in days.items():
            CACHE.replace_day(day, marks)
        remote = FIREBASE.pull_settings()
        CACHE.set_json("display", remote)
        CACHE.set_json("firebase_error", "")
    except Exception as exc:  # noqa: BLE001
        CACHE.set_json("firebase_error", str(exc))


def apply_display() -> None:
    if not SETTINGS.get("apply_display_power"):
        return
    state = screen_state(now_local(), display_settings())
    apply_screen_state(state)


def background_loop() -> None:
    last_calendar = 0.0
    last_firebase = 0.0
    last_display = 0.0
    while True:
        now = time.time()
        if now - last_calendar > 3 * 60 * 60 or last_calendar == 0:
            refresh_calendar()
            last_calendar = now
        if now - last_firebase > 8:
            pull_firebase()
            last_firebase = now
        if now - last_display > 20:
            apply_display()
            last_display = now
        time.sleep(2)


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


def month_cells(today: date) -> list[dict]:
    weeks = calmod.Calendar(firstweekday=6).monthdatescalendar(today.year, today.month)
    days = CACHE.all_days()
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
    days = CACHE.all_days()
    settings = display_settings()
    snap = calendar_snapshot()
    now = now_local()
    return {
        "today": today.isoformat(),
        "now": now.isoformat(timespec="seconds"),
        "timezone": SETTINGS["timezone"],
        "month_label": today.strftime("%B %Y"),
        "look": settings["look"],
        "darkMode": settings["darkMode"],
        "displayOn": settings["displayOn"],
        "screen": screen_state(now, settings),
        "habits": list(HABITS),
        "habit_labels": HABIT_LABELS,
        "summary": summarize(days, today),
        "days": days,
        "weeks": month_cells(today),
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
    return jsonify(glance_payload())


@app.route("/api/dashboard")
@login_required
def api_dashboard():
    payload = glance_payload()
    payload["settings"] = display_settings()
    payload["today_marks"] = CACHE.get_day(today_local().isoformat())
    return jsonify(payload)


@app.route("/api/habits", methods=["POST"])
@login_required
def api_habits():
    body = request.get_json(force=True, silent=True) or {}
    day = body.get("date") or today_local().isoformat()
    habit = body.get("habit")
    if habit not in HABITS:
        return jsonify({"error": "unknown habit"}), 400
    done = bool(body.get("done"))
    marks = CACHE.set_habit(day, habit, done)
    if FIREBASE.enabled:
        try:
            FIREBASE.push_habit_day(day, marks)
        except Exception as exc:  # noqa: BLE001
            CACHE.set_json("firebase_error", str(exc))
    return jsonify({"date": day, "marks": marks, "summary": summarize(CACHE.all_days(), today_local())})


@app.route("/api/settings", methods=["POST"])
@login_required
def api_settings():
    body = request.get_json(force=True, silent=True) or {}
    current = display_settings()
    if "look" in body:
        current["look"] = body["look"]
    if "darkMode" in body:
        current["darkMode"] = bool(body["darkMode"])
    if "displayOn" in body:
        current["displayOn"] = bool(body["displayOn"])
    if "defaultWindows" in body and isinstance(body["defaultWindows"], list):
        current["defaultWindows"] = body["defaultWindows"]
    if "dayOverride" in body and isinstance(body["dayOverride"], dict):
        override = body["dayOverride"]
        day = override.get("date") or today_local().isoformat()
        mode = override.get("mode") or "default"
        if mode == "default":
            current["dayOverrides"].pop(day, None)
        else:
            entry = {"mode": mode}
            if mode == "custom":
                entry["windows"] = override.get("windows") or []
            current["dayOverrides"][day] = entry
    saved = save_display_settings(current)
    apply_display()
    return jsonify({"settings": saved, "screen": screen_state(now_local(), saved)})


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
    pull_firebase()
    if SETTINGS.get("ics_url"):
        refresh_calendar()
    elif not calendar_snapshot().get("events"):
        CACHE.set_json(
            "calendar",
            {"events": [], "fetchedAt": "", "stale": False, "error": ""},
        )
    thread = threading.Thread(target=background_loop, daemon=True)
    thread.start()
    app.run(
        host=SETTINGS["listen_host"],
        port=SETTINGS["listen_port"],
        debug=False,
        use_reloader=False,
    )


if __name__ == "__main__":
    main()
