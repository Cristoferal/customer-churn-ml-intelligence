# Customer Churn Classification - Technical Evaluation Report

**Project:** Customer Churn Prediction and Retention Intelligence System  
**Report type:** Final technical evaluation  
**Status:** Completed retrospective experiment and reporting integration  
**Dataset:** Maven Analytics - Telecom Customer Churn  
**Model run:** `telco-churn-rf-retrospective-v1`  
**Evaluation scope:** Independent, randomly held-out historical test records

> **Scope statement:** This report documents classification of recorded customer outcomes in a historical end-of-quarter snapshot. The experiment has **not** demonstrated prospective churn prediction, a causal retention effect, or deployment-ready individual risk probabilities.

## 1. Objective and analytical question

The project evaluates whether customer characteristics and service attributes can distinguish records labeled **Churned** from records labeled **Stayed**. It connects a validated SQL Server dataset with reproducible scikit-learn experiments and a Power BI reporting layer.

The primary analytical question is: *How well does a supervised classifier distinguish the two historical outcome classes on a reserved test partition?* A secondary question is: *Which original attributes does the selected model rely on, and how do observed churn proportions differ across contract categories?*

The study is **retrospective**. It does not test which intervention would retain a customer, nor does it estimate expected financial return.

## 2. Data provenance and modeling population

The source data was ingested, typed, and validated in SQL Server before assembling `ml.ChurnModelingDataset`. Dataset construction and source-to-target quality checks are documented in `docs/01_staging_validation.md` through `docs/04_ml_dataset_validation.md`.

| Population measure | Count |
|---|---:|
| Original customer records | 7,043 |
| Excluded records with status `Joined` | 454 |
| Eligible customers (`Stayed` or `Churned`) | **6,589** |
| Stayed (`churn_label = 0`) | 4,720 (71.63%) |
| Churned (`churn_label = 1`) | 1,869 (28.37%) |

Each eligible customer appears once in `ml.ChurnModelingDataset`. Its 20 fields comprise a customer identifier, a binary outcome label, and 18 predictors. `customer_id` is retained for traceability but is never an input feature. `customer_status`, `churn_category`, and `churn_reason` were excluded from prediction because they encode or describe the observed outcome.

### 2.1. Feature set

**Numeric (2):** `age`, `number_of_dependents`.

**Categorical (16):** `married`, `phone_service`, `multiple_lines`, `internet_service`, `internet_type`, `online_security`, `online_backup`, `device_protection_plan`, `premium_tech_support`, `streaming_tv`, `streaming_movies`, `streaming_music`, `unlimited_data`, `contract`, `paperless_billing`, `payment_method`.

Missing values in service-dependent categorical columns are handled inside the fitted model pipeline with the explicit `Not Applicable` category, followed by one-hot encoding. This is particularly relevant to customers who do not subscribe to an associated service. The exploratory preparation stage produced 47 encoded columns from the 18 original predictors. Logistic Regression scales numerical variables; Random Forest uses them without standardization.

The Power BI label **No Internet Service**, added for descriptive presentation after verifying 1,344 such source customers in SQL Server, is a display transformation. It does **not** replace an original predictor or change the trained model.

## 3. Experimental design and leakage controls

The dataset was deterministically sorted by customer identifier, then split using `train_test_split(test_size=0.20, random_state=42, stratify=y)`.

| Partition | Stayed | Churned | Total | Role |
|---|---:|---:|---:|---|
| Training | 3,776 | 1,495 | **5,271** | Comparison, fitting, parameter/threshold selection, interpretation |
| Held-out test | 944 | 374 | **1,318** | One final independent evaluation after model freeze |
| Total | 4,720 | 1,869 | **6,589** | Eligible historical population |

Training-only validation used stratified folds. Every cross-validated estimator included its preprocessing inside a scikit-learn `Pipeline`, ensuring that encoding, imputation, and scaling were learned inside the respective training fold rather than from validation records.

Several choices were explored on the training population; nested cross-validation was also used to assess selection procedures with separated inner and outer partitions. No adjustments were made after the final held-out test evaluation. **However, random historical splitting does not eliminate possible temporal information leakage arising from attributes recorded or changed after churn.**

## 4. Model development and selection

### 4.1. Initial comparison

A majority-class `DummyClassifier`, Logistic Regression, and Random Forest established the comparison baseline. The following are mean five-fold training cross-validation scores, **not final test results**.

| Metric | Dummy baseline | Logistic Regression | Random Forest |
|---|---:|---:|---:|
| Accuracy | 0.7164 | 0.8196 | 0.8234 |
| Precision - Churned | 0.0000 | 0.6764 | 0.7182 |
| Recall - Churned | 0.0000 | 0.6977 | 0.6214 |
| F1-score - Churned | 0.0000 | 0.6866 | 0.6657 |
| ROC-AUC | 0.5000 | 0.8760 | 0.8809 |
| Average Precision (AP) | 0.2836 | 0.7163 | 0.7383 |

The baseline predicted only Stayed and consequently had zero recall for Churned. Its 71.64% accuracy illustrates the limitations of accuracy as the sole evaluation criterion in an imbalanced setting.

### 4.2. Parameter and threshold selection

The principal hyperparameter-search objective was **Average Precision**, a summary of the precision-recall ranking curve. F1 was used to select a classification threshold from training-only predictions. A complete nested comparison incorporating parameter and threshold selection used three outer folds, three hyperparameter-search folds, and two threshold-tuning folds. Selected mean outer-fold results were:

| Metric | Logistic Regression | Random Forest |
|---|---:|---:|
| Average Precision | 0.7091 | **0.7331** |
| ROC-AUC | 0.8724 | **0.8823** |
| F1-score | 0.6798 | **0.6812** |
| Recall | 0.7866 | **0.7894** |
| Brier score (lower is better) | 0.1349 | **0.1319** |

The Random Forest showed better mean ranking metrics and similar threshold-tuned classification metrics. Differences in F1 and recall were small; these three outer folds do **not** justify a formal claim of statistical superiority.

The selection procedure was rerun on the complete training population. The finalized configuration was frozen before held-out testing:

| Frozen parameter | Value |
|---|---|
| Classifier | `RandomForestClassifier` |
| Number of trees | `200` |
| Maximum depth | `8` |
| Minimum samples per leaf | `5` |
| Class weight | `None` |
| Random seed | `42` |
| Decision threshold | **`0.40`** |
| Additional post-hoc calibration | None |
| Internal hyperparameter-selection AP | 0.7328 (training-only) |
| Internal threshold-selection F1 | 0.6888 (training-only) |

The 0.40 threshold is applied to the Churned-class model score. It is a decision boundary for this experiment, **not** a validated probability that a customer will churn in a future period.

## 5. Final held-out test results

The frozen model and threshold were assessed once on the reserved **1,318** test records. Values below are rounded from the independently checked reporting data.

| Metric | Value | Reading |
|---|---:|---|
| Accuracy | **81.41%** | Share of test labels correctly classified |
| Precision - Churned | **65.03%** | Share of predicted Churned records actually labeled Churned |
| Recall - Churned | **74.60%** | Share of actual Churned records the model identified |
| F1-score - Churned | **69.49%** | Harmonic mean of Precision and Recall |
| ROC-AUC | **0.8777** | Ability to rank historical Churned ahead of Stayed records |
| Average Precision (AP) | **0.7313** | Precision-recall ranking summary |
| Brier score | **0.1268** | Mean squared error of classification scores against binary labels; lower is better |
| Log loss | **0.3939** | Probabilistic classification loss; lower is better |

**Terminology:** Average Precision (AP) is explicitly reported rather than describing it generically as an interchangeable numerical version of every possible precision-recall AUC calculation.

### 5.1. Confusion matrix

Rows represent recorded outcomes; columns represent the frozen model's classifications at the 0.40 threshold.

| Actual outcome \ Predicted outcome | Stayed (0) | Churned (1) | Total |
|---|---:|---:|---:|
| Stayed (0) | **794 - True Negatives** | **150 - False Positives** | 944 |
| Churned (1) | **95 - False Negatives** | **279 - True Positives** | 374 |
| **Total** | **889** | **429** | **1,318** |

**Interpretation:** Of 374 actually Churned test records, 279 were identified and 95 were missed. Among 429 records flagged Churned, 279 were correct and 150 were false alarms. These figures describe **historical classification errors**; they are not counts of customers prospectively saved or lost by any intervention.

### 5.2. Evaluation integrity

The independent SQL audit recomputed Accuracy, Precision, Recall, F1, ROC-AUC, AP, Brier score, and log loss from the stored test predictions. Stored and recomputed values matched to the **ten decimal places displayed**, subject to defined decimal tolerances and tie handling. The model was not retuned on the held-out results.

## 6. Model interpretation - training-only feature importance

Permutation importance was calculated using the final fitted model on the **5,271 training records**, with five permutations per original feature. The metric is the mean *decrease in Average Precision* when that feature's values are shuffled.

| Rank | Feature | Mean decrease in AP |
|---|---|---:|
| 1 | `contract` | **0.2834** |
| 2 | `online_security` | 0.0458 |
| 3 | `age` | 0.0421 |
| 4 | `number_of_dependents` | 0.0385 |
| 5 | `premium_tech_support` | 0.0381 |
| 6 | `payment_method` | 0.0310 |
| 7 | `internet_type` | 0.0198 |
| 8 | `online_backup` | 0.0195 |
| 9 | `device_protection_plan` | 0.0129 |
| 10 | `streaming_music` | 0.0120 |

All 18 original features are ranked in the persisted reporting table. `contract` generated the largest decrease in training AP when shuffled, indicating substantial reliance by this fitted classifier. **The 0.2834 decrease is an absolute change in AP, not a 28.34% churn contribution, an effect size, or causal evidence.** Correlated service characteristics and the training-only evaluation limit interpretation.

## 7. Historical contract analysis - training-only

The descriptive contract comparison covers **5,271 training customers**, not the held-out test partition or the entire eligible population.

| Contract type | Customers | Stayed | Churned | Observed churn rate | Training share |
|---|---:|---:|---:|---:|---:|
| Month-to-Month | 2,538 | 1,220 | 1,318 | **51.93%** | 48.15% |
| One Year | 1,222 | 1,087 | 135 | **11.05%** | 23.18% |
| Two Year | 1,511 | 1,469 | 42 | **2.78%** | 28.67% |
| **Total** | **5,271** | **3,776** | **1,495** | **28.36%** | **100.00%** |

Month-to-Month records accounted for 1,318 of 1,495 Churned training customers (approximately 88.16%). The observed differences are sizeable, but **cannot establish that changing a customer's contract would prevent churn**. The point in time at which `contract` was recorded remains an important unresolved issue.

## 8. SQL Server integration and verification

Model artifacts were exported from the notebook session using `src/load_reporting_data.py` into the reporting schema. The load is transaction-based and guards against duplication by a stable `RunKey`. A repeated execution reported `ALREADY_LOADED`; this is not a scheduled or autonomous inference system.

| SQL table | Grain | Verified rows | Data scope |
|---|---|---:|---|
| `reporting.ModelRuns` | One frozen experiment | 1 | Final model metadata and test metrics |
| `reporting.ModelTestPredictions` | One customer per model run | 1,318 | Held-out test **only** |
| `reporting.FeatureImportance` | One original predictor per model run | 18 | Training-only interpretation |
| `reporting.ContractChurnSummary` | One contract category per model run | 3 | Training-only historical statistics |

The read-only `sql/14_validate_reporting_data.sql` audit reported **42 passed, 0 failed**. It covered model metadata, source populations, feature ranks, contract aggregation, test-label consistency, threshold logic, confusion-matrix reconciliation, and all eight evaluation metrics.

The project **does not** currently implement a scheduled data feed, deployed scoring API, registered serialized model artifact, monitoring service, or customer-facing retention intervention.

## 9. Power BI - presentation and population scopes

The editable project is `powerbi/Customer_Churn_Retention_Intelligence.pbip`. Its four pages are organized to prevent accidental mixing of historical records, held-out evaluation, and training-derived interpretation:

| Page | Content | Population / scope |
|---|---|---|
| `01. Customer Overview` | Historical status KPIs, churn by contract, internet type and payment method, segment matrix | 6,589 eligible records before filters |
| `02. ML Performance` | Test KPIs, confusion matrix, prediction outcomes, score bands and per-record test details | 1,318 held-out test records before filters |
| `03. Retention Intelligence` | Permutation feature importance, contract rates, customer composition and training summary | 5,271 training records |
| `04. Methodology & Definitions` | Glossary, experiment scope, model configuration and limitations | Reference material |

Interactive segment filters can change the displayed counts and **segment-specific evaluation metrics**. Fixed model metadata and the 0.40 threshold do not change. The Power BI `No Internet Service` category is a verified presentation label for null `internet_type` records with `internet_service = 'No'`; it does not alter the ML inputs.

## 10. Limitations and responsible interpretation

1. **Historical snapshot:** The source does not provide a validated observation window for predicting future cancellations; no prospective performance claim is supported.
2. **Potential post-outcome information:** Attributes such as contract could have been recorded or updated after a customer's churn event. Excluding explicit outcome columns reduces direct leakage but does not resolve this temporal risk.
3. **Random holdout:** Results indicate generalization to a random historical subset under similar data conditions, not performance in a future cohort or under drift.
4. **Model-selection uncertainty:** Comparisons and exploration on the training population can bias choices. Nested evaluation helps, but the selection process is still bounded by sample size and design.
5. **Score calibration:** No independent prospective calibration has been demonstrated. Training diagnostics alone cannot validate future-risk probability semantics.
6. **No causal evidence:** Contract differences and permutation importance do not demonstrate that any particular retention action changes outcomes.
7. **No intervention or economic evaluation:** Business costs, offer budgets, campaign impact, uplift, and realized ROI have not been measured.
8. **Scope and coverage:** `Joined` records are excluded, and customer-level test scores exist only for the held-out population. Results should not be represented as scores for all customers or a live customer risk list.

## 11. Reproducibility and supporting artifacts

The intended local reproduction sequence is:

1. Populate and validate SQL Server source and modeling layers using the ordered scripts in `sql/`, particularly `11_build_ml_dataset.sql` and `12_validate_ml_dataset.sql`.
2. Run `notebooks/02_ml_data_preparation.ipynb` and `notebooks/03_model_optimization.ipynb` from clean kernels, with project dependencies in `requirements.txt`.
3. Confirm the frozen model configuration, the fixed 5,271/1,318 split, and the eight held-out test metrics.
4. Run `sql/13_create_reporting_tables.sql`; load the four reporting artifacts via `src/load_reporting_data.py` using a consistent `RunKey`.
5. Run `sql/14_validate_reporting_data.sql` and verify **42/42** checks passed.
6. Open `powerbi/Customer_Churn_Retention_Intelligence.pbip` in a compatible Power BI Desktop installation using a local SQL Server connection, and verify the four page scopes.

**Publication boundary:** This repository is intended to contain source code, aggregate findings, documentation, and versionable report definitions-not raw customer-level CSVs, personal credentials, Power BI caches, or database exports. The report is not proof of a fully environment-independent reproduction; local SQL Server setup and data access are required.

### Internal project references

- [`docs/05_model_training_evaluation.md`](../docs/05_model_training_evaluation.md) - model comparisons, tuning, nested evaluation, and test-freeze protocol.
- [`docs/06_reporting_integration.md`](../docs/06_reporting_integration.md) - SQL persistence, loader behavior, table grains, and audit outcomes.
- [`docs/04_ml_dataset_validation.md`](../docs/04_ml_dataset_validation.md) - validated feature selection and modeling source.
- [`notebooks/03_model_optimization.ipynb`](../notebooks/03_model_optimization.ipynb) - experiment notebook.
- [`sql/14_validate_reporting_data.sql`](../sql/14_validate_reporting_data.sql) - final SQL cross-checks.

## 12. Technical conclusion

The implemented system demonstrates an auditable, end-to-end **retrospective churn classification** workflow. The frozen Random Forest attained **81.41% accuracy, 74.60% recall, 69.49% F1, 0.8777 ROC-AUC, and 0.7313 AP** on the held-out historical test partition. SQL validations reconciled the persisted evaluation, and Power BI presents the distinct data scopes in four pages.

The defensible conclusion is that the selected model distinguishes recorded historical outcomes reasonably well within this dataset and protocol. **Predicting churn before it happens, quantifying intervention value, and deploying reliable production alerts require additional time-indexed data and prospective validation.**
