# VoltCare --- Mendeley EV Charging Dataset

## Dataset overview

-   Source: [Mendeley Data --- EV charging
    dataset](https://data.mendeley.com/datasets/c7gg94tmvz/3)
-   Candidate file: `processed_data_longer_than_30.xlsx`
-   Reported size: 1,547,432 observations across 21,175 charging
    sequences and 30 charging stations.
-   Reported sampling interval: one minute.
-   Reported license: CC BY 4.0.

## Compatibility with VoltCare

| Our required field | Dataset column | Available |
| --- | --- | --- |
| Temperature | `charging_gun_temperature1` | ✅ |
| Voltage | `chargingv` | ✅ |
| Current | `charginga` | ✅ |
| Energy | `total_charging_kwh` | ✅ |
| Timestamp | `end_time` | ✅ |
| Fault label | `label` | ✅ |

The checkmarks indicate reported column availability, not full semantic compatibility. Verify units, sensor location, cumulative energy and timestamp semantics. The fault label concerns battery faults rather than confirmed charger hardware failures.

## Why this dataset is useful

The dataset is a promising candidate because its reported measurements
match the four numerical inputs in the VoltCare AI API contract. Real
charging measurements can help Member 3 explore realistic operating
conditions, train an experimental Random Forest classifier, and help
Member 2 calibrate the IoT simulator.

## Important limitation

The reported fault labels concern EV battery faults, not necessarily
charging station hardware failures. They do not directly establish
whether a charger will fail within the next 30 minutes. A model trained
on these labels must not be presented as a validated charger failure
predictor.

## Next steps for Member 3

1.  Download and inspect the raw dataset, column definitions, units,
    missing values and labels.
2.  Check whether fault onset timestamps and charger-specific failure
    labels are available.
3.  If suitable labels exist, construct the future-failure target and
    split data by time or charging sequence to prevent leakage.
4.  Compare Random Forest with a baseline model using recall, F1 and
    PR-AUC.
5.  If the labels are unsuitable, use real measurements to inform a
    synthetic charger-degradation dataset in coordination with Member 2.

**Verification status:** This document summarizes the dataset
description and compatibility assessment from our discussion. The raw
dataset has not been inspected; the reported statistics, column names
and license should be confirmed before training.
