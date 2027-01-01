"""OAuth and Platform Event publishing for the VoltCare gateway."""

import os
import time
from typing import Any

import requests


FIELD_MAPPING = {
    "message_id": "Message_Id__c",
    "borne_id": "Borne_Id__c",
    "session_id": "Session_Id__c",
    "client_id": "Client_Id__c",
    "event_type": "Event_Type__c",
    "status": "Status__c",
    "temperature": "Temperature__c",
    "voltage": "Voltage__c",
    "current": "Current__c",
    "energy": "Energy__c",
    "error_code": "Error_Code__c",
    "timestamp": "Timestamp__c",
}


class SalesforcePublisher:
    """Publish validated events with an OAuth 2.0 client-credentials token."""

    def __init__(self) -> None:
        self.login_url = os.getenv("SF_LOGIN_URL", "").rstrip("/")
        self.client_id = os.getenv("SF_CLIENT_ID")
        self.client_secret = os.getenv("SF_CLIENT_SECRET")
        self.api_version = os.getenv("SF_API_VERSION", "68.0")
        self.dry_run = os.getenv("DRY_RUN", "true").lower() == "true"
        self.access_token: str | None = None
        self.instance_url: str | None = None
        self.session = requests.Session()

    def _authenticate(self) -> None:
        if not self.client_id or not self.client_secret:
            raise RuntimeError("SF_CLIENT_ID and SF_CLIENT_SECRET are required when DRY_RUN=false")
        if not self.login_url:
            raise RuntimeError(
                "SF_LOGIN_URL is required when DRY_RUN=false. "
                "Set it to your Salesforce My Domain URL."
            )
        if self.login_url in {"https://login.salesforce.com", "https://test.salesforce.com"}:
            raise RuntimeError(
                "Client Credentials requires your Salesforce My Domain URL for SF_LOGIN_URL, "
                "not login.salesforce.com or test.salesforce.com."
            )

        try:
            response = self.session.post(
                f"{self.login_url}/services/oauth2/token",
                data={
                    "grant_type": "client_credentials",
                    "client_id": self.client_id,
                    "client_secret": self.client_secret,
                },
                timeout=15,
            )
        except requests.RequestException as exc:
            raise RuntimeError("Could not connect to Salesforce for OAuth authentication") from exc

        if not response.ok:
            try:
                oauth_error = response.json()
                error_code = oauth_error.get("error", f"HTTP {response.status_code}")
                description = oauth_error.get("error_description", "")
            except ValueError:
                error_code = f"HTTP {response.status_code}"
                description = ""
            detail = f": {description}" if description else ""
            raise RuntimeError(f"Salesforce OAuth authentication failed ({error_code}){detail}")

        try:
            token = response.json()
            self.access_token = token["access_token"]
            self.instance_url = token["instance_url"].rstrip("/")
        except (KeyError, ValueError) as exc:
            raise RuntimeError("Salesforce OAuth response did not contain a usable access token") from exc

    def query(self, soql: str) -> list[dict[str, Any]]:
        """Run a SOQL query and return every record, following pagination."""
        if not self.access_token or not self.instance_url:
            self._authenticate()

        records: list[dict[str, Any]] = []
        url = f"{self.instance_url}/services/data/v{self.api_version}/query"
        params: dict[str, str] | None = {"q": soql}
        refreshed = False
        while url:
            try:
                response = self.session.get(
                    url,
                    params=params,
                    headers={"Authorization": f"Bearer {self.access_token}"},
                    timeout=15,
                )
            except requests.RequestException as exc:
                raise RuntimeError("Could not reach Salesforce for a query") from exc
            if response.status_code == 401 and not refreshed:
                self._authenticate()
                refreshed = True
                continue
            if not response.ok:
                raise RuntimeError(f"Salesforce query failed (HTTP {response.status_code})")
            body = response.json()
            records.extend(body.get("records", []))
            next_url = body.get("nextRecordsUrl")
            url = f"{self.instance_url}{next_url}" if next_url else ""
            params = None
        return records

    def fetch_state(self) -> dict[str, dict[str, Any]]:
        """Return each charging point's status and its active session, keyed by external ID.

        The simulator uses this to follow changes made in Salesforce, such as a
        session a customer starts or stops in the portal.
        """
        state: dict[str, dict[str, Any]] = {}
        # One query (one API call): each point with its active session, if any.
        for borne in self.query(
            "SELECT External_Id__c, Status__c, Last_Status_Timestamp__c, Last_Maintenance__c, "
            "(SELECT External_Id__c, Client__r.External_Id__c, Energy__c "
            "FROM Charging_Sessions__r WHERE Status__c = 'En cours' "
            "ORDER BY Start_Time__c DESC LIMIT 1) "
            "FROM Borne__c"
        ):
            sessions = (borne.get("Charging_Sessions__r") or {}).get("records") or []
            session = sessions[0] if sessions else None
            state[borne["External_Id__c"]] = {
                "status": borne["Status__c"],
                "status_at": borne["Last_Status_Timestamp__c"],
                # A maintenance Case was closed: the simulator resets the point's wear.
                "maintained_at": borne.get("Last_Maintenance__c"),
                "session": {
                    "id": session["External_Id__c"],
                    "client_id": (session.get("Client__r") or {}).get("External_Id__c"),
                    "energy": session.get("Energy__c") or 0.0,
                }
                if session
                else None,
            }
        return state

    def publish(self, event: dict[str, Any]) -> None:
        payload = {FIELD_MAPPING[key]: value for key, value in event.items()}
        if self.dry_run:
            print(f"DRY RUN → Borne_Telemetry__e: {payload}")
            return

        if not self.access_token or not self.instance_url:
            self._authenticate()

        url = f"{self.instance_url}/services/data/v{self.api_version}/sobjects/Borne_Telemetry__e/"
        headers = {"Authorization": f"Bearer {self.access_token}"}
        for attempt in range(1, 4):
            try:
                response = self.session.post(url, headers=headers, json=payload, timeout=15)
                if response.status_code == 401 and attempt == 1:
                    self._authenticate()
                    headers["Authorization"] = f"Bearer {self.access_token}"
                    continue
                if response.status_code in (429, 500, 502, 503, 504) and attempt < 3:
                    time.sleep(attempt)
                    continue
                response.raise_for_status()
                print(f"Published {event['message_id']} to Salesforce.")
                return
            except requests.RequestException as exc:
                if attempt == 3:
                    raise RuntimeError("Salesforce publish failed after 3 attempts") from exc
                time.sleep(attempt)
