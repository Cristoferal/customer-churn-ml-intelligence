# Customer Churn Prediction and Retention Intelligence System

An end-to-end **retrospective** customer churn classification and business intelligence project using SQL Server, Python, scikit-learn, and Power BI.

> **Project status:** Data engineering, ML evaluation, SQL reporting integration, and the four-page Power BI dashboard have been completed. The model is **not** a prospectively validated churn forecasting system.

## Project overview

This portfolio project demonstrates an auditable analytical workflow: validated source ingestion, feature assessment, stratified model evaluation, threshold optimization, data-quality controls, SQL reporting tables, and an interactive Power BI dashboard. The historical data comes from the **Maven Analytics Telecom Customer Churn** dataset. Raw customer-level data, local credentials, and cache files must remain outside the public repository; the model and report definitions should be audited before publication.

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
 Power BI: semantic model and four-page report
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

## Power BI dashboard

The editable Power BI Project (`.pbip`) is stored under [`powerbi/`](powerbi/). Its PBIR report definitions and semantic model are versionable source files; the dashboard connects to the local SQL Server dataset and reporting layer rather than embedding public customer-level exports.

| Report page | Population / purpose | Main content |
|---|---|---|
| **01. Customer Overview** | All 6,589 eligible historical Stayed/Churned customers | Historical churn KPIs, segment filters, contract/internet/payment breakdowns, and customer mix |
| **02. ML Performance** | 1,318 held-out test customers, before filters | Accuracy, Precision, Recall, F1, confusion matrix, predicted outcomes, score bands, and test-record detail |
| **03. Retention Intelligence** | 5,271 training customers | Training-set permutation importance and descriptive churn rates by contract type |
| **04. Methodology & Definitions** | Methodological reference | Data-scope definitions, model settings, terminology, and limitations |

### Dashboard screenshots

The following screenshots show the four report pages with the full, unfiltered populations where applicable. The editable and interactive report is available in the [`powerbi/`](powerbi/) directory.

#### 01. Customer Overview

Historical customer counts, churn rates, and segmentation by contract, internet type, and payment method.

![Power BI — Customer Overview](reports/Figures/01_customer_overview.PNG)

#### 02. ML Performance

Held-out test performance, confusion matrix, classification outcomes, churn-score distribution, and customer-level evaluation details.

![Power BI — ML Performance](reports/Figures/02_ml_performance.PNG)

#### 03. Retention Intelligence

Training-only feature importance and historical contract churn patterns. These associations are not evidence of causal retention effects.

![Power BI — Retention Intelligence](reports/Figures/03_retention_intelligence.PNG)

#### 04. Methodology & Definitions

Model scope, evaluation terminology, experimental configuration, and limitations of retrospective classification.

![Power BI — Methodology and Definitions](reports/Figures/04_methodology_definitions.PNG)

The report uses `ml.ChurnModelingDataset` for historical descriptive analysis and the four `reporting` tables for the frozen model run, held-out evaluation, and training-only interpretations. The Power BI semantic model also includes presentation-oriented labels, such as **No Internet Service** for records with no internet service (1,344 source customers, verified in SQL Server). This label does **not** change the 18 model predictors or retrain the classifier.

The interactive slicers on pages 01 and 02 filter the displayed customer populations. Segment-level test metrics therefore describe **filtered subsets of the original holdout**, not a new independent evaluation or a new model. The overall population labels refer to totals **before filters**. No prospective scoring, model deployment, or live intervention system is implemented.

### Open the report locally

1. Prepare the local SQL Server database using the reproducibility steps below, including the validated `ml` and `reporting` schemas.
2. Open `powerbi/Customer_Churn_Retention_Intelligence.pbip` in a compatible Power BI Desktop version.
3. Configure the Power Query SQL Server connections for your own local environment, if required, and refresh the data.
4. Confirm the four pages and their expected full-population counts: **6,589** eligible historical customers, **1,318** held-out test records, **18** features, and **5,271** training customers in contract analysis.

The PBIP source is provided for local reproduction. Personal connection settings, database contents, Power BI caches, and binary backups are intentionally excluded from version control.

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
powerbi/    Editable PBIP/PBIR dashboard and semantic model
reports/    Technical and executive reports; dashboard screenshots in Figures/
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

## Final reports

- [Technical model evaluation report](reports/model_evaluation_report.md)
- [Executive summary](reports/executive_summary.md)

## Project status and release checks

The Power BI dashboard is implemented and has been opened and reviewed in Power BI Desktop. The reporting tables alone do not contain predictions for all 6,589 modeled customers: customer-level **model scores** are stored only for the 1,318 held-out test records, while the historical overview uses a separate modeling-source table.

Before a public release, verify the saved PBIP/PBIR/TMSL definitions for environment-specific connection metadata, confirm the repository ignore rules, and review notebook outputs for customer-level or local-machine details. These are release checks, not additional model training. The project remains a **retrospective analytics demonstration**, not a live churn-risk or retention-decision system.

## Author

**Cristoferal** — Business Intelligence professional building expertise in Data Science and Machine Learning.
