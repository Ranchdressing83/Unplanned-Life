"""Habit marks, streaks, and month/year counts on Eastern calendar dates."""

from datetime import date, timedelta

from config import HABITS

WORKOUT_TYPES = ("upper_pull", "upper_push", "lower", "run", "other")
WEEKLY_WORKOUT_GOAL = 4


def empty_day() -> dict:
    return dict.fromkeys(HABITS, False)


def normalize_day(raw: dict | None) -> dict:
    raw = raw or {}
    day = {habit: bool(raw.get(habit)) for habit in HABITS}
    if day["workout"] and raw.get("workoutType") in WORKOUT_TYPES:
        day["workoutType"] = raw["workoutType"]
        if day["workoutType"] == "other" and raw.get("workoutOther"):
            day["workoutOther"] = raw["workoutOther"]
    if isinstance(raw.get("sleepMinutes"), int) and 0 < raw["sleepMinutes"] <= 1440:
        day["sleepMinutes"] = raw["sleepMinutes"]
    return day


def canonical_date(value) -> date:
    if not isinstance(value, str):
        raise ValueError("Use a date in YYYY-MM-DD format")
    day = date.fromisoformat(value)
    if day.isoformat() != value:
        raise ValueError("Use a date in YYYY-MM-DD format")
    return day


def current_streak(done_dates: set[date], today: date) -> int:
    """Consecutive done days ending today, or yesterday if today is still open."""
    cursor = today if today in done_dates else today - timedelta(days=1)
    streak = 0
    while cursor in done_dates:
        streak += 1
        cursor -= timedelta(days=1)
    return streak


def month_count(done_dates: set[date], today: date) -> int:
    return sum(1 for day in done_dates if day.year == today.year and day.month == today.month)


def year_count(done_dates: set[date], today: date) -> int:
    return sum(1 for day in done_dates if day.year == today.year)


def summarize(days: dict[str, dict], today: date) -> dict:
    week_start = today - timedelta(days=today.weekday())
    dated = {}
    for key, marks in days.items():
        try:
            day = canonical_date(key)
        except ValueError:
            continue
        if day <= today:
            dated[day] = marks
    summary = {}
    for habit in HABITS:
        done = {day for day, marks in dated.items() if marks.get(habit)}
        summary[habit] = {
            "streak": current_streak(done, today),
            "week": sum(day >= week_start for day in done),
            "month": month_count(done, today),
            "year": year_count(done, today),
        }
    return summary
