"""Train the VoltCare charger risk model on synthetic data.

The Mendeley dataset labels battery faults, not charger hardware failures
(see docs/VoltCare_Mendeley_Dataset.md), so this first model learns from a
synthetic charger-wear dataset instead. Its scores show the pipeline works;
they are not a validated failure prediction.
"""

import json
from pathlib import Path

import joblib
import numpy as np
from sklearn.ensemble import RandomForestClassifier
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import average_precision_score, f1_score, recall_score
from sklearn.model_selection import train_test_split

FEATURES = ["temperature", "voltage", "current", "energy"]
MODEL_VERSION = "1.0"
OUTPUT = Path(__file__).parent / "model"
SEED = 42


def synthetic_dataset(rows: int = 30_000, seed: int = SEED):
    """Healthy chargers stay in the simulator's normal ranges; worn ones drift."""
    rng = np.random.default_rng(seed)
    worn = rng.random(rows) < 0.15
    temperature = np.where(worn, rng.normal(60, 12, rows), rng.normal(33, 7, rows))
    voltage = np.where(
        worn,
        230 + rng.choice([-1, 1], rows) * rng.normal(17, 7, rows),
        rng.normal(230, 4, rows),
    )
    current = np.where(worn, rng.normal(30, 8, rows), rng.uniform(6, 32, rows))
    energy = rng.uniform(0, 60, rows)
    # Some worn chargers look normal and some healthy ones run hot: keep it imperfect.
    label = np.where(rng.random(rows) < 0.05, ~worn, worn).astype(int)
    features = np.column_stack([temperature, voltage, current.clip(0), energy])
    return features, label


def evaluate(model, x_test, y_test) -> dict:
    probability = model.predict_proba(x_test)[:, 1]
    predicted = (probability > 0.70).astype(int)
    return {
        "recall_at_70": round(recall_score(y_test, predicted), 3),
        "f1_at_70": round(f1_score(y_test, predicted), 3),
        "pr_auc": round(average_precision_score(y_test, probability), 3),
    }


def main() -> None:
    features, label = synthetic_dataset()
    x_train, x_test, y_train, y_test = train_test_split(
        features, label, test_size=0.25, random_state=SEED, stratify=label
    )
    baseline = LogisticRegression(max_iter=1000).fit(x_train, y_train)
    forest = RandomForestClassifier(
        n_estimators=150, max_depth=10, min_samples_leaf=20, random_state=SEED, n_jobs=-1
    ).fit(x_train, y_train)

    metrics = {
        "model_version": MODEL_VERSION,
        "data": "synthetic charger-wear dataset, 30000 rows, 15% worn, 5% label noise",
        "threshold": "risk score > 70",
        "baseline_logistic_regression": evaluate(baseline, x_test, y_test),
        "random_forest": evaluate(forest, x_test, y_test),
    }
    OUTPUT.mkdir(exist_ok=True)
    joblib.dump({"model": forest, "features": FEATURES, "version": MODEL_VERSION}, OUTPUT / "model.joblib")
    (OUTPUT / "metrics.json").write_text(json.dumps(metrics, indent=2) + "\n")
    print(json.dumps(metrics, indent=2))


if __name__ == "__main__":
    main()
