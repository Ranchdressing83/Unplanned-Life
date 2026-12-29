"""SQLite cache for habits, settings, and the last good calendar."""

from __future__ import annotations

import json
import sqlite3
from pathlib import Path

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

            columns = {column["name"] for column in conn.execute("PRAGMA table_info(habit_days)")}
            for name, definition in (
                ("noSpend", "INTEGER NOT NULL DEFAULT 0"),
                ("workoutType", "TEXT"),
                ("workoutOther", "TEXT"),
                ("sleepMinutes", "INTEGER"),
            ):
                if name not in columns:
                    conn.execute(f"ALTER TABLE habit_days ADD COLUMN {name} {definition}")

    def get_day(self, day: str) -> dict:
        with self._connect() as conn:
            row = conn.execute("SELECT * FROM habit_days WHERE date = ?", (day,)).fetchone()
        return normalize_day(dict(row)) if row else empty_day()

    def update_day(self, day: str, changes: dict) -> dict:
        with self._connect() as conn:
            conn.execute("BEGIN IMMEDIATE")
            row = conn.execute("SELECT * FROM habit_days WHERE date = ?", (day,)).fetchone()
            marks = normalize_day({**(dict(row) if row else {}), **changes})
            self._write_day(conn, day, marks)
        return marks

    def set_habit(self, day: str, habit: str, done: bool) -> dict:
        if habit not in empty_day():
            raise ValueError(f"unknown habit: {habit}")
        return self.update_day(day, {habit: done})

    def replace_days(self, days: dict[str, dict]) -> None:
        with self._connect() as conn:
            for day, marks in days.items():
                self._write_day(conn, day, normalize_day(marks))

    def _write_day(self, conn: sqlite3.Connection, day: str, marks: dict) -> None:
        conn.execute(
            """
            INSERT INTO habit_days
                (date, workout, read, drink, smoke, noSpend, workoutType, workoutOther, sleepMinutes)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(date) DO UPDATE SET
                workout = excluded.workout, read = excluded.read, drink = excluded.drink,
                smoke = excluded.smoke, noSpend = excluded.noSpend, workoutType = excluded.workoutType,
                workoutOther = excluded.workoutOther, sleepMinutes = excluded.sleepMinutes
            """,
            (day, marks["workout"], marks["read"], marks["drink"], marks["smoke"],
             marks["noSpend"], marks.get("workoutType"), marks.get("workoutOther"), marks.get("sleepMinutes")),
        )

    def all_days(self) -> dict[str, dict]:
        with self._connect() as conn:
            rows = conn.execute("SELECT * FROM habit_days").fetchall()
        return {row["date"]: normalize_day(dict(row)) for row in rows}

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
