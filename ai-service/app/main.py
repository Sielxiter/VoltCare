"""VoltCare risk prediction API (docs/ai-api-contract.md)."""

import hmac
import math
import os
from datetime import datetime
from pathlib import Path

import joblib
import numpy as np
from fastapi import Depends, FastAPI, Header, HTTPException
from pydantic import BaseModel, Field, field_validator

MODEL_PATH = Path(os.getenv("MODEL_PATH", Path(__file__).parent.parent / "model" / "model.joblib"))
bundle = joblib.load(MODEL_PATH)

app = FastAPI(title="VoltCare AI service", version=bundle["version"])


class PredictionRequest(BaseModel):
    request_id: str = Field(min_length=1, max_length=255)
    borne_id: str = Field(min_length=1, max_length=255)
    temperature: float
    voltage: float
    current: float
    energy: float = Field(ge=0)
    timestamp: datetime

    @field_validator("temperature", "voltage", "current", "energy")
    @classmethod
    def finite(cls, value: float) -> float:
        if not math.isfinite(value):
            raise ValueError("must be a finite number")
        return value

    @field_validator("timestamp")
    @classmethod
    def utc(cls, value: datetime) -> datetime:
        if value.tzinfo is None:
            raise ValueError("must include a UTC offset, for example 2026-11-28T10:30:00Z")
        return value


class PredictionResponse(BaseModel):
    request_id: str
    borne_id: str
    risk_score: float
    model_version: str


def require_api_key(x_api_key: str | None = Header(default=None)) -> None:
    """When AI_API_KEY is set, every prediction call must send it in X-API-Key."""
    expected = os.getenv("AI_API_KEY")
    if expected and not hmac.compare_digest(x_api_key or "", expected):
        raise HTTPException(status_code=401, detail="Invalid or missing API key")


@app.get("/health")
def health() -> dict:
    return {"status": "ok", "model_version": bundle["version"]}


@app.post("/api/v1/predict", response_model=PredictionResponse, dependencies=[Depends(require_api_key)])
def predict(request: PredictionRequest) -> PredictionResponse:
    row = np.array([[getattr(request, name) for name in bundle["features"]]])
    probability = float(bundle["model"].predict_proba(row)[0, 1])
    return PredictionResponse(
        request_id=request.request_id,
        borne_id=request.borne_id,
        risk_score=round(min(100.0, max(0.0, probability * 100)), 2),
        model_version=bundle["version"],
    )
