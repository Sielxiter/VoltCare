"""Validate MQTT events before they leave the local gateway."""

from datetime import datetime
import json
import re
from typing import Any


TOPIC_PATTERN = re.compile(r"^voltcare/bornes/([^/]+)/events$")
EVENT_TYPES = {"TELEMETRY", "SESSION_STARTED", "SESSION_ENDED", "FAULT", "STATUS_CHANGED"}
STATUSES = {"Disponible", "En charge", "Hors service"}
BASE_FIELDS = {"message_id", "borne_id", "event_type", "status", "timestamp"}
OPTIONAL_FIELDS = {"session_id", "client_id", "temperature", "voltage", "current", "energy", "error_code"}


class ValidationError(ValueError):
    """An MQTT payload does not satisfy the VoltCare contract."""


def _is_number(value: Any) -> bool:
    return isinstance(value, (int, float)) and not isinstance(value, bool)


def _require_nonempty_string(event: dict[str, Any], field: str) -> None:
    if not isinstance(event.get(field), str) or not event[field].strip():
        raise ValidationError(f"{field} must be a non-empty string")


def _require_number(event: dict[str, Any], field: str, nonnegative: bool = False) -> None:
    value = event.get(field)
    if not _is_number(value):
        raise ValidationError(f"{field} must be a number")
    if nonnegative and value < 0:
        raise ValidationError(f"{field} must not be negative")


def validate_event(topic: str, payload: bytes) -> dict[str, Any]:
    """Return a validated event or raise ValidationError without publishing it."""
    topic_match = TOPIC_PATTERN.fullmatch(topic)
    if not topic_match:
        raise ValidationError("topic must be voltcare/bornes/{borne_id}/events")

    try:
        event = json.loads(payload.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError) as exc:
        raise ValidationError("payload must be UTF-8 JSON") from exc
    if not isinstance(event, dict):
        raise ValidationError("payload must be a JSON object")

    unknown_fields = set(event) - BASE_FIELDS - OPTIONAL_FIELDS
    if unknown_fields:
        raise ValidationError(f"unknown fields: {', '.join(sorted(unknown_fields))}")
    for field in BASE_FIELDS:
        _require_nonempty_string(event, field)

    if event["borne_id"] != topic_match.group(1):
        raise ValidationError("borne_id must match the MQTT topic")
    if event["event_type"] not in EVENT_TYPES:
        raise ValidationError("unknown event_type")
    if event["status"] not in STATUSES:
        raise ValidationError("unknown status")
    try:
        timestamp = event["timestamp"].replace("Z", "+00:00")
        if datetime.fromisoformat(timestamp).tzinfo is None:
            raise ValueError
    except ValueError as exc:
        raise ValidationError("timestamp must be an ISO 8601 UTC datetime") from exc

    event_type = event["event_type"]
    if event_type == "TELEMETRY":
        for field in ("temperature", "voltage", "current"):
            _require_number(event, field)
        if event["status"] == "En charge":
            _require_nonempty_string(event, "session_id")
            _require_number(event, "energy", nonnegative=True)
    elif event_type == "SESSION_STARTED":
        _require_nonempty_string(event, "session_id")
        _require_nonempty_string(event, "client_id")
    elif event_type == "SESSION_ENDED":
        _require_nonempty_string(event, "session_id")
        _require_number(event, "energy", nonnegative=True)
    elif event_type == "FAULT":
        _require_nonempty_string(event, "error_code")

    if "energy" in event:
        _require_number(event, "energy", nonnegative=True)
    return event
