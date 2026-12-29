"""Read and write habits/settings in Firestore. Never stores the ICS URL."""

from __future__ import annotations

import json
import time
from pathlib import Path

import requests
from google.auth.transport.requests import Request
from google.oauth2 import service_account

from config import firebase_configured
from display_power import default_display_settings, normalize_settings
from habits import normalize_day

FIRESTORE_SCOPE = "https://www.googleapis.com/auth/datastore"
IDENTITY = "https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword"
TOKEN = "https://securetoken.googleapis.com/v1/token"


def _encode(value):
    if isinstance(value, bool):
        return {"booleanValue": value}
    if isinstance(value, int) and not isinstance(value, bool):
        return {"integerValue": str(value)}
    if isinstance(value, float):
        return {"doubleValue": value}
    if isinstance(value, str):
        return {"stringValue": value}
    if value is None:
        return {"nullValue": None}
    if isinstance(value, list):
        return {"arrayValue": {"values": [_encode(item) for item in value]}}
    if isinstance(value, dict):
        return {
            "mapValue": {
                "fields": {key: _encode(item) for key, item in value.items()}
            }
        }
    return {"stringValue": str(value)}


def _decode(field):
    if "booleanValue" in field:
        return field["booleanValue"]
    if "integerValue" in field:
        return int(field["integerValue"])
    if "doubleValue" in field:
        return field["doubleValue"]
    if "stringValue" in field:
        return field["stringValue"]
    if "nullValue" in field:
        return None
    if "arrayValue" in field:
        return [_decode(item) for item in field.get("arrayValue", {}).get("values", [])]
    if "mapValue" in field:
        fields = field.get("mapValue", {}).get("fields", {})
        return {key: _decode(item) for key, item in fields.items()}
    if "timestampValue" in field:
        return field["timestampValue"]
    return None


def decode_document(doc: dict | None) -> dict:
    if not doc:
        return {}
    fields = doc.get("fields") or {}
    return {key: _decode(value) for key, value in fields.items()}


def encode_document(data: dict) -> dict:
    return {"fields": {key: _encode(value) for key, value in data.items()}}


class FirebaseSync:
    def __init__(self, settings: dict):
        self.settings = settings
        self.fb = settings.get("firebase") or {}
        self._token = None
        self._refresh = None
        self._signin_blocked_until = 0.0
        self._signin_error = ""
        self.enabled = firebase_configured(settings)

    def _base(self) -> str:
        project = self.fb["project_id"]
        return (
            f"https://firestore.googleapis.com/v1/projects/{project}"
            "/databases/(default)/documents"
        )

    def _headers(self) -> dict:
        token = self._access_token()
        return {"Authorization": f"Bearer {token}", "Content-Type": "application/json"}

    def _access_token(self) -> str:
        sa_path = self.fb.get("service_account_path") or ""
        if sa_path and Path(sa_path).is_file():
            creds = service_account.Credentials.from_service_account_file(
                sa_path, scopes=[FIRESTORE_SCOPE]
            )
            creds.refresh(Request())
            return creds.token
        if self._token:
            return self._token
        self._sign_in()
        return self._token

    def _sign_in(self) -> None:
        now = time.time()
        if now < self._signin_blocked_until:
            raise RuntimeError(self._signin_error or "Firebase sign-in paused")
        response = requests.post(
            IDENTITY,
            params={"key": self.fb["api_key"]},
            json={
                "email": self.fb["owner_email"],
                "password": self.fb["owner_password"],
                "returnSecureToken": True,
            },
            timeout=20,
        )
        if not response.ok:
            message = "Firebase sign-in failed"
            try:
                detail = (response.json().get("error") or {}).get("message") or ""
            except ValueError:
                detail = ""
            if detail:
                message = f"Firebase sign-in failed: {detail}"
            wait = 15 * 60 if "TOO_MANY_ATTEMPTS" in detail else 120
            self._signin_blocked_until = now + wait
            self._signin_error = message
            self._token = None
            raise RuntimeError(message)
        payload = response.json()
        self._token = payload["idToken"]
        self._refresh = payload.get("refreshToken")
        self._signin_blocked_until = 0.0
        self._signin_error = ""

    def refresh_token(self) -> None:
        if not self._refresh or not self.fb.get("api_key"):
            self._token = None
            return
        response = requests.post(
            TOKEN,
            params={"key": self.fb["api_key"]},
            data={"grant_type": "refresh_token", "refresh_token": self._refresh},
            timeout=20,
        )
        if response.ok:
            payload = response.json()
            self._token = payload.get("id_token")
            self._refresh = payload.get("refresh_token") or self._refresh
        else:
            self._token = None

    def _request(self, method: str, url: str, **kwargs):
        headers = self._headers()
        response = requests.request(method, url, headers=headers, timeout=20, **kwargs)
        if response.status_code == 401:
            self.refresh_token()
            headers = self._headers()
            response = requests.request(
                method, url, headers=headers, timeout=20, **kwargs
            )
        return response

    def _collection(self, collection: str) -> dict[str, dict]:
        docs = {}
        page_token = None
        while True:
            params = {"pageSize": 300}
            if page_token:
                params["pageToken"] = page_token
            response = self._request("GET", f"{self._base()}/{collection}", params=params)
            if response.status_code == 404:
                return docs
            response.raise_for_status()
            payload = response.json()
            for doc in payload.get("documents") or []:
                docs[doc["name"].rsplit("/", 1)[-1]] = decode_document(doc)
            page_token = payload.get("nextPageToken")
            if not page_token:
                return docs

    def _query(self, collection: str, field_filter: dict | None = None) -> list[dict]:
        query = {"from": [{"collectionId": collection}]}
        if field_filter:
            query["where"] = {"fieldFilter": field_filter}
        response = self._request("POST", f"{self._base()}:runQuery", json={"structuredQuery": query})
        response.raise_for_status()
        return response.json()

    def pull_habits(self, since: str | None) -> tuple[dict[str, dict], str]:
        field_filter = None
        if since:
            field_filter = {"field": {"fieldPath": "updatedAt"}, "op": "GREATER_THAN",
                            "value": {"timestampValue": since}}
        results = self._query("habitDays", field_filter)
        days = {}
        for row in results:
            if doc := row.get("document"):
                day = doc["name"].rsplit("/", 1)[-1]
                days[day] = normalize_day(decode_document(doc))
        # The earliest result's read time is safe even if the query spans multiple read times.
        return days, next(row["readTime"] for row in results if row.get("readTime"))

    def push_day_changes(self, day: str, changes: dict) -> dict:
        url = f"{self._base()}/habitDays/{day}"
        update = encode_document(changes)
        update["name"] = url.split("/v1/", 1)[1]
        writes = [{
            "update": update,
            "updateMask": {"fieldPaths": list(changes)},
            "updateTransforms": [{"fieldPath": "updatedAt", "setToServerValue": "REQUEST_TIME"}],
        }]
        response = self._request("POST", f"{self._base()}:commit", json={"writes": writes})
        response.raise_for_status()
        response = self._request("GET", url)
        response.raise_for_status()
        return normalize_day(decode_document(response.json()))

    def pull_tasks(self, open_only: bool = False) -> dict[str, dict]:
        if not open_only:
            return self._collection("tasks")
        rows = self._query("tasks", {"field": {"fieldPath": "completed"},
                                    "op": "EQUAL", "value": {"booleanValue": False}})
        return {
            doc["name"].rsplit("/", 1)[-1]: decode_document(doc)
            for row in rows if (doc := row.get("document"))
        }

    def save_task(self, task_id: str, changes: dict) -> dict:
        response = self._request(
            "PATCH", f"{self._base()}/tasks/{task_id}",
            params=[("updateMask.fieldPaths", key) for key in changes],
            json=encode_document(changes),
        )
        response.raise_for_status()
        return decode_document(response.json())

    def delete_task(self, task_id: str) -> None:
        response = self._request("DELETE", f"{self._base()}/tasks/{task_id}")
        if response.status_code != 404:
            response.raise_for_status()

    def pull_away_days(self) -> dict[str, dict]:
        return self._collection("awayDays")

    def save_away_day(self, day: str, entry: dict | None) -> None:
        self._save_calendar_marker("awayDays", day, entry)

    def pull_starred_days(self) -> dict[str, dict]:
        return self._collection("starredDays")

    def save_starred_day(self, day: str, entry: dict | None) -> None:
        self._save_calendar_marker("starredDays", day, entry)

    def _save_calendar_marker(self, collection: str, day: str, entry: dict | None) -> None:
        url = f"{self._base()}/{collection}/{day}"
        if entry is None:
            response = self._request("DELETE", url)
            if response.status_code == 404:
                return
        else:
            response = self._request("PATCH", url, json=encode_document(entry))
        response.raise_for_status()

    def pull_settings(self) -> dict:
        url = f"{self._base()}/settings/app"
        response = self._request("GET", url)
        if response.status_code == 404:
            return default_display_settings()
        response.raise_for_status()
        return normalize_settings(decode_document(response.json()))

    def push_settings(self, settings: dict, fields: list[str] | None = None) -> None:
        settings = normalize_settings(settings)
        url = f"{self._base()}/settings/app"
        body = encode_document({field: settings[field] for field in (fields or settings)})
        response = self._request(
            "PATCH", url, params=[("updateMask.fieldPaths", field) for field in fields] if fields else None,
            json=body,
        )
        response.raise_for_status()

    def push_weekday_hours(self, weekday: str, windows: list | None) -> None:
        schedule = {} if windows is None else {weekday: windows}
        response = self._request(
            "PATCH", f"{self._base()}/settings/app",
            params=[("updateMask.fieldPaths", f"weeklyWindows.{weekday}")],
            json=encode_document({"weeklyWindows": schedule}),
        )
        response.raise_for_status()

    def push_calendar_snapshot(self, snapshot: dict) -> None:
        url = f"{self._base()}/calendar/snapshot"
        events = snapshot.get("events") or []
        # Stay within the Firestore field limit without cutting an event's JSON in half.
        encoded_events = []
        length = 2
        for event in events:
            encoded = json.dumps(event, separators=(",", ":"))
            length += len(encoded) + bool(encoded_events)
            if length > 180000:
                break
            encoded_events.append(encoded)
        events_json = "[" + ",".join(encoded_events) + "]"
        body = encode_document(
            {
                "fetchedAt": snapshot.get("fetchedAt") or "",
                "stale": bool(snapshot.get("stale")),
                "eventsJson": events_json,
                "yearEventDates": snapshot.get("yearEventDates") or [],
            }
        )
        response = self._request("PATCH", url, json=body)
        response.raise_for_status()
