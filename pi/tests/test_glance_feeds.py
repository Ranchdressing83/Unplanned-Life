import pytest
from google.transit import gtfs_realtime_pb2 as gtfs

from glance_feeds import (
    arrival_times,
    current_conditions,
    daily_precipitation,
    forecast_from_response,
    precipitation_types,
    weather_label,
    wind_compass,
)


def test_arrivals_filter_track_route_trip_status_and_age():
    now = 1798520000
    feed = gtfs.FeedMessage()
    feed.header.gtfs_realtime_version = "2.0"
    feed.header.timestamp = now
    for index, (route, stop, offset, canceled, skipped) in enumerate([
        ("F", "F16N", 670, False, False),
        ("F", "F16N", 120, False, False),
        ("FX", "F16N", 415, False, False),
        ("F", "F16S", 30, False, False),
        ("M", "F16N", 30, False, False),
        ("F", "F16N", -30, False, False),
        ("F", "F16N", 30, True, False),
        ("F", "F16N", 30, False, True),
    ]):
        entity = feed.entity.add(id=str(index))
        trip = entity.trip_update.trip
        trip.trip_id = str(index)
        trip.route_id = route
        if canceled:
            trip.schedule_relationship = trip.CANCELED
        update = entity.trip_update.stop_time_update.add(stop_id=stop)
        update.arrival.time = now + offset
        if skipped:
            update.schedule_relationship = update.SKIPPED

    parsed = gtfs.FeedMessage.FromString(feed.SerializeToString())
    assert arrival_times(parsed, now) == [now + 120, now + 415]
    with pytest.raises(ValueError, match="stale"):
        arrival_times(parsed, now + 121)


def test_daily_forecast_distinguishes_dry_rain_snow_and_other():
    daily = {
        "time": ["2026-12-29", "2026-12-30", "2026-12-31", "2027-01-01"],
        "precipitation_sum": [0, 7, 2, None],
        "rain_sum": [0, 3, 0, None],
        "showers_sum": [0, 0, 0, None],
        "snowfall_sum": [0, 2, 0, None],
        "weather_code": [45, 71, 66, None],
    }
    assert precipitation_types(daily, "2026-12-29") == []
    assert precipitation_types(daily, "2026-12-30") == ["Rain", "Snow"]
    assert precipitation_types(daily, "2026-12-31") == ["Freezing precipitation"]
    with pytest.raises(ValueError, match="incomplete"):
        precipitation_types(daily, "2027-01-01")


def test_current_weather_maps_label_compass_and_chance():
    payload = {
        "current": {
            "temperature_2m": 38.6,
            "weather_code": 0,
            "wind_speed_10m": 11.4,
            "wind_direction_10m": 315,
        },
        "daily": {
            "time": ["2026-12-29"],
            "precipitation_probability_max": [15],
        },
    }
    assert weather_label(0) == "CLEAR SKY"
    assert weather_label(61) == "RAIN"
    assert wind_compass(0) == "N"
    assert wind_compass(315) == "NW"
    assert current_conditions(payload, "2026-12-29") == {
        "temperature": 39,
        "weatherCode": 0,
        "condition": "CLEAR SKY",
        "windMph": 11,
        "windDirection": "NW",
        "precipChance": 15,
    }
    payload["current"]["temperature_2m"] = None
    assert current_conditions(payload, "2026-12-29") == {}


def test_forecast_includes_rounded_fahrenheit_temperature():
    payload = {
        "current": {
            "temperature_2m": 39.3,
            "weather_code": 51,
            "wind_speed_10m": 8.2,
            "wind_direction_10m": 90,
        },
        "daily": {
            "time": ["2026-12-29"],
            "precipitation_sum": [0.4],
            "rain_sum": [0.4],
            "showers_sum": [0],
            "snowfall_sum": [0],
            "weather_code": [51],
            "precipitation_probability_max": [60],
            "temperature_2m_max": [42.5],
            "temperature_2m_min": [37.4],
        },
    }
    forecast = forecast_from_response(payload, "2026-12-29")
    assert forecast["types"] == ["Rain"]
    assert forecast["temperature"] == 39
    assert forecast["high"] == 43
    assert forecast["low"] == 37
    assert forecast["condition"] == "DRIZZLE"
    assert forecast["precipChance"] == 60
    assert forecast["precipAmount"] == 0.4
    payload["current"]["temperature_2m"] = None
    incomplete = forecast_from_response(payload, "2026-12-29")
    assert incomplete["types"] == ["Rain"]
    assert incomplete["high"] == 43
    assert incomplete["precipChance"] == 60
    assert incomplete["precipAmount"] == 0.4
    assert "temperature" not in incomplete


def test_daily_precipitation_keeps_zero_amount_and_chance():
    payload = {
        "daily": {
            "time": ["2026-12-29"],
            "precipitation_probability_max": [0],
            "precipitation_sum": [0],
        },
    }
    assert daily_precipitation(payload, "2026-12-29") == {
        "precipChance": 0,
        "precipAmount": 0.0,
    }
