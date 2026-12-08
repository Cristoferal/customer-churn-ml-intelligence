# SQL Reporting Integration and Validation

**Project:** Customer Churn Prediction and Retention Intelligence System  
**Document:** `docs/06_reporting_integration.md`  
**Database:** `CustomerChurnDB` (SQL Server)  
**Implementation:** `sql/13_create_reporting_tables.sql`, `src/load_reporting_data.py`  
**Validation:** `sql/14_validate_reporting_data.sql`  
**Status:** Initial reporting run loaded and independently validated (42/42 checks passed); Power BI reporting implemented
**Scope:** Retrospective customer-churn classification and held-out test evaluation

## 1. Executive Summary

The project integrates the finalized Random Forest classification experiment with SQL Server reporting tables. The persisted records connect a frozen model run, **held-out test predictions**, **training-only permutation feature importance**, and **training-only contract-level churn statistics**.

The SQL reporting integration for `telco-churn-rf-retrospective-v1` was successfully loaded and validated. All **42 SQL checks passed**, and all eight stored evaluation metrics matched their values recomputed from the persisted customer-level test records **to the ten decimal places displayed**. A subsequent invocation of the loader returned `ALREADY_LOADED` rather than inserting duplicate records.

The reporting dataset demonstrates a reproducible **historical classification and analytics workflow**. It is **not** a validated future-churn forecasting system or a set of prospectively scored customers.

## 2. Source Data and Model Run

The source modeling table is `ml.ChurnModelingDataset`, with **6,589 eligible customers**, one row per `customer_id`. Its relevant physical metadata was verified directly in SQL Server:

| Source item | Verified definition or count |
|---|---|
| Database | `CustomerChurnDB` |
| Modeling table | `ml.ChurnModelingDataset` |
| `customer_id` | `NVARCHAR(20) NOT NULL`, primary key |
| `churn_label` | `TINYINT NOT NULL` |
| Distinct source customers | 6,589 |
| Stayed (`churn_label = 0`) | 4,720 |
| Churned (`churn_label = 1`) | 1,869 |
| Training customers | 5,271 |
| Held-out test customers | 1,318 |

The finalized model was chosen using training-only experiments documented in [`05_model_training_evaluation.md`](05_model_training_evaluation.md). The training procedure, hyperparameter optimization, threshold selection, and held-out test evaluation were completed **before** the SQL reporting load.

| Frozen model attribute | Value |
|---|---|
| Run key | `telco-churn-rf-retrospective-v1` |
| Model run ID in the verified database | `1` (database-assigned; may differ elsewhere) |
| Algorithm | Random Forest |
| Number of trees | 200 |
| Maximum depth | 8 |
| Minimum samples per leaf | 5 |
| Class weight | `None` (stored as SQL `NULL`) |
| Decision threshold | `0.40` |
| Evaluation scope | `Held-Out Test` |
| Source dataset identifier | `ml.ChurnModelingDataset` |

**Important:** The classifier has not been prospectively validated against a time-based, pre-churn feature window. The score is a historical classification score; it should not be marketed as a verified probability of future churn.

## 3. Reporting Schema and Table Grains

The existing `reporting` schema was reused. `13_create_reporting_tables.sql` creates the following tables with primary keys, foreign keys, checks, and uniqueness constraints. The creation script does not modify `stg`, `core`, or `ml` data and can be rerun safely when the tables already exist.

| Table | Grain and business meaning | Primary key | Verified rows |
|---|---|---|---:|
| `reporting.ModelRuns` | One frozen model run, configuration, and held-out metrics | `ModelRunID` | 1 |
| `reporting.ModelTestPredictions` | One **test customer** per model run | (`ModelRunID`, `CustomerID`) | 1,318 |
| `reporting.FeatureImportance` | One **original feature** per model run; importance measured on Training | (`ModelRunID`, `FeatureName`) | 18 |
| `reporting.ContractChurnSummary` | One **contract category** per model run; summary measured on Training | (`ModelRunID`, `ContractType`) | 3 |
| **Total** | Four distinct, differently scoped tables | | **1,340** |

`ModelRunID` is the parent key. The three child tables reference `reporting.ModelRuns` through foreign keys. `RunKey` is unique in `ModelRuns` and identifies a load for idempotency.

The test table's `CustomerID` uses `NVARCHAR(20)`, matching the source field. There is **no foreign key from test predictions to the modeling source table**: this protects historical run records if the source is rebuilt. Instead, the load and the subsequent SQL audit explicitly check the current source membership and label agreement.

### 3.1. Model metadata and final evaluation

`ModelRuns` stores the model settings, training/test population sizes, and eight held-out test metrics, as well as the run's source and evaluation scope. Its `CreatedAtUtc` timestamp records database creation time for the run, **not** the historical source-data snapshot date or a prospective prediction date.

### 3.2. Held-out prediction records

`ModelTestPredictions` stores `CustomerID`, `ActualChurnLabel`, `PredictedChurnLabel`, and `ChurnScore` for the **1,318 test customers only**. `PredictionOutcome` is a SQL computed column, derived from actual and predicted labels as `TN`, `FP`, `FN`, or `TP`.

These are evaluation observations. The remaining training customers were **not** added to this table as unseen predictions. This distinction must remain visible in SQL queries and Power BI labels.

### 3.3. Training-only interpretations

`FeatureImportance` stores 18 original predictors, their ranks, and the mean and standard deviation of the decrease in Average Precision from training-set permutation importance (`AnalysisScope = Training`). The import allows negative importance values, since random permutation can sometimes increase a score.

`ContractChurnSummary` stores customer counts, Churned/Stayed counts, observed churn rate, and share of Training for each contract category (`AnalysisScope = Training`). Its aggregated counts refer to **5,271 training customers**, not the 1,318 test customers or all 6,589 modeled customers.

## 4. Python Load Procedure and Idempotency

The loader is implemented in `src/load_reporting_data.py` and consumes four DataFrames generated in `notebooks/03_model_optimization.ipynb`:

| In-memory DataFrame | Destination |
|---|---|
| `model_audit_summary` | `reporting.ModelRuns` |
| `final_test_customer_results` | `reporting.ModelTestPredictions` |
| `feature_importance_df` | `reporting.FeatureImportance` |
| `contract_churn_summary` | `reporting.ContractChurnSummary` |

The validated execution process is:

1. Run and verify the modeling notebooks using the local SQL Server source and the project Python environment.
2. Run `sql/13_create_reporting_tables.sql` to establish the reporting schema tables.
3. Execute `load_reporting_data(..., dry_run=True)` using the four in-memory DataFrames and the fixed `RunKey`. Confirm the counts and confusion matrix without database writes.
4. Execute `load_reporting_data(..., dry_run=False)` with the **same RunKey and unchanged artifacts**. The loader checks source compatibility, writes within a SQL transaction, and prevents accidental duplicate runs.
5. Execute `sql/14_validate_reporting_data.sql` in SQL Server to independently verify the persisted results.

The initial loader dry run returned `DRY_RUN` with **1 model run, 1,318 test predictions, 18 importance rows, 3 contract rows**, and `TN=794`, `FP=150`, `FN=95`, `TP=279`. The persisted run was later rechecked using the loader, which returned **`ALREADY_LOADED`** with `ModelRunID=1`, establishing that the same payload did not cause a second insertion.

The Python load currently uses DataFrames produced in a notebook session; it is **not a scheduled scoring pipeline**. A standalone, unattended scoring or load service and a separately persisted model artifact have **not** been implemented.

## 5. SQL Validation - 42 of 42 Checks Passed

The read-only script `sql/14_validate_reporting_data.sql` audits the saved run identified by `RunKey`. It recomputes evaluation metrics from the persisted predictions, verifies metadata, source consistency, row counts, scopes, and contract summaries, and raises an error if any validation fails.

| Validation group | Checks performed |
|---|---|
| Metadata | Model, source dataset, population scope, training/test sizes, hyperparameters, threshold |
| Counts | Test predictions, distinct customers, importance features, contract categories |
| Integrity | Valid labels/scores, threshold consistency, customer IDs and source labels |
| Source | Total modeled customers and Stayed/Churned distribution |
| Training | Feature ranks/scope, top feature, contract counts, rates, scope, and shares |
| Confusion | TP, FP, TN, FN and actual class populations |
| Metrics | Accuracy, Precision, Recall, F1, ROC-AUC, AP, Brier Score, and Log Loss |

**Observed final validation:**

| TotalChecks | PassedChecks | FailedChecks |
|---:|---:|---:|
| **42** | **42** | **0** |

The numerical comparisons are performed within a defined tolerance to account for decimal storage. The displayed stored and recomputed metrics agreed to **10 decimal places**; this is not a claim of infinite mathematical precision.

### 5.1. Confusion matrix reconciled to persisted rows

| Outcome | Customers | Meaning |
|---|---:|---|
| TN | 794 | Stayed correctly classified |
| FP | 150 | Stayed classified as Churned |
| FN | 95 | Churned classified as Stayed |
| TP | 279 | Churned correctly classified |
| **Total** | **1,318** | Held-out test population |

The test class populations reconcile to **944 Stayed** and **374 Churned**.

### 5.2. Final held-out test metrics

| Metric | Stored and SQL-recomputed value (displayed) |
|---|---:|
| Accuracy | 0.8141122914 |
| Precision (Churned) | 0.6503496503 |
| Recall (Churned) | 0.7459893048 |
| F1-score (Churned) | 0.6948941469 |
| ROC-AUC | 0.8777049533 |
| Average Precision | 0.7313305186 |
| Brier Score | 0.1267597594 |
| Log Loss | 0.3938923744 |

ROC-AUC and Average Precision were independently recomputed from the stored, rounded scores with handling for score ties. The differences between the stored and recomputed values were displayed as `0.0000000000` for all eight metrics.

## 6. Verified Training-Only Interpretation

The SQL checks confirmed 18 ranked features, with `contract` in first place, and three contract categories that reconcile to **5,271 training customers** (1,495 Churned; 3,776 Stayed).

| Contract type | Training customers | Churned | Stayed | Historical churn rate |
|---|---:|---:|---:|---:|
| Month-to-Month | 2,538 | 1,318 | 1,220 | 51.93% |
| One Year | 1,222 | 135 | 1,087 | 11.05% |
| Two Year | 1,511 | 42 | 1,469 | 2.78% |
| **Total** | **5,271** | **1,495** | **3,776** | **28.36%** |

The contract differences are observational and do **not** establish causality or guaranteed benefits from changing a customer's contract. Permutation feature importance likewise measures model dependence, not causal influence.

## 7. Reporting Contract for Power BI

The SQL tables support a Power BI model linked by `ModelRunID`. The implemented semantic model preserves the **grain and population** of each table:

- **Model performance page:** Use `ModelRuns` and `ModelTestPredictions` to present the frozen run, evaluation metrics, and confusion matrix. Label all figures **Held-Out Test (n=1,318)**.
- **Model interpretation page:** Use `FeatureImportance`, explicitly labeled **Training-based permutation importance (n=5,271)**.
- **Historical contract analysis:** Use `ContractChurnSummary`, explicitly labeled **Training population (n=5,271)**.
- **General historical customer analysis:** The report uses the validated `ml.ChurnModelingDataset` source for descriptive analysis of the 6,589 eligible historical customers. The four reporting tables **alone** do not contain comprehensive customer service-level descriptive counts for the full eligible population.

**Do not:** treat test-only predictions as predictions for all eligible customers; merge training rates with test metrics into a single unlabeled denominator; interpret 0.40 as a calibrated future-risk probability; or infer that feature associations measure causal retention effects.

### 7.1. Implemented Power BI report

The versioned Power BI Project is stored in `powerbi/Customer_Churn_Retention_Intelligence.pbip`, with separate report and semantic-model definition folders. The four report pages are:

| Page | Purpose | Population |
|---|---|---|
| **01. Customer Overview** | Descriptive churn analysis by contract, internet type, and payment method | Historical eligible customers (n=6,589 before filters) |
| **02. ML Performance** | Test KPIs, confusion matrix, outcome breakdown, score distribution, and test records | Held-out test customers (n=1,318 before filters) |
| **03. Retention Intelligence** | Permutation feature importance and historical training contract patterns | Training customers (n=5,271) |
| **04. Methodology & Definitions** | Glossary, experiment scope, model settings, and limitations | Reference-only |

The report uses single-direction relationships for descriptive segment filters and includes display labels, including **No Internet Service** for missing `internet_type` when `internet_service = 'No'`. A SQL query verified that all **1,344** eligible records with missing `internet_type` had `internet_service = 'No'`. This is a presentation change, not a feature transformation in the trained model.

Interactive filters may change the **displayed segment counts and segment-level test metrics**; they do not alter the fixed model, the 0.40 threshold, or the source test population. Static population context in the report refers to totals **before filtering**. The project was opened in Power BI Desktop and the main dashboard pages and this category-label change were visually checked; this is not a substitute for a full automated DAX regression test.

Customer-level outputs and raw source datasets should not be published as public GitHub artifacts. Public documentation should use aggregate statistics, code, and suitably anonymized or illustrative dashboard screenshots.

## 8. Reproducibility and Release Checklist

- [x] Reporting schema confirmed present in SQL Server.
- [x] `13_create_reporting_tables.sql` executed successfully.
- [x] Source column types and identifier uniqueness verified.
- [x] Four reporting tables created with constraints.
- [x] Python dry run completed without SQL writes.
- [x] Persisted reporting run verified; repeat invocation returned `ALREADY_LOADED`.
- [x] SQL verification returned 1, 1,318, 18, and 3 rows.
- [x] All 42 reporting validations passed; no failures.
- [x] Eight stored evaluation metrics reconciled with SQL calculations.
- [x] Four-page Power BI report built and successfully opened from the project folder.
- [x] Historical Internet Type display categories reconciled with SQL Server (1,344 No Internet Service records).
- [ ] Final review of the Power BI semantic-model connection metadata, reproducibility steps, and repository contents.
- [ ] Commit and publish the reviewed SQL, Python, notebook, documentation, and Power BI source files to GitHub.

## 9. Limitations and Release Status

The pipeline's scope remains **retrospective**. The underlying snapshot does not establish whether every predictor was available before churn; no time-based holdout, prospective scoring, intervention evaluation, model-monitoring service, or live retraining pipeline has been verified. The stored test scores are useful as an **evaluation artifact**, not as a deployed churn-alert feed.

The Power BI semantic model and dashboard are implemented with testing and training-only interpretation explicitly separated. Remaining release work consists of examining PBIP/TMSL connection metadata and notebook outputs for public-repository safety, verifying documentation consistency, and committing the reviewed source files. No changes to the frozen model or the 42 validated SQL checks are required by the reporting presentation updates.
