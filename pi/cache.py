"""SQLite cache for habits, settings, and the last good calendar."""

from __future__ import annotations

import json
import sqlite3
from pathlib import Path

from config import HABITS
from habits import empty_day, normalize_day


class Cache:
    def __init__(self, path: Path):
        self.path = Path(path)
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self._init()

    def _connect(self) -> sqlite3.Connection:
        conn = sqlite3.connect(self.path)
        conn.row_factory = sqlite3.Row
        return conn

    def _init(self) -> None:
        with self._connect() as conn:
            conn.executescript(
                """
                CREATE TABLE IF NOT EXISTS habit_days (
                    date TEXT PRIMARY KEY,
                    workout INTEGER NOT NULL DEFAULT 0,
                    read INTEGER NOT NULL DEFAULT 0,
                    drink INTEGER NOT NULL DEFAULT 0,
                    smoke INTEGER NOT NULL DEFAULT 0
                );
                CREATE TABLE IF NOT EXISTS kv (
                    key TEXT PRIMARY KEY,
                    value TEXT NOT NULL
                );
                """
            )

    def get_day(self, day: str) -> dict:
        with self._connect() as conn:
            row = conn.execute(
                "SELECT * FROM habit_days WHERE date = ?", (day,)
            ).fetchone()
        if not row:
            return empty_day()
        return {habit: bool(row[habit]) for habit in HABITS}

    def set_habit(self, day: str, habit: str, done: bool) -> dict:
        if habit not in HABITS:
            raise ValueError(f"unknown habit: {habit}")
        current = self.get_day(day)
        current[habit] = bool(done)
        with self._connect() as conn:
            conn.execute(
                """
                INSERT INTO habit_days (date, workout, read, drink, smoke)
                VALUES (?, ?, ?, ?, ?)
                ON CONFLICT(date) DO UPDATE SET
                    workout = excluded.workout,
                    read = excluded.read,
                    drink = excluded.drink,
                    smoke = excluded.smoke
                """,
                (
                    day,
                    int(current["workout"]),
                    int(current["read"]),
                    int(current["drink"]),
                    int(current["smoke"]),
                ),
            )
        return current

    def replace_day(self, day: str, marks: dict) -> None:
        marks = normalize_day(marks)
        with self._connect() as conn:
            conn.execute(
                """
                INSERT INTO habit_days (date, workout, read, drink, smoke)
                VALUES (?, ?, ?, ?, ?)
                ON CONFLICT(date) DO UPDATE SET
                    workout = excluded.workout,
                    read = excluded.read,
                    drink = excluded.drink,
                    smoke = excluded.smoke
                """,
                (
                    day,
                    int(marks["workout"]),
                    int(marks["read"]),
                    int(marks["drink"]),
                    int(marks["smoke"]),
                ),
            )

    def all_days(self) -> dict[str, dict]:
        with self._connect() as conn:
            rows = conn.execute("SELECT * FROM habit_days").fetchall()
        return {
            row["date"]: {habit: bool(row[habit]) for habit in HABITS} for row in rows
        }

    def get_json(self, key: str, default=None):
        with self._connect() as conn:
            row = conn.execute("SELECT value FROM kv WHERE key = ?", (key,)).fetchone()
        if not row:
            return default
        return json.loads(row["value"])

    def set_json(self, key: str, value) -> None:
        payload = json.dumps(value)
        with self._connect() as conn:
            conn.execute(
                """
                INSERT INTO kv (key, value) VALUES (?, ?)
                ON CONFLICT(key) DO UPDATE SET value = excluded.value
                """,
                (key, payload),
            )
