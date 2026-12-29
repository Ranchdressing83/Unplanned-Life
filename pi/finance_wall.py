"""Read the optional finance view using a dedicated Firebase user."""

from __future__ import annotations

import re
import threading
import time
from datetime import datetime
from zoneinfo import ZoneInfo

from firebase_sync import FirebaseSync, decode_document


class FinanceWall:
    def __init__(self, settings: dict):
        finance = settings.get("finance_wall") or {}
        self.owner = finance.get("owner_uid") or ""
        shared = settings.get("firebase") or {}
        self.client = FirebaseSync({"firebase": {
            "project_id": shared.get("project_id"),
            "api_key": shared.get("api_key"),
            "owner_email": finance.get("email"),
            "owner_password": finance.get("password"),
        }})
        self.enabled = self.client.enabled and bool(re.fullmatch(r"[A-Za-z0-9_-]{1,128}", self.owner))
        self.lock = threading.Lock()
        self.control = {}
        self.control_checked = 0.0
        self.data = None
        self.data_checked = float("-inf")
        self.synced = ""
        self.revision = None

    def refresh(self) -> None:
        response = self.client._request(
            "GET", f"{self.client._base()}/finance/{self.owner}/config/wall"
        )
        if response.status_code == 404:
            control = {}
        else:
            response.raise_for_status()
            control = decode_document(response.json())
        with self.lock:
            self.control = control
            self.control_checked = time.monotonic()
            if control.get("enabled") is not True:
                self.data = None
                self.data_checked = float("-inf")
                return
        revision_response = self.client._request(
            "GET", f"{self.client._base()}/finance/{self.owner}/config/revision"
        )
        revision = None
        if revision_response.status_code != 404:
            revision_response.raise_for_status()
            revision = revision_response.json().get("updateTime")
        with self.lock:
            if self.data is not None and revision == self.revision:
                self.data_checked = time.monotonic()
                return
        coverage_response = self.client._request(
            "GET", f"{self.client._base()}/finance/{self.owner}/config/coverage"
        )
        entered_through = ""
        if coverage_response.status_code != 404:
            coverage_response.raise_for_status()
            entered_through = decode_document(coverage_response.json()).get("through", "")
        data = {"enteredThrough": entered_through}
        for collection in ("entries", "budgets", "bills", "goals"):
            docs = self.client._collection(f"finance/{self.owner}/{collection}")
            data[collection] = []
            for key, fields in docs.items():
                display_fields = {name: value for name, value in fields.items()
                                  if name not in ("note", "updatedAt")}
                data[collection].append({**display_fields, "id": key})
        with self.lock:
            self.revision = revision
            self.data = data
            self.data_checked = time.monotonic()
            self.synced = datetime.now(ZoneInfo("America/New_York")).strftime("%b %d, %I:%M %p ET")

    def payload(self) -> dict:
        with self.lock:
            now = time.monotonic()
            if self.control.get("enabled") is not True or now - self.control_checked > 45:
                return {"enabled": False}
            return {
                "enabled": True,
                "month": self.control.get("month"),
                "filter": self.control.get("filter", "overall"),
                "view": self.control.get("view", "overview"),
                "period": self.control.get("period", "month"),
                "grouping": self.control.get("grouping", "group"),
                "data": self.data,
                "updated": self.synced,
                "stale": now - self.data_checked > 100,
            }
