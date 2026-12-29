"""Fetch the daily Manhattan forecast and current northbound F arrivals."""

import requests

MTA_FEED = "https://api-endpoint.mta.info/Dataservice/mtagtfsfeeds/nyct%2Fgtfs-bdfm"
FORECAST_API = "https://api.open-meteo.com/v1/forecast"

RAIN_CODES = {51, 53, 55, 61, 63, 65, 80, 81, 82}
SNOW_CODES = {71, 73, 75, 77, 85, 86}
WINTRY_CODES = {56, 57, 66, 67}
STORM_CODES = {95, 96, 99}


def arrival_times(feed, now: int) -> list[int]:
    if not feed.IsInitialized() or not feed.header.timestamp or abs(feed.header.timestamp - now) > 120:
        raise ValueError("MTA feed is stale or incomplete")
    trips = {}
    for entity in feed.entity:
        if entity.is_deleted or not entity.HasField("trip_update"):
            continue
        update = entity.trip_update
        trip = update.trip
        if trip.route_id not in {"F", "FX"} or trip.schedule_relationship in {trip.CANCELED, trip.DELETED}:
            continue
        for stop in update.stop_time_update:
            if stop.stop_id != "F16N" or stop.schedule_relationship in {stop.SKIPPED, stop.NO_DATA}:
                continue
            arrival = stop.arrival.time or stop.departure.time
            if arrival >= now:
                trips[trip.trip_id or entity.id] = arrival
    return sorted(trips.values())[:2]


def fetch_arrivals(now: int) -> dict:
    from google.transit import gtfs_realtime_pb2

    response = requests.get(MTA_FEED, timeout=8)
    response.raise_for_status()
    feed = gtfs_realtime_pb2.FeedMessage.FromString(response.content)
    return {"asOf": feed.header.timestamp, "times": arrival_times(feed, now)}


def rounded_fahrenheit(value) -> int | None:
    if value is None:
        return None
    number = float(value)
    return int(number + 0.5) if number >= 0 else int(number - 0.5)


def precipitation_types(daily: dict, day: str) -> list[str]:
    index = daily["time"].index(day)
    total, rain, showers, snow, code = (
        daily[key][index] for key in ("precipitation_sum", "rain_sum", "showers_sum", "snowfall_sum", "weather_code")
    )
    if any(value is None for value in (total, rain, showers, snow, code)):
        raise ValueError("Forecast is incomplete")
    kinds = []
    if rain > 0 or showers > 0 or code in RAIN_CODES:
        kinds.append("Rain")
    if snow > 0 or code in SNOW_CODES:
        kinds.append("Snow")
    if code in WINTRY_CODES:
        kinds.append("Freezing precipitation")
    if code in STORM_CODES:
        kinds.append("Thunderstorms")
    if total > 0 and not kinds:
        kinds.append("Other precipitation")
    return kinds


def forecast_from_payload(payload: dict, day: str) -> dict:
    daily = payload["daily"]
    index = daily["time"].index(day)
    current = payload.get("current") or {}
    temperature = rounded_fahrenheit(current.get("temperature_2m"))
    high = rounded_fahrenheit((daily.get("temperature_2m_max") or [None])[index])
    low = rounded_fahrenheit((daily.get("temperature_2m_min") or [None])[index])
    if temperature is None or high is None or low is None:
        raise ValueError("Forecast is incomplete")
    return {
        "date": day,
        "types": precipitation_types(daily, day),
        "temperature": temperature,
        "high": high,
        "low": low,
    }


def fetch_precipitation(day: str) -> dict:
    response = requests.get(
        FORECAST_API,
        params={
            "latitude": 40.7831,
            "longitude": -73.9712,
            "timezone": "America/New_York",
            "forecast_days": 1,
            "temperature_unit": "fahrenheit",
            "current": "temperature_2m",
            "daily": "precipitation_sum,rain_sum,showers_sum,snowfall_sum,weather_code,temperature_2m_max,temperature_2m_min",
        },
        timeout=8,
    )
    response.raise_for_status()
    return forecast_from_payload(response.json(), day)
