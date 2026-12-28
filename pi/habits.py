"""Habit marks, streaks, and month/year counts. Eastern calendar dates."""

from __future__ import annotations

from datetime import date, timedelta

from config import HABITS


def empty_day() -> dict:
    return {habit: False for habit in HABITS}


def normalize_day(raw: dict | None) -> dict:
    day = empty_day()
    if not raw:
        return day
    for habit in HABITS:
        day[habit] = bool(raw.get(habit))
    return day


def current_streak(done_dates: set[date], today: date) -> int:
    """Consecutive done days ending today, or yesterday if today is not done."""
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
    summary = {}
    for habit in HABITS:
        done = {
            date.fromisoformat(key)
            for key, marks in days.items()
            if marks.get(habit)
        }
        summary[habit] = {
            "streak": current_streak(done, today),
            "month": month_count(done, today),
            "year": year_count(done, today),
        }
    return summary
