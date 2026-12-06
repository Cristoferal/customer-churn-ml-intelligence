# Customer Churn Prediction and Retention Intelligence System

An end-to-end **retrospective** customer churn classification and business intelligence project using SQL Server, Python, scikit-learn, and Power BI.

> **Project status:** Data engineering, ML evaluation, and SQL reporting integration are complete and validated. Power BI development is the next phase. The model is **not** a prospectively validated churn forecasting system.

## Project overview

This portfolio project demonstrates an auditable analytical workflow: validated source ingestion, feature assessment, stratified model evaluation, threshold optimization, data-quality controls, and reporting-ready SQL tables. The historical data comes from the **Maven Analytics Telecom Customer Churn** dataset. Customer-level data and local credentials are not included in the repository.

## Source dataset and modeling scope

| Population | Rows | Notes |
|---|---:|---|
| Original telecom customers | 7,043 | Stayed 4,720; Churned 1,869; Joined 454 |
| Modeling population | 6,589 | Stayed and Churned only |
| Training | 5,271 | Hyperparameter and threshold selection, interpretation |
| Held-out Testing | 1,318 | One final independent retrospective classification evaluation |

The modeling dataset contains **18 original predictors** plus a binary churn label and customer identifier. The model was not trained to predict a future time window; the data is an end-of-quarter snapshot and feature availability before churn is not independently established.

## Architecture

```text
Maven Analytics CSV data (local only)
             |
             v
   Python ingestion and QA
             |
             v
   SQL Server: stg -> core -> ml
             |
             v
   Python: EDA and ML experiments
             |
             v
    Frozen Random Forest evaluation
             |
             v
   Python reporting payload validation
             |
             v
 SQL Server: reporting (4 related tables)
             |
             v
 Power BI: semantic model and dashboard (next phase)
```

## Model evaluation

DummyClassifier, Logistic Regression, and Random Forest were compared with stratified cross-validation. Hyperparameters were selected with grid search; decision thresholds were tuned with training-only cross-validation. Nested cross-validation was used to assess the selection procedure. Random Forest was chosen **before** the final held-out evaluation.

**Final model:** Random Forest, 200 trees, `max_depth=8`, `min_samples_leaf=5`, `class_weight=None`, decision threshold **0.40**. No additional probability recalibration was applied.

| Held-out test metric | Value |
|---|---:|
| Accuracy | 0.8141 |
| Precision | 0.6503 |
| Recall | 0.7460 |
| F1-score | 0.6949 |
| ROC-AUC | 0.8777 |
| Average Precision | 0.7313 |
| Brier Score | 0.1268 |
| Log Loss | 0.3939 |

Confusion matrix: **TN 794, FP 150, FN 95, TP 279** (1,318 test records). These are historical **test-set** results, not production alerts or scores for every customer.

### Interpretation limits

Training permutation importance ranked `contract` first (mean Average Precision decrease **0.2834**). In the **training population only**, observed churn rates were **51.93%** (Month-to-Month), **11.05%** (One Year), and **2.78%** (Two Year). These are historical associations and measures of model reliance, **not causal effects** or evidence of successful retention interventions.

## SQL Reporting integration

`reporting.ModelRuns` identifies the frozen run and test metrics; three tables refer to it through `ModelRunID`:

| Table | Records | Scope |
|---|---:|---|
| `reporting.ModelRuns` | 1 | Frozen model and held-out test metrics |
| `reporting.ModelTestPredictions` | 1,318 | Held-out Testing only |
| `reporting.FeatureImportance` | 18 | Training-only permutation importance |
| `reporting.ContractChurnSummary` | 3 | Training-only historical category summaries |

The loader is transactional, validates source IDs and labels, and treats the `RunKey` as immutable: repeating the same payload returns `ALREADY_LOADED` without duplicates. `sql/14_validate_reporting_data.sql` recomputes the saved results and passed **42 of 42 checks** with zero failures. It verified all eight stored performance metrics to the displayed ten-decimal precision.

## Reproduce the project locally

**Requirements:** Python (project developed with 3.14), SQL Server 2019, ODBC Driver 17, an appropriate SQLAlchemy/pyodbc environment, and the packages specified in `requirements.txt`. A working local SQL Server connection is required; adapt the notebook's local connection settings to your own environment without publishing secrets.

1. Clone the repository, prepare a virtual environment, and install `requirements.txt`.
2. Obtain the Maven Analytics data separately and place the source files in the Git-ignored `data/raw/` directory.
3. Follow the numbered SQL scripts from `sql/01_create_database.sql` through `sql/12_validate_ml_dataset.sql`, including ingestion through `src/load_staging_data.py` and staging QA with `src/validate_staging_data.py` at the appropriate stages.
4. Review `notebooks/00_environment_test.ipynb`, `01_exploratory_data_analysis.ipynb`, and run `02_ml_data_preparation.ipynb`, then `03_model_optimization.ipynb` from a clean kernel.
5. Run `sql/13_create_reporting_tables.sql`. The final notebook has a reporting section that automatically validates its in-memory payload with `dry_run=True` and **never writes on Restart → Run All**.
6. For a **deliberate** initial SQL import, explicitly enable the gated load in Section 14 of `03_model_optimization.ipynb`, execute it, and immediately reset the flag to `False`. The initial historical run has already been loaded in the project development environment; reloading it is unnecessary.
7. Run `sql/14_validate_reporting_data.sql` and verify **42/42 checks**. Do not include database files or customer-level exports in Git.

The reporting loader consumes in-memory notebook DataFrames; model serialization, scheduled scoring, prospective validation, and production deployment have **not** been implemented.

## Repository structure

```text
data/       Local source files (excluded from Git)
docs/       Data engineering, ML and reporting documentation
notebooks/  EDA, modeling, and guarded SQL reporting integration
powerbi/    Power BI deliverables (next phase)
reports/    Future aggregate reporting artifacts
sql/        Schema creation, transformation and QA scripts
src/        Ingestion, validation and reporting loader scripts
```

## Technical documentation

- [Staging data validation](docs/01_staging_validation.md)
- [Core data validation](docs/02_core_data_validation.md)
- [ML feature audit](docs/03_ml_feature_audit.md)
- [ML dataset validation](docs/04_ml_dataset_validation.md)
- [Model training and evaluation](docs/05_model_training_evaluation.md)
- [SQL reporting integration](docs/06_reporting_integration.md)

## Next phase: Power BI

Build a Power BI semantic model with **explicit population scopes**: held-out Testing for classifier quality, Training for feature importance and contract analysis, and appropriately labeled full-population historical descriptives if a separate source model is added. The reporting tables alone do not contain predictions for all 6,589 modeled customers.

## Author

**Cristoferal** — Business Intelligence professional building expertise in Data Science and Machine Learning.
