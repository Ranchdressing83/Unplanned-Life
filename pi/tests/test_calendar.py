from datetime import date
from pathlib import Path

from calendar_ics import events_by_date, fetch_events, parse_ics

DEMO = Path(__file__).resolve().parents[2] / "sample" / "demo.ics"


def test_year_calendar_fetch_includes_events_outside_the_current_month():
    events = fetch_events(str(DEMO), "America/New_York", date(2026, 6, 1))
    assert "2026-12-31" in events_by_date(events)


def test_demo_ics_includes_event_details():
    events = parse_ics(DEMO.read_bytes(), "America/New_York", date(2026, 12, 1), date(2026, 12, 31))
    titles = {event["title"] for event in events}
    assert "Morning standup" in titles
    standup = next(event for event in events if event["title"] == "Morning standup")
    assert standup["location"] == "Home office"
    assert "Demo event" in standup["description"]
    assert standup["start"]
    grouped = events_by_date(events)
    assert grouped["2026-12-28"][0]["title"] == "Morning standup"
    allday = next(event for event in events if event["title"] == "Year end")
    assert allday["all_day"] is True
    assert "2026-12-31" in allday["dates"]
