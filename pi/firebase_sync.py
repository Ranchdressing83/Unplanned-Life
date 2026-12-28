"""Read and write habits/settings in Firestore. Never stores the ICS URL."""

from __future__ import annotations

import json
from pathlib import Path

import requests
from google.auth.transport.requests import Request
from google.oauth2 import service_account

from config import HABITS, firebase_configured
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
        response.raise_for_status()
        payload = response.json()
        self._token = payload["idToken"]
        self._refresh = payload.get("refreshToken")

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

    def pull_habits(self) -> dict[str, dict]:
        url = f"{self._base()}/habitDays"
        days = {}
        page_token = None
        while True:
            params = {"pageSize": 300}
            if page_token:
                params["pageToken"] = page_token
            response = self._request("GET", url, params=params)
            if response.status_code == 404:
                return days
            response.raise_for_status()
            payload = response.json()
            for doc in payload.get("documents") or []:
                name = doc.get("name", "")
                day = name.rsplit("/", 1)[-1]
                data = decode_document(doc)
                days[day] = normalize_day(data)
            page_token = payload.get("nextPageToken")
            if not page_token:
                break
        return days

    def push_habit_day(self, day: str, marks: dict) -> None:
        marks = normalize_day(marks)
        url = f"{self._base()}/habitDays/{day}"
        body = encode_document(marks)
        mask = "&".join(f"updateMask.fieldPaths={habit}" for habit in HABITS)
        response = self._request("PATCH", f"{url}?{mask}", json=body)
        response.raise_for_status()

    def pull_settings(self) -> dict:
        url = f"{self._base()}/settings/app"
        response = self._request("GET", url)
        if response.status_code == 404:
            return default_display_settings()
        response.raise_for_status()
        return normalize_settings(decode_document(response.json()))

    def push_settings(self, settings: dict) -> None:
        settings = normalize_settings(settings)
        url = f"{self._base()}/settings/app"
        body = encode_document(
            {
                "look": settings["look"],
                "darkMode": settings["darkMode"],
                "displayOn": settings["displayOn"],
                "defaultWindows": settings["defaultWindows"],
                "dayOverrides": settings["dayOverrides"],
            }
        )
        response = self._request("PATCH", url, json=body)
        response.raise_for_status()

    def push_calendar_snapshot(self, snapshot: dict) -> None:
        url = f"{self._base()}/calendar/snapshot"
        events_json = json.dumps(snapshot.get("events") or [])
        body = encode_document(
            {
                "fetchedAt": snapshot.get("fetchedAt") or "",
                "stale": bool(snapshot.get("stale")),
                "eventsJson": events_json[:180000],
            }
        )
        response = self._request("PATCH", url, json=body)
        response.raise_for_status()
