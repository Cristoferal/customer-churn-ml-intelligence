# Customer Churn Prediction and Retention Intelligence System

An end-to-end Data Science and Machine Learning project integrating SQL Server, Python, and Power BI to analyze telecommunications customer churn and support data-driven customer retention strategies.

## 1. Project Overview

Customer churn represents a major challenge for telecommunications companies, directly affecting revenue, customer lifetime value, and retention costs.

This project develops a reproducible analytical workflow that combines data engineering, exploratory data analysis, retrospective classification experiments, and business intelligence.

The long-term goal is to support customer retention decisions through interpretable analysis. The current dataset does not support a validated claim of forecasting future customer churn.

## 2. Project Objectives

- Build a reproducible data engineering pipeline.
- Validate source data integrity and consistency.
- Analyze customer characteristics and observed churn patterns.
- Define a documented modeling population and feature policy.
- Develop and evaluate machine learning classification models.
- Identify factors associated with customer churn.
- Design a Power BI retention intelligence dashboard.
- Document methodology, limitations, and findings.

## 3. Technology Stack

| Technology | Purpose |
|---|---|
| SQL Server 2019 | Data storage, transformation, and validation |
| Python 3.14 | Data ingestion, analysis, and planned modeling |
| Pandas/NumPy | Data analysis |
| Scikit-learn | Model preprocessing, training, and evaluation (planned) |
| Matplotlib/Seaborn | Data visualization |
| Power BI | Retention intelligence dashboard (planned) |
| Git/GitHub | Version control and documentation |

## 4. Dataset

**Source:** Maven Analytics - Telecom Customer Churn

The source data contains:

- 7,043 customer records with 38 attributes.
- 1,671 ZIP code population reference records.
- 40 data dictionary entries.

Original customer status distribution:

| Status | Customers |
|---|---:|
| Stayed | 4,720 |
| Churned | 1,869 |
| Joined | 454 |

**Initial modeling population:** 6,589 customers with `Stayed` (label `0`) or `Churned` (label `1`) status; the 454 `Joined` customers are excluded for the initial binary classification experiment. This is a documented experimental choice, not a universal rule for churn modeling.

The original CSV (Comma-Separated Values) files are not included in this repository and must be downloaded separately from Maven Analytics.

## 5. Project Architecture

```text
Maven Analytics CSV files
          |
          v
Python ingestion and source validation
          |
          v
SQL Server - stg (raw staging)
          |
          v
SQL Server - core (typed, validated data)
          |
          v
Target profiling and feature audit
          |
          v
SQL Server - ml.ChurnModelingDataset
(6,589 records; 18 candidate features + ID + target)
          |
          v
Python preprocessing and model evaluation [planned]
          |
          v
Reporting layer and Power BI dashboard [planned]
```

The staging, typed core, and initial ML dataset layers have been created and validated. Model training and reporting are not yet implemented.

## 6. Project Structure

- `data/` - Local source and processed datasets (excluded from Git).
- `docs/` - Technical documentation and validation reports.
- `notebooks/` - Exploratory analysis and future model experiments.
- `powerbi/` - Power BI dashboard assets (planned).
- `reports/` - Analytical reports and findings (planned).
- `sql/` - Database setup, data profiling, transformation, and validation scripts.
- `src/` - Python ingestion, validation, and future ML code.
- `requirements.txt` - Python environment dependencies.

## 7. Completed Work

### Staging Data Engineering

- Created `CustomerChurnDB` and the `stg`, `core`, `ml`, and `reporting` schemas.
- Loaded three Maven Analytics CSV datasets into staging using Python.
- Verified identifiers, status categories, ZIP code relationships, and structural missing values.
- Compared complete CSV records against staging records.

**Result:** All three staging datasets passed the implemented source-to-staging validation checks.

### Exploratory Data Analysis

- Inspected the dataset and official data dictionary.
- Investigated missing values and class distribution.
- Identified direct outcome leakage and temporal availability concerns.

### Core Data Preparation and Validation

- Profiled 14 numeric customer fields, five integer fields (including ZIP population), and ten decimal fields.
- Investigated 120 records with negative monthly charges and retained the original values pending a verified business explanation.
- Created and loaded `core.CustomerChurn` (7,043 rows; 38 columns) and `core.ZipCodePopulation` (1,671 rows; 2 columns).
- Detected zero differences in the implemented bidirectional staging-to-core comparisons.
- Preserved expected structural missing values and source status categories.

**Result:** The typed core layer was built and validated against staging.

### Target Definition and Feature Audit

- Proposed a binary retrospective classification task: `Stayed = 0`, `Churned = 1`.
- Validated 6,589 eligible customers with unique identifiers and valid labels.
- Examined observed churn rates by contract type: Month-to-Month 51.69%, One Year 10.88%, and Two Year 2.58% within the eligible sample. These are descriptive associations, not causal effects.
- Audited all 38 customer fields for role, missingness, cardinality, and information availability.
- Excluded customer identifier as a predictor, as well as direct post-outcome variables `churn_reason` and `churn_category`.
- Withheld cumulative financial and other temporally ambiguous fields from the initial restricted feature set.

### Initial Machine Learning Dataset

- Created `ml.ChurnModelingDataset` with **6,589 records and 20 columns**: 18 candidate features, `customer_id` for traceability, and `churn_label` as the target.
- Verified 4,720 `Stayed` (label `0`) and 1,869 `Churned` (label `1`) records.
- Confirmed zero invalid or missing labels, zero differences in the implemented bidirectional core-to-ML comparisons, and zero excluded columns detected.
- Preserved structural missingness: 1,344 missing `internet_type` values and 644 missing `multiple_lines` values; no service-availability inconsistencies were detected in the implemented checks.

**Result:** The initial ML dataset is assembled and validated for **retrospective experimentation**. It has not yet been preprocessed, split into training/test sets, or used to train a model.

## 8. Machine Learning Methodology

The next modeling steps are:

1. Define the retrospective evaluation protocol and retain a held-out test set (records reserved for evaluating the trained model).
2. Separate identifiers, candidate features, and the target.
3. Fit preprocessing transformations (such as missing-value handling and category encoding) using training data only.
4. Establish simple baseline classifiers (reference models used to judge whether more complex approaches add value).
5. Train and compare selected machine learning algorithms.
6. Evaluate precision (how many predicted churn cases were correct), recall (how many actual churn cases were detected), F1-score (the harmonic mean balancing precision and recall), ROC-AUC (Receiver Operating Characteristic - Area Under the Curve; how well scores distinguish churned from stayed customers across decision thresholds), and PR-AUC (Precision-Recall Area Under the Curve; how precision and recall trade off across thresholds), as appropriate.

7. Interpret results and report limitations transparently.

**Evaluation metric glossary**

| Metric | Full name | What it measures |
|---|---|---|
| Precision | Precision (positive predictive value) | Of all customers predicted as churned, the proportion who actually churned. |
| Recall | Recall (sensitivity or true positive rate) | Of all customers who actually churned, the proportion the model detected. |
| F1-score | F1 score (harmonic mean of precision and recall) | A combined score that falls when either precision or recall is low. |
| ROC-AUC | Receiver Operating Characteristic - Area Under the Curve | The model's ability to rank churned customers above stayed customers across decision thresholds. |
| PR-AUC | Precision-Recall Area Under the Curve | Overall precision-versus-recall performance across decision thresholds; useful when focusing on churn detection. |

**AUC** means **Area Under the Curve**: a single number that summarizes the area beneath a plotted performance curve. The interpretation depends on the curve (ROC or Precision-Recall). These metrics will be reported only after models have been trained and evaluated.

**Important limitation:** The source is a historical end-of-quarter customer snapshot, and no date/time columns are available in the typed customer table. Selected service and commercial attributes may have changed during the outcome period. Excluding direct post-outcome fields does **not** prove the remaining features were available before churn.

Therefore, model performance must be reported as **retrospective classification**, not validated prospective churn prediction. A future forecasting claim would require appropriately timestamped historical features and temporal evaluation.

## 9. Reproducibility

The project was developed on Windows using Python 3.14, SQL Server 2019, and ODBC Driver 17 for SQL Server.

To reproduce the implemented data pipeline in a fresh environment:

1. Clone the repository and create a Python virtual environment.
2. Install dependencies from `requirements.txt`.
3. Download the Maven Analytics source CSV files and place them in `data/raw/`.
4. Configure a local SQL Server instance and Windows Authentication.
5. Run `sql/01_create_database.sql`, `sql/02_create_schemas.sql`, and `sql/03_create_staging_tables.sql` in order.
6. Run `python src/load_staging_data.py`.
7. Run `sql/04_validate_staging_data.sql` and `python src/validate_staging_data.py`.
8. Run `sql/05_profile_numeric_fields.sql` to audit numeric types and exceptions.
9. Run `sql/06_create_core_tables.sql`.
10. Run `sql/07_load_core_data.sql` **once**, with empty core target tables.
11. Run `sql/08_validate_core_data.sql`.
12. Run `sql/09_profile_ml_target.sql` and `sql/10_audit_ml_features.sql`.
13. Run `sql/11_build_ml_dataset.sql` **once**, with an empty/nonexistent ML target table as required by the script.
14. Run `sql/12_validate_ml_dataset.sql`.

The Python ingestion scripts currently use a local SQL Server connection with Windows Authentication; adjust the connection configuration for your environment. Loading scripts intentionally reject duplicate loads. Do not clear tables merely to rerun read-only validation queries.

## 10. Technical Documentation

- [Staging Data Validation Report](docs/01_staging_validation.md)
- [Core Data Layer Validation Report](docs/02_core_data_validation.md)
- [Machine Learning Feature Audit](docs/03_ml_feature_audit.md)
- [ML Dataset Validation Report](docs/04_ml_dataset_validation.md)

## 11. Project Status

**Current stage:** Data Preparation & Feature Engineering — initial ML dataset completed and validated.

**Completed:** Staging ingestion, typed core data, target profiling, feature audit, and initial restricted ML dataset construction with cross-layer validation.

**Next:** Python-based data preparation, train/test split (separating training data from unseen evaluation data), leakage-aware preprocessing, baseline classifiers, and retrospective evaluation.

Model results and the Power BI dashboard will be added as development progresses.

## 12. Author

**Cristoferal**

Business Intelligence professional with a background in Computer Engineering and a growing focus on Data Science, Machine Learning, and Predictive Analytics.

This project reflects an interest in developing end-to-end analytical solutions that combine data engineering, machine learning, and business intelligence to address real-world business challenges.
