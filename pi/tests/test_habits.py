from datetime import date

from habits import current_streak, month_count, summarize, year_count


def test_streak_counts_back_from_today():
    today = date(2026, 12, 28)
    done = {date(2026, 12, 26), date(2026, 12, 27), date(2026, 12, 28)}
    assert current_streak(done, today) == 3


def test_streak_uses_yesterday_if_today_open():
    today = date(2026, 12, 28)
    done = {date(2026, 12, 26), date(2026, 12, 27)}
    assert current_streak(done, today) == 2


def test_streak_breaks_on_gap():
    today = date(2026, 12, 28)
    done = {date(2026, 12, 25), date(2026, 12, 28)}
    assert current_streak(done, today) == 1


def test_month_and_year_counts():
    today = date(2026, 12, 28)
    done = {date(2026, 11, 30), date(2026, 12, 1), date(2026, 12, 28), date(2025, 12, 28)}
    assert month_count(done, today) == 2
    assert year_count(done, today) == 3


def test_smoke_x_means_smoked_that_day():
    today = date(2026, 12, 28)
    days = {
        "2026-12-27": {"workout": False, "read": False, "drink": False, "smoke": True},
        "2026-12-28": {"workout": True, "read": False, "drink": False, "smoke": True},
    }
    summary = summarize(days, today)
    assert summary["smoke"]["streak"] == 2
    assert summary["smoke"]["month"] == 2
    assert summary["workout"]["month"] == 1
