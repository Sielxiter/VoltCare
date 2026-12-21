import pytest
from fastapi.testclient import TestClient

from app.main import app

client = TestClient(app)
NORMAL = {
    "request_id": "REQ-001", "borne_id": "B001", "temperature": 32, "voltage": 231,
    "current": 16, "energy": 12.5, "timestamp": "2026-11-28T10:30:00Z",
}


def predict(**changes):
    return client.post("/api/v1/predict", json={**NORMAL, **changes})


def test_response_matches_the_contract():
    response = predict()
    assert response.status_code == 200
    body = response.json()
    assert body["request_id"] == "REQ-001" and body["borne_id"] == "B001"
    assert 0 <= body["risk_score"] <= 100
    assert body["model_version"] == "1.0"


def test_worn_charger_scores_above_threshold_and_normal_below():
    worn = predict(temperature=80, voltage=205, current=38).json()["risk_score"]
    normal = predict().json()["risk_score"]
    assert worn > 70
    assert normal <= 70


@pytest.mark.parametrize("changes", [
    {"energy": -1},
    {"temperature": "hot"},
    {"timestamp": "2026-11-28T10:30:00"},
    {"request_id": ""},
])
def test_invalid_input_returns_422(changes):
    assert predict(**changes).status_code == 422


def test_missing_field_returns_422():
    body = dict(NORMAL)
    del body["voltage"]
    assert client.post("/api/v1/predict", json=body).status_code == 422


def test_api_key_is_enforced_when_configured(monkeypatch):
    monkeypatch.setenv("AI_API_KEY", "test-key")
    assert predict().status_code == 401
    ok = client.post("/api/v1/predict", json=NORMAL, headers={"X-API-Key": "test-key"})
    assert ok.status_code == 200
