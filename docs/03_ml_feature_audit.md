# Machine Learning Feature Audit and Dataset Design

## 1. Purpose and scope

This report documents the initial feature-selection policy for the **Customer Churn Prediction and Retention Intelligence System**. It uses the results of `sql/09_profile_ml_target.sql` and `sql/10_audit_ml_features.sql` to define a **retrospective binary classification experiment**.

This is a feature audit, not evidence of prospective churn prediction. No model has been trained at this stage.

## 2. Data sources and modeling population

- Source table: `core.CustomerChurn` (7,043 customer records, 38 fields).
- Eligible statuses: `Stayed` and `Churned`.
- Provisionally excluded: `Joined` (454 records), because these customers represent a different stage of the customer lifecycle. This exclusion is a modeling choice, not a statement that those customers cannot churn.
- Eligible population: **6,589 unique customers**; **0** missing customer IDs or invalid target labels.

| Original status | Target label | Records | Share of eligible customers |
|---|---:|---:|---:|
| Stayed | 0 | 4,720 | 71.63% |
| Churned | 1 | 1,869 | 28.37% |
| Joined | Excluded | 454 | Not applicable |

`customer_id` is retained for record tracking and validation only. It **must not** be supplied to a model as a predictive feature. `customer_status` is used only to derive `churn_label`.

## 3. Audit results

The audit covers **38 fields**. The following policy assigns each field to exactly one group. This policy refines the preliminary `Review` and `Hold` statuses produced by the SQL inventory; it does not claim that snapshot fields were available prior to churn.

| Decision | Count | Fields |
|---|---:|---|
| Retain for identification, not prediction | 1 | `customer_id` |
| Target only | 1 | `customer_status` |
| Exclude: direct post-outcome leakage | 2 | `churn_category`, `churn_reason` |
| Hold: temporal availability not established | 10 | `number_of_referrals`, `tenure_months`, `avg_monthly_long_distance_charges`, `avg_monthly_gb_download`, `monthly_charge`, `total_charges`, `total_refunds`, `total_extra_data_charges`, `total_long_distance_charges`, `total_revenue` |
| Hold: geography and high cardinality | 4 | `city`, `zip_code`, `latitude`, `longitude` |
| Hold: fairness assessment | 1 | `gender` |
| Hold: offer timing not established | 1 | `offer` |
| Candidate features: retrospective experiment only | 18 | Listed in Section 6 |
| **Total** | **38** | |

**Direct leakage evidence:** `churn_category` and `churn_reason` were populated for all 1,869 churned customers and for none of the 4,720 stayed or 454 joined customers. Both fields are excluded.

**Temporal limitation:** the typed core schema contains **0 date/time-typed columns**. The source dictionary describes `customer_status`, `tenure_months`, `total_charges`, and `total_revenue` in relation to the end of the quarter. `contract` is the customer's **current** contract, and `offer` is the **last accepted** marketing offer. The available data does not establish their values at an earlier prediction cutoff.

## 4. Missing values and cardinality

Missingness for the **6,589 eligible customers**:

| Field or group | Missing records | Missing percentage | Interpretation |
|---|---:|---:|---|
| Internet-dependent fields, e.g. `internet_type`, `online_security` | 1,344 each | 20.40% | Structural: absent when internet service is unavailable, based on previous checks |
| `avg_monthly_gb_download` | 1,344 | 20.40% | Structural; held out for temporal reasons |
| `multiple_lines` | 644 | 9.77% | Structural: absent without phone service |
| `avg_monthly_long_distance_charges` | 644 | 9.77% | Structural; held out for temporal reasons |
| `churn_category` and `churn_reason` | 4,720 each | 71.63% | Outcome-dependent: direct target leakage |

Do not treat structurally missing service fields as data-quality errors. The first SQL dataset preserves these `NULL` values. Imputation or explicit missing-category encoding must be fitted on training data only during later Python preprocessing.

High-cardinality variables were held out of the initial feature set: `city` has 1,106 distinct non-missing values and `zip_code` has 1,626. Geographic features can also encode sensitive contextual proxies. They warrant separate evaluation rather than automatic one-hot encoding.

## 5. Exploratory finding: contract type

Observed churn rates in the eligible population:

| Contract | Stayed | Churned | Total | Observed churn rate |
|---|---:|---:|---:|---:|
| Month-to-Month | 1,547 | 1,655 | 3,202 | 51.69% |
| One Year | 1,360 | 166 | 1,526 | 10.88% |
| Two Year | 1,813 | 48 | 1,861 | 2.58% |

These values show an **association**, not a causal effect of contract type on churn. The `contract` field is retained as a **snapshot-based retrospective candidate**; its historical availability at prediction time is unverified.

## 6. Experiment A: restricted retrospective feature set

The first reproducible dataset will contain **18 candidate features**, plus a tracking key (`customer_id`) and binary outcome (`churn_label`). These features are selected to avoid *known direct outcome leakage* and high-risk cumulative measures, **not** to establish prospective validity.

| Group | Selected fields | Count |
|---|---|---:|
| Demographic/context | `age`, `married`, `number_of_dependents` | 3 |
| Service configuration | `phone_service`, `multiple_lines`, `internet_service`, `internet_type`, `online_security`, `online_backup`, `device_protection_plan`, `premium_tech_support`, `streaming_tv`, `streaming_movies`, `streaming_music`, `unlimited_data` | 12 |
| Commercial snapshot | `contract`, `paperless_billing`, `payment_method` | 3 |
| **Total predictor candidates** | | **18** |

**Usage restrictions:**

- `customer_id`: join/debugging identifier only; exclude from model input matrix `X`.
- `churn_label`: target vector `y` only; exclude from `X`.
- All 18 features are **snapshot measurements**. Service configuration and contract/billing preferences may have changed during the outcome period. Their inclusion supports only a carefully labeled retrospective classification study.
- `gender` and all geography fields are held out pending fairness/proxy assessment. This is a scope decision, not a claim that the remaining variables are bias-free.
- `offer` is held out because the data describes the *last accepted* offer; it might be related to actions taken during the observation period.
- All monetary totals, monthly charge, usage averages, referrals, and tenure remain on hold because no reliable earlier observation cutoff is documented.

## 7. Dataset construction and validation plan

The SQL build script `sql/11_build_ml_dataset.sql` creates `ml.ChurnModelingDataset` from `core.CustomerChurn`:

1. Filter to `Stayed` and `Churned` only.
2. Map `Stayed = 0` and `Churned = 1`.
3. Copy the 18 candidate fields without categorical encoding or imputation.
4. Retain `customer_id` for lineage, not training.
5. Require 6,589 rows, 4,720 negative labels, 1,869 positive labels, no duplicate IDs, and no missing labels.
6. Prevent accidental duplicate loads; use a transaction and rollback on failure.

The modeling table deliberately omits `customer_status`, `churn_reason`, `churn_category`, and all fields on hold.

**Important:** SQL data construction is not a train/test split. When modeling in Python, perform a reproducible **stratified** train/test split first, then fit imputers and encoders on the training set using an `sklearn.pipeline.Pipeline` / `ColumnTransformer`. Keep the test set untouched until evaluation. Random split performance on this static snapshot cannot establish prospective performance.

## 8. Interpretation and limitations

This project will initially estimate how well selected end-of-quarter snapshot characteristics distinguish customers recorded as `Churned` versus `Stayed` in the same historical dataset. It **must not** be described as proven early warning or forward-looking churn prediction.

Additional longitudinal data (timestamps, historical feature snapshots, an observation cutoff, and a later outcome window) would be required to validate a genuinely prospective prediction use case. Even without direct leakage columns, contemporaneous snapshot features may encode information influenced by churn.

## 9. Next steps

- Run `sql/11_build_ml_dataset.sql` and inspect all validation outputs.
- Check the resulting schema and whether preserved null patterns match expectations.
- Implement model-ready preprocessing in Python without leaking test-set information.
- Train a simple majority-class baseline before comparing classification algorithms.
- Report accuracy, precision, recall, F1, ROC-AUC, and PR-AUC with clear definitions and explicit retrospective limitations.

## 10. References within this repository

- `docs/01_staging_validation.md`
- `docs/02_core_data_validation.md`
- `sql/09_profile_ml_target.sql`
- `sql/10_audit_ml_features.sql`
- `sql/11_build_ml_dataset.sql`
