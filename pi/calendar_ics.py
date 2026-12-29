"""Fetch and parse an Outlook ICS feed. The URL stays in private settings."""

from __future__ import annotations

from datetime import date, datetime, timedelta
from pathlib import Path
from urllib.parse import urlparse
from zoneinfo import ZoneInfo

import requests
from icalendar import Calendar
import recurring_ical_events


def _read_ics(source: str) -> bytes:
    parsed = urlparse(source)
    if parsed.scheme in ("", "file") or source.startswith("/"):
        path = Path(parsed.path if parsed.scheme == "file" else source)
        return path.read_bytes()
    response = requests.get(source, timeout=30)
    response.raise_for_status()
    return response.content


def _as_eastern(value, tz: ZoneInfo):
    if isinstance(value, datetime):
        if value.tzinfo is None:
            return value.replace(tzinfo=tz)
        return value.astimezone(tz)
    if isinstance(value, date):
        return value
    return value


def _event_payload(component, tz: ZoneInfo) -> dict | None:
    start = component.get("dtstart")
    if start is None:
        return None
    start_val = _as_eastern(start.dt, tz)
    end_comp = component.get("dtend")
    end_val = _as_eastern(end_comp.dt, tz) if end_comp is not None else None

    all_day = not isinstance(start_val, datetime)
    if all_day:
        start_date = start_val
        end_date = end_val if isinstance(end_val, date) and not isinstance(end_val, datetime) else start_date + timedelta(days=1)
        dates = []
        cursor = start_date
        while cursor < end_date:
            dates.append(cursor)
            cursor += timedelta(days=1)
        start_text = ""
        end_text = ""
    else:
        start_date = start_val.date()
        if isinstance(end_val, datetime):
            end_date = end_val.date()
        else:
            end_date = start_date
        dates = [start_date]
        start_text = start_val.strftime("%-I:%M %p")
        end_text = end_val.strftime("%-I:%M %p") if isinstance(end_val, datetime) else ""

    def _text(name: str) -> str:
        value = component.get(name)
        if value is None:
            return ""
        return str(value).strip()

    return {
        "uid": _text("uid"),
        "title": _text("summary") or "(No title)",
        "location": _text("location"),
        "description": _text("description"),
        "all_day": all_day,
        "start": start_text,
        "end": end_text,
        "dates": [item.isoformat() for item in dates],
        "start_date": start_date.isoformat(),
    }


def parse_ics(raw: bytes, tz_name: str, range_start: date, range_end: date) -> list[dict]:
    tz = ZoneInfo(tz_name)
    calendar = Calendar.from_ical(raw)
    window_start = datetime.combine(range_start, datetime.min.time(), tzinfo=tz)
    window_end = datetime.combine(range_end + timedelta(days=1), datetime.min.time(), tzinfo=tz)
    found = recurring_ical_events.of(calendar).between(window_start, window_end)
    events = []
    seen = set()
    for component in found:
        payload = _event_payload(component, tz)
        if not payload:
            continue
        key = (payload["uid"], payload["start_date"], payload["start"], payload["title"])
        if key in seen:
            continue
        seen.add(key)
        events.append(payload)
    events.sort(key=lambda item: (item["start_date"], item["all_day"] is False, item["start"], item["title"]))
    return events


def calendar_window(today: date) -> tuple[date, date]:
    range_start = today.replace(day=1) - timedelta(days=7)
    if today.month == 12:
        next_month = date(today.year + 1, 1, 1)
    else:
        next_month = date(today.year, today.month + 1, 1)
    return range_start, next_month + timedelta(days=7)


def fetch_events(source: str, tz_name: str, today: date) -> list[dict]:
    range_start, range_end = calendar_window(today)
    raw = _read_ics(source)
    return parse_ics(raw, tz_name, min(range_start, date(today.year, 1, 1)),
                     max(range_end, date(today.year, 12, 31)))


def events_by_date(events: list[dict]) -> dict[str, list[dict]]:
    grouped: dict[str, list[dict]] = {}
    for event in events:
        for day in event.get("dates") or [event.get("start_date")]:
            if not day:
                continue
            grouped.setdefault(day, []).append(
                {
                    "title": event["title"],
                    "location": event["location"],
                    "description": event["description"],
                    "all_day": event["all_day"],
                    "start": event["start"],
                    "end": event["end"],
                }
            )
    return grouped
