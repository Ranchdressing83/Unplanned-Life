"""Fetch the daily Manhattan forecast and current northbound F arrivals."""

import requests

MTA_FEED = "https://api-endpoint.mta.info/Dataservice/mtagtfsfeeds/nyct%2Fgtfs-bdfm"
FORECAST_API = "https://api.open-meteo.com/v1/forecast"

RAIN_CODES = {51, 53, 55, 61, 63, 65, 80, 81, 82}
SNOW_CODES = {71, 73, 75, 77, 85, 86}
WINTRY_CODES = {56, 57, 66, 67}
STORM_CODES = {95, 96, 99}
COMPASS = ("N", "NE", "E", "SE", "S", "SW", "W", "NW")
WEATHER_LABELS = {
    0: "CLEAR SKY",
    1: "MAINLY CLEAR",
    2: "PARTLY CLOUDY",
    3: "OVERCAST",
    45: "FOG",
    48: "FOG",
    51: "DRIZZLE",
    53: "DRIZZLE",
    55: "DRIZZLE",
    56: "FREEZING DRIZZLE",
    57: "FREEZING DRIZZLE",
    61: "RAIN",
    63: "RAIN",
    65: "HEAVY RAIN",
    66: "FREEZING RAIN",
    67: "FREEZING RAIN",
    71: "SNOW",
    73: "SNOW",
    75: "HEAVY SNOW",
    77: "SNOW GRAINS",
    80: "RAIN SHOWERS",
    81: "RAIN SHOWERS",
    82: "HEAVY SHOWERS",
    85: "SNOW SHOWERS",
    86: "SNOW SHOWERS",
    95: "THUNDERSTORM",
    96: "THUNDERSTORM",
    99: "THUNDERSTORM",
}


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


def wind_compass(degrees: float) -> str:
    return COMPASS[int((float(degrees) % 360) / 45 + 0.5) % 8]


def weather_label(code: int) -> str:
    return WEATHER_LABELS.get(int(code), "FORECAST")


def daily_temperatures(payload: dict, day: str) -> dict:
    daily = payload.get("daily") or {}
    try:
        index = daily["time"].index(day)
        high = rounded_fahrenheit((daily.get("temperature_2m_max") or [None])[index])
        low = rounded_fahrenheit((daily.get("temperature_2m_min") or [None])[index])
    except (KeyError, TypeError, ValueError, IndexError):
        return {}
    if high is None or low is None:
        return {}
    return {"high": high, "low": low}


def daily_precipitation(payload: dict, day: str) -> dict:
    daily = payload.get("daily") or {}
    try:
        index = daily["time"].index(day)
        chance = (daily.get("precipitation_probability_max") or [None])[index]
        amount = (daily.get("precipitation_sum") or [None])[index]
    except (KeyError, TypeError, ValueError, IndexError):
        return {}
    result = {}
    if chance is not None:
        result["precipChance"] = max(0, min(100, round(float(chance))))
    if amount is not None:
        result["precipAmount"] = round(float(amount), 1)
    return result


def current_conditions(payload: dict, day: str) -> dict:
    current = payload.get("current") or {}
    daily = payload.get("daily") or {}
    try:
        index = daily["time"].index(day)
        temperature, code, wind, direction, chance = (
            current["temperature_2m"],
            current["weather_code"],
            current["wind_speed_10m"],
            current["wind_direction_10m"],
            daily["precipitation_probability_max"][index],
        )
        temperature = rounded_fahrenheit(temperature)
        if temperature is None or any(value is None for value in (code, wind, direction, chance)):
            return {}
        return {
            "temperature": temperature,
            "weatherCode": int(code),
            "condition": weather_label(int(code)),
            "windMph": round(float(wind)),
            "windDirection": wind_compass(float(direction)),
            "precipChance": max(0, min(100, round(float(chance)))),
        }
    except (KeyError, TypeError, ValueError, IndexError):
        return {}


def forecast_from_response(payload: dict, day: str) -> dict:
    forecast = {"date": day, "types": precipitation_types(payload["daily"], day)}
    forecast.update(daily_temperatures(payload, day))
    forecast.update(current_conditions(payload, day))
    forecast.update(daily_precipitation(payload, day))
    return forecast


def fetch_precipitation(day: str) -> dict:
    response = requests.get(
        FORECAST_API,
        params={
            "latitude": 40.7831,
            "longitude": -73.9712,
            "timezone": "America/New_York",
            "forecast_days": 1,
            "temperature_unit": "fahrenheit",
            "wind_speed_unit": "mph",
            "current": "temperature_2m,weather_code,wind_speed_10m,wind_direction_10m",
            "daily": "precipitation_sum,rain_sum,showers_sum,snowfall_sum,weather_code,precipitation_probability_max,temperature_2m_max,temperature_2m_min",
        },
        timeout=8,
    )
    response.raise_for_status()
    return forecast_from_response(response.json(), day)
