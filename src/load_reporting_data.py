"""Load validated retrospective ML reporting artifacts into SQL Server.

This module never fits or scores a model. It accepts the four DataFrames
already computed by notebooks/03_model_optimization.ipynb and writes them
atomically to the four reporting tables created by script 13.

The default is dry_run=True: no database writes or SQL connection are made.
No credentials, raw CSVs, or client-level files are stored by this module.
"""

from __future__ import annotations

from decimal import Decimal, ROUND_HALF_UP
from math import isclose, isfinite

import pandas as pd
from sqlalchemy import create_engine, text

_DECIMAL_STEP = Decimal("0.0000000001")
_DEFAULT_RUN_KEY = "telco-churn-rf-retrospective-v1"


def _decimal(value: object) -> Decimal:
    """Convert a finite numeric value to SQL DECIMAL with ten places."""
    number = float(value)
    if not isfinite(number):
        raise ValueError("Reporting metrics must contain finite numbers.")
    return Decimal(str(number)).quantize(
        _DECIMAL_STEP, rounding=ROUND_HALF_UP
    )


def _integer(value: object, field: str) -> int:
    if pd.isna(value) or not isfinite(float(value)):
        raise ValueError(f"{field} must be a finite integer.")
    result = int(value)
    if float(result) != float(value):
        raise ValueError(f"{field} must be an integer.")
    return result


def _require_columns(frame: pd.DataFrame, fields: set[str], name: str) -> None:
    missing = fields.difference(frame.columns)
    if missing:
        raise ValueError(f"{name} is missing columns: {sorted(missing)}")
    if frame[list(fields)].isna().any().any():
        raise ValueError(f"{name} contains nulls in required columns.")


def _unique_case_insensitive(values: list[str], name: str) -> None:
    if len(values) != len(set(v.casefold() for v in values)):
        raise ValueError(f"{name} contains duplicate keys.")


def prepare_reporting_payloads(
    *,
    model_audit_summary: pd.DataFrame,
    final_test_customer_results: pd.DataFrame,
    feature_importance_df: pd.DataFrame,
    contract_churn_summary: pd.DataFrame,
    run_key: str = _DEFAULT_RUN_KEY,
) -> dict[str, object]:
    """Validate four completed-model DataFrames and prepare SQL-safe records."""

    if not isinstance(run_key, str) or not run_key.strip() or len(run_key) > 120:
        raise ValueError("run_key must be a non-empty string of up to 120 characters.")

    _require_columns(
        model_audit_summary,
        {
            "Model", "Training_Customers", "Test_Customers", "Estimators",
            "Max_Depth", "Min_Samples_Leaf", "Threshold",
            "Test_Accuracy", "Test_Precision", "Test_Recall", "Test_F1",
            "Test_ROC_AUC", "Test_AP", "Test_Brier", "Test_Log_Loss",
        },
        "model_audit_summary",
    )
    _require_columns(
        final_test_customer_results,
        {"customer_id", "actual_churn_label", "predicted_churn_label", "churn_score"},
        "final_test_customer_results",
    )
    _require_columns(
        feature_importance_df,
        {"Feature", "Rank", "AP_Decrease_Mean", "AP_Decrease_Std"},
        "feature_importance_df",
    )
    _require_columns(
        contract_churn_summary,
        {"Contract", "Customers", "Churned", "Stayed", "Churn_Rate", "Training_Share"},
        "contract_churn_summary",
    )

    if len(model_audit_summary) != 1:
        raise ValueError("Exactly one finalized model run is required.")
    model = model_audit_summary.iloc[0]
    train_count = _integer(model["Training_Customers"], "Training_Customers")
    test_count = _integer(model["Test_Customers"], "Test_Customers")
    estimators = _integer(model["Estimators"], "Estimators")
    depth = _integer(model["Max_Depth"], "Max_Depth")
    leaf = _integer(model["Min_Samples_Leaf"], "Min_Samples_Leaf")
    threshold = float(model["Threshold"])

    if (
        str(model["Model"]) != "Random Forest"
        or (train_count, test_count, estimators, depth, leaf) != (5271, 1318, 200, 8, 5)
        or not isclose(threshold, 0.40, abs_tol=1e-12)
    ):
        raise ValueError("The model metadata differs from the audited frozen Random Forest run.")

    metric_map = {
        "TestAccuracy": "Test_Accuracy",
        "TestPrecision": "Test_Precision",
        "TestRecall": "Test_Recall",
        "TestF1": "Test_F1",
        "TestROCAUC": "Test_ROC_AUC",
        "TestAP": "Test_AP",
        "TestBrier": "Test_Brier",
        "TestLogLoss": "Test_Log_Loss",
    }
    for sql_name, source_name in metric_map.items():
        score = float(model[source_name])
        upper = float("inf") if sql_name == "TestLogLoss" else 1.0
        if not 0 <= score <= upper:
            raise ValueError(f"Invalid {source_name}: {score}")

    model_record = {
        "RunKey": run_key,
        "ModelName": "Random Forest",
        "SourceDataset": "ml.ChurnModelingDataset",
        "EvaluationScope": "Held-Out Test",
        "TrainingCustomers": train_count,
        "TestCustomers": test_count,
        "NumberOfEstimators": estimators,
        "MaxDepth": depth,
        "MinSamplesLeaf": leaf,
        "ClassWeight": None,
        "DecisionThreshold": _decimal(threshold),
        **{sql_field: _decimal(model[source]) for sql_field, source in metric_map.items()},
    }

    if len(final_test_customer_results) != test_count:
        raise ValueError("Test prediction row count differs from ModelRuns.TestCustomers.")

    predictions = []
    for raw in final_test_customer_results.to_dict(orient="records"):
        customer_id = str(raw["customer_id"])
        if not customer_id or len(customer_id) > 20:
            raise ValueError("Customer IDs must have 1-20 characters.")
        actual = _integer(raw["actual_churn_label"], "actual_churn_label")
        predicted = _integer(raw["predicted_churn_label"], "predicted_churn_label")
        score = float(raw["churn_score"])
        if actual not in (0, 1) or predicted not in (0, 1) or not 0 <= score <= 1:
            raise ValueError(f"Invalid test labels or score for customer {customer_id}.")
        # Exact boundary probabilities can have implementation-specific tie handling.
        if not isclose(score, threshold, abs_tol=1e-12) and predicted != int(score >= threshold):
            raise ValueError(f"Prediction/threshold mismatch for customer {customer_id}.")
        predictions.append({
            "CustomerID": customer_id,
            "ActualChurnLabel": actual,
            "PredictedChurnLabel": predicted,
            "ChurnScore": _decimal(score),
        })

    _unique_case_insensitive([r["CustomerID"] for r in predictions], "CustomerID")
    tn = sum(r["ActualChurnLabel"] == 0 and r["PredictedChurnLabel"] == 0 for r in predictions)
    fp = sum(r["ActualChurnLabel"] == 0 and r["PredictedChurnLabel"] == 1 for r in predictions)
    fn = sum(r["ActualChurnLabel"] == 1 and r["PredictedChurnLabel"] == 0 for r in predictions)
    tp = sum(r["ActualChurnLabel"] == 1 and r["PredictedChurnLabel"] == 1 for r in predictions)
    if (tn, fp, fn, tp) != (794, 150, 95, 279):
        raise ValueError("Test prediction outcomes differ from the audited confusion matrix.")
    checked_scores = {
        "TestAccuracy": (tn + tp) / test_count,
        "TestPrecision": tp / (tp + fp),
        "TestRecall": tp / (tp + fn),
        "TestF1": 2 * tp / (2 * tp + fp + fn),
    }
    for name, computed in checked_scores.items():
        if not isclose(float(model_record[name]), computed, abs_tol=5e-9):
            raise ValueError(f"Stored {name} differs from the held-out prediction labels.")

    if len(feature_importance_df) != 18:
        raise ValueError("Feature importance must contain exactly 18 original features.")
    features = []
    for raw in feature_importance_df.to_dict(orient="records"):
        feature = str(raw["Feature"])
        rank = _integer(raw["Rank"], "Rank")
        std = float(raw["AP_Decrease_Std"])
        if not feature or len(feature) > 128 or std < 0:
            raise ValueError("Invalid feature name or permutation standard deviation.")
        features.append({
            "FeatureName": feature,
            "FeatureRank": rank,
            "APDecreaseMean": _decimal(raw["AP_Decrease_Mean"]),
            "APDecreaseStd": _decimal(std),
            "AnalysisScope": "Training",
        })
    _unique_case_insensitive([r["FeatureName"] for r in features], "FeatureName")
    if set(r["FeatureRank"] for r in features) != set(range(1, 19)):
        raise ValueError("Feature ranks must contain each integer 1 through 18 once.")

    if len(contract_churn_summary) != 3:
        raise ValueError("Contract summary must contain exactly three categories.")
    contracts = []
    for raw in contract_churn_summary.to_dict(orient="records"):
        name = str(raw["Contract"])
        customers = _integer(raw["Customers"], "Customers")
        churned = _integer(raw["Churned"], "Churned")
        stayed = _integer(raw["Stayed"], "Stayed")
        churn_rate = float(raw["Churn_Rate"])
        share = float(raw["Training_Share"])
        if (
            not name or len(name) > 100 or customers <= 0
            or churned < 0 or stayed < 0 or customers != churned + stayed
            or not isclose(churn_rate, churned / customers, abs_tol=5e-10)
            or not isclose(share, customers / train_count, abs_tol=5e-10)
        ):
            raise ValueError(f"Invalid contract summary for {name}.")
        contracts.append({
            "ContractType": name,
            "Customers": customers,
            "Churned": churned,
            "Stayed": stayed,
            "ChurnRate": _decimal(churn_rate),
            "TrainingShare": _decimal(share),
            "AnalysisScope": "Training",
        })
    _unique_case_insensitive([r["ContractType"] for r in contracts], "ContractType")
    if sum(r["Customers"] for r in contracts) != train_count:
        raise ValueError("Contract totals do not match TrainingCustomers.")
    if sum(r["Churned"] for r in contracts) != 1495:
        raise ValueError("Contract churn totals do not match the audited training set.")

    return {
        "model": model_record,
        "predictions": predictions,
        "features": features,
        "contracts": contracts,
        "confusion": {"TN": tn, "FP": fp, "FN": fn, "TP": tp},
    }


def _assert_sql_source_matches(connection, predictions: list[dict]) -> None:
    """Check that saved customer IDs and labels match the validated ML source."""
    rows = connection.execute(text(
        "SELECT customer_id, churn_label FROM ml.ChurnModelingDataset"
    )).fetchall()
    by_id = {str(customer_id): int(label) for customer_id, label in rows}
    if len(rows) != 6589 or len(by_id) != 6589:
        raise ValueError("The source dataset is no longer the audited 6,589-row snapshot.")
    for row in predictions:
        if by_id.get(row["CustomerID"]) != row["ActualChurnLabel"]:
            raise ValueError(
                "An evaluated customer ID or actual label no longer matches "
                "ml.ChurnModelingDataset. No reporting rows were committed."
            )


def _assert_existing_run_matches(connection, run_id: int, payload: dict) -> None:
    """Verify a repeated import matches every stored row before skipping it."""
    parent_fields = list(payload["model"])
    parent_query = (
        "SELECT " + ", ".join(f"[{field}]" for field in parent_fields)
        + " FROM reporting.ModelRuns WHERE ModelRunID = :run_id"
    )
    stored_parent = connection.execute(
        text(parent_query), {"run_id": run_id}
    ).mappings().one()
    for field, expected in payload["model"].items():
        if stored_parent[field] != expected:
            raise RuntimeError(
                f"Existing RunKey has conflicting {field}. No rows were changed."
            )

    children = [
        (
            "ModelTestPredictions", "CustomerID", payload["predictions"],
            ["CustomerID", "ActualChurnLabel", "PredictedChurnLabel", "ChurnScore"],
        ),
        (
            "FeatureImportance", "FeatureName", payload["features"],
            ["FeatureName", "FeatureRank", "APDecreaseMean", "APDecreaseStd", "AnalysisScope"],
        ),
        (
            "ContractChurnSummary", "ContractType", payload["contracts"],
            ["ContractType", "Customers", "Churned", "Stayed", "ChurnRate", "TrainingShare", "AnalysisScope"],
        ),
    ]
    for table_name, key_field, expected_rows, fields in children:
        select = ", ".join(f"[{field}]" for field in fields)
        existing_rows = connection.execute(
            text(f"SELECT {select} FROM reporting.[{table_name}] WHERE ModelRunID = :run_id"),
            {"run_id": run_id},
        ).mappings().all()
        current = {str(row[key_field]): row for row in existing_rows}
        if len(current) != len(expected_rows):
            raise RuntimeError(
                f"Existing {table_name} row count differs. No rows were changed."
            )
        for expected in expected_rows:
            key = str(expected[key_field])
            stored = current.get(key)
            if stored is None or any(
                stored[field] != expected[field] for field in fields
            ):
                raise RuntimeError(
                    f"Existing {table_name} differs for {key}. No rows were changed."
                )


def load_reporting_data(
    *,
    connection_url,
    model_audit_summary: pd.DataFrame,
    final_test_customer_results: pd.DataFrame,
    feature_importance_df: pd.DataFrame,
    contract_churn_summary: pd.DataFrame,
    run_key: str = _DEFAULT_RUN_KEY,
    dry_run: bool = True,
) -> dict[str, object]:
    """Validate and (if explicitly enabled) atomically insert a frozen model run.

    A run key is immutable: duplicate imports are never inserted or overwritten.
    """
    payload = prepare_reporting_payloads(
        model_audit_summary=model_audit_summary,
        final_test_customer_results=final_test_customer_results,
        feature_importance_df=feature_importance_df,
        contract_churn_summary=contract_churn_summary,
        run_key=run_key,
    )
    summary = {
        "run_key": run_key,
        "ModelRuns": 1,
        "ModelTestPredictions": len(payload["predictions"]),
        "FeatureImportance": len(payload["features"]),
        "ContractChurnSummary": len(payload["contracts"]),
        "confusion": payload["confusion"],
    }
    if dry_run:
        print("REPORTING LOAD — VALIDATION ONLY (NO SQL WRITES)")
        print(summary)
        return {"status": "DRY_RUN", **summary}

    if connection_url is None:
        raise ValueError("A SQLAlchemy connection_url is required to write data.")
    engine = create_engine(connection_url)
    try:
        with engine.begin() as connection:
            _assert_sql_source_matches(connection, payload["predictions"])

            existing = connection.execute(text("""
                SELECT ModelRunID
                FROM reporting.ModelRuns WITH (UPDLOCK, HOLDLOCK)
                WHERE RunKey = :run_key
            """), {"run_key": run_key}).mappings().first()

            if existing is not None:
                run_id = int(existing["ModelRunID"])
                _assert_existing_run_matches(connection, run_id, payload)
                print("REPORTING LOAD — EXISTING RUN VERIFIED; NO NEW ROWS")
                return {"status": "ALREADY_LOADED", "ModelRunID": run_id, **summary}

            model_fields = list(payload["model"])
            statement = (
                "INSERT INTO reporting.ModelRuns ("
                + ", ".join(f"[{field}]" for field in model_fields)
                + ") OUTPUT INSERTED.ModelRunID VALUES ("
                + ", ".join(f":{field}" for field in model_fields)
                + ")"
            )
            run_id = int(connection.execute(text(statement), payload["model"]).scalar_one())

            inserts = [
                (
                    "ModelTestPredictions",
                    payload["predictions"],
                    ["CustomerID", "ActualChurnLabel", "PredictedChurnLabel", "ChurnScore"],
                ),
                (
                    "FeatureImportance",
                    payload["features"],
                    ["FeatureName", "FeatureRank", "APDecreaseMean", "APDecreaseStd", "AnalysisScope"],
                ),
                (
                    "ContractChurnSummary",
                    payload["contracts"],
                    ["ContractType", "Customers", "Churned", "Stayed", "ChurnRate", "TrainingShare", "AnalysisScope"],
                ),
            ]
            for table_name, rows, fields in inserts:
                cols = ["ModelRunID", *fields]
                query = (
                    f"INSERT INTO reporting.[{table_name}] ("
                    + ", ".join(f"[{name}]" for name in cols)
                    + ") VALUES ("
                    + ", ".join(f":{name}" for name in cols)
                    + ")"
                )
                data = [{"ModelRunID": run_id, **row} for row in rows]
                connection.execute(text(query), data)

            for table_name, expected in (
                ("ModelTestPredictions", 1318),
                ("FeatureImportance", 18),
                ("ContractChurnSummary", 3),
            ):
                actual = connection.execute(text(
                    f"SELECT COUNT(*) FROM reporting.[{table_name}] WHERE ModelRunID = :run_id"
                ), {"run_id": run_id}).scalar_one()
                if int(actual) != expected:
                    raise RuntimeError(
                        f"{table_name}: expected {expected}, inserted {actual}. Transaction rolled back."
                    )
    finally:
        engine.dispose()

    print("REPORTING LOAD — TRANSACTION COMMITTED")
    print({"ModelRunID": run_id, **summary})
    return {"status": "INSERTED", "ModelRunID": run_id, **summary}
