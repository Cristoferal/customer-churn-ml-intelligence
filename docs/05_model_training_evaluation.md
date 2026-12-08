# Model Training, Optimization, and Evaluation

**Project:** Customer Churn Prediction and Retention Intelligence System  
**Document:** `docs/05_model_training_evaluation.md`  
**Implementation:** `notebooks/02_ml_data_preparation.ipynb` and `notebooks/03_model_optimization.ipynb`  
**Evaluation status:** Final held-out test evaluation completed; model selection frozen  
**Scope:** Retrospective binary classification of historical customer records

## 1. Executive Summary

This study compares baseline and supervised classification approaches for identifying customers labeled **Churned** versus **Stayed** in a historical telecommunications dataset. After training-only cross-validation, hyperparameter searches, decision-threshold optimization, and a nested evaluation of the full selection procedure, **Random Forest** was selected as the final classifier.

The selected model uses **200 trees**, `max_depth=8`, `min_samples_leaf=5`, `class_weight=None`, and a **0.40 decision threshold**. On the reserved **1,318-customer held-out test set**, it achieved:

| Metric | Held-out test result |
|---|---:|
| Accuracy | 0.8141 |
| Precision — Churned | 0.6503 |
| Recall — Churned | 0.7460 |
| F1-score — Churned | 0.6949 |
| ROC-AUC | 0.8777 |
| Average Precision (AP) | 0.7313 |
| Brier score | 0.1268 |
| Log loss | 0.3939 |

**Critical limitation:** The source is an end-of-quarter snapshot rather than a time-indexed feature history. These results support **retrospective classification**, not a validated forecast of future customer churn. Feature availability before the churn event has not been established.

## 2. Dataset and Prediction Target

The modeling data originates from the validated SQL Server table `ml.ChurnModelingDataset`, constructed and checked by `sql/11_build_ml_dataset.sql` and `sql/12_validate_ml_dataset.sql`. The preceding data-quality and feature-selection decisions are documented in `docs/01_staging_validation.md` through `docs/04_ml_dataset_validation.md`.

| Dataset characteristic | Value |
|---|---:|
| Eligible customers | 6,589 |
| Raw modeling columns | 20 |
| Original predictors | 18 |
| Stayed (`churn_label=0`) | 4,720 |
| Churned (`churn_label=1`) | 1,869 |
| Held-out test proportion | 20% |
| Training customers | 5,271 |
| Held-out test customers | 1,318 |

Customers with the historical status **Joined** were excluded from the binary target population. `customer_id` is retained for record tracing but excluded from model predictors. `customer_status`, `churn_category`, and `churn_reason` are not used as predictors because they reveal or directly describe the recorded outcome.

### Predictor inventory

**Numeric (2):** `age`, `number_of_dependents`.

**Categorical (16):** `married`, `phone_service`, `multiple_lines`, `internet_service`, `internet_type`, `online_security`, `online_backup`, `device_protection_plan`, `premium_tech_support`, `streaming_tv`, `streaming_movies`, `streaming_music`, `unlimited_data`, `contract`, `paperless_billing`, `payment_method`.

Several service fields have structurally missing values for customers without the relevant service. The preprocessing pipelines explicitly impute missing categorical values as `Not Applicable` and use One-Hot Encoding. The initial data-preparation demonstration yields **47 transformed features** from the 18 original predictors. Numeric features are standardized for Logistic Regression and passed through without scaling for Random Forest.

### Fixed train/test separation

`train_test_split(test_size=0.20, random_state=42, stratify=y)` is applied after a deterministic `customer_id` ordering.

| Population | Stayed | Churned | Total |
|---|---:|---:|---:|
| Training | 3,776 | 1,495 | 5,271 |
| Held-out test | 944 | 374 | 1,318 |
| Total | 4,720 | 1,869 | 6,589 |

Only training records participated in fitting, exploratory model comparison, hyperparameter tuning, threshold selection, and training-based interpretation. The held-out test set was evaluated after the final model and decision rule were fixed.

## 3. Initial Model Comparison

The initial study evaluated a `DummyClassifier` (most-frequent class), Logistic Regression, and Random Forest using five-fold stratified cross-validation for the supervised models. All cross-validated classifiers contained their preprocessing steps inside their pipelines, so categorical imputation, encoding, and any numeric scaling were fitted **within each training fold**.

| Metric (mean CV score) | DummyClassifier | Logistic Regression | Random Forest |
|---|---:|---:|---:|
| Accuracy | 0.7164 | 0.8196 | 0.8234 |
| Precision | 0.0000 | 0.6764 | 0.7182 |
| Recall | 0.0000 | 0.6977 | 0.6214 |
| F1-score | 0.0000 | 0.6866 | 0.6657 |
| ROC-AUC | 0.5000 | 0.8760 | 0.8809 |
| Average Precision | 0.2836 | 0.7163 | 0.7383 |

The majority-class baseline illustrates why accuracy alone is inadequate: predicting every customer as Stayed achieves approximately 71.64% accuracy but identifies no customers labeled Churned.

Exploratory out-of-fold analyses then investigated multiple decision thresholds. At identical thresholds, Logistic Regression generally offered higher recall, while Random Forest often offered higher precision. These exploratory results were **not** treated as final test performance.

## 4. Hyperparameter Optimization

`GridSearchCV` used **Average Precision** as the primary optimization criterion. The searches were performed exclusively on training data.

| Algorithm | Configurations | Highest mean five-fold CV AP | Selected configuration |
|---|---:|---:|---|
| Logistic Regression | 8 | 0.7178 | `C=0.1`, `class_weight=None` |
| Random Forest | 12 | 0.7383 | `max_depth=12`, `min_samples_leaf=5`, `class_weight=None` |

The Logistic Regression search varied regularization (`C`) and class weighting. The Random Forest search varied depth, minimum samples per leaf, and class weighting while keeping `n_estimators=200`.

Some `class_weight='balanced'` settings substantially increased recall under their default decision rule. However, they did not achieve the highest Average Precision in the original search. A higher recall at one threshold is not interchangeable with better ranking performance across thresholds.

The differences between closely ranked search configurations were often small relative to fold-to-fold variability. The top cross-validation score is a **selection result**, not an unbiased independent estimate of generalization.

## 5. Nested Cross-Validation

A first nested experiment used three outer and three inner stratified folds to estimate the performance of the hyperparameter-selection procedure without letting outer validation labels influence inner search decisions.

| Outer-fold mean metric | Logistic Regression | Random Forest |
|---|---:|---:|
| Average Precision | 0.7121 | **0.7362** |
| ROC-AUC | 0.8735 | **0.8811** |
| F1-score (default decision rule) | **0.6759** | 0.6710 |
| Recall (default decision rule) | **0.6595** | 0.6374 |

Selected parameters differed across outer folds. This is expected because different training subsets can favor different candidate configurations.

A subsequent **end-to-end nested evaluation** included both hyperparameter search and threshold selection inside each outer training partition. Its design used three outer folds, three hyperparameter-search folds, and two threshold-tuning folds. Hyperparameters were selected by AP; decision thresholds were selected by F1.

| Outer-fold mean metric | Logistic Regression | Random Forest |
|---|---:|---:|
| Average Precision | 0.7091 | **0.7331** |
| ROC-AUC | 0.8724 | **0.8823** |
| F1-score | 0.6798 | **0.6812** |
| Precision | 0.6009 | **0.6133** |
| Recall | 0.7866 | **0.7894** |
| Brier score (lower is better) | 0.1349 | **0.1319** |
| Log loss (lower is better) | 0.4187 | **0.4079** |

Random Forest had the higher mean AP and ROC-AUC and comparable threshold-tuned classification performance. The F1 and recall differences were especially small; no statistical-superiority claim is made from three outer folds. Previous exploratory decisions on the same training population also limit how independently these estimates can be interpreted.

## 6. Decision Threshold and Probability Diagnostics

Thresholds from **0.20 to 0.80 in increments of 0.05** were evaluated by training-only cross-validation, initially using the best-AP pipelines. That experiment selected:

| Model | Selected exploratory threshold | Internal threshold-selection F1 |
|---|---:|---:|
| Logistic Regression | 0.45 | 0.6977 |
| Random Forest | 0.35 | 0.6976 |

These values were **not** adopted as final test scores. The final procedure reran hyperparameter selection and threshold tuning together on the complete training population; it ultimately selected a Random Forest threshold of **0.40**.

Out-of-fold probability diagnostics, performed on training records, produced:

| Model | Brier score | Log loss |
|---|---:|---:|
| Logistic Regression | 0.1264 | 0.3942 |
| Random Forest | **0.1237** | **0.3859** |

Quantile-binned reliability curves were broadly close to the ideal calibration diagonal, with local departures. Because these results did not establish a clear need for another transformation, **no additional sigmoid or isotonic recalibration** was introduced. Brier score and log loss measure overall probabilistic quality, not calibration in isolation.

A threshold is a classification rule applied to a model score; it is **not** evidence that the score equals an individual's validated probability of future departure.

## 7. Final Model Selection and Freeze

Random Forest was chosen before held-out test evaluation based on the training-only nested results: higher Average Precision and ROC-AUC, comparable threshold-tuned F1 and recall, and slightly lower probability loss metrics.

The final training procedure repeated nested hyperparameter and threshold selection on all **5,271 training records**.

| Frozen setting | Value |
|---|---|
| Algorithm | Random Forest |
| Number of trees | 200 |
| Maximum depth | 8 |
| Minimum samples per leaf | 5 |
| Class weighting | `None` |
| Random seed | 42 |
| Decision threshold | **0.40** |
| Additional calibration | None |
| Internal hyperparameter-selection AP | 0.7328 |
| Internal threshold-selection F1 | 0.6888 |

The two internal selection scores above are **not held-out scores**. The finalized model, settings, preprocessing, and threshold were frozen before consulting test labels and test metrics.

## 8. Final Held-Out Test Evaluation

The frozen classifier was evaluated once on the **1,318 held-out customers**. No retuning followed the test results.

| Measure | Value |
|---|---:|
| Test customers | 1,318 |
| Stayed customers | 944 |
| Churned customers | 374 |
| Accuracy | **0.8141** |
| Precision — Churned | **0.6503** |
| Recall — Churned | **0.7460** |
| F1-score — Churned | **0.6949** |
| ROC-AUC | **0.8777** |
| Average Precision | **0.7313** |
| Brier score | **0.1268** |
| Log loss | **0.3939** |

### Confusion matrix

Rows are actual labels; columns are predicted labels using the **0.40** threshold.

| Actual / Predicted | Stayed (0) | Churned (1) |
|---|---:|---:|
| Stayed (0) | **794** (TN) | **150** (FP) |
| Churned (1) | **95** (FN) | **279** (TP) |

The model identified **279 of 374** historically churned customers, while failing to flag **95**. Of the **429** customers predicted as Churned, **279** were actually labeled Churned and **150** were false positives. The resulting test recall was 74.60% and precision was 65.03%.

These are results for a **historical random holdout**. They do not measure intervention effectiveness, financial return, or forward-in-time prediction accuracy.

## 9. Model Interpretation: Permutation Feature Importance

Permutation importance was computed on the **training population** using the final fitted preprocessing-and-classification pipeline, scoring by decrease in Average Precision with five permutations per original feature.

| Rank | Original feature | Mean AP decrease |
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
| 11 | `married` | 0.0114 |
| 12 | `multiple_lines` | 0.0104 |
| 13 | `paperless_billing` | 0.0101 |
| 14 | `streaming_movies` | 0.0084 |
| 15 | `streaming_tv` | 0.0046 |
| 16 | `unlimited_data` | 0.0022 |
| 17 | `phone_service` | 0.0015 |
| 18 | `internet_service` | 0.0010 |

The unpermuted **training AP was 0.7820**. Permuting `contract` reduced AP by approximately **0.2834** on average, indicating substantial model reliance on this feature in the training diagnostic.

**Interpretation boundary:** Permutation importance does not establish causality, feature direction, or independent test-set reliability. Correlated service features can share or mask importance, and scores calculated on data used for fitting may be optimistic. An AP decrease of 0.2834 does **not** mean that contract type causes 28.34% of customer churn.

## 10. Historical Churn by Contract

A training-only descriptive analysis was used to investigate the strong predictive reliance on `contract`.

| Contract type | Training customers | Churned | Stayed | Observed churn rate |
|---|---:|---:|---:|---:|
| Month-to-Month | 2,538 | 1,318 | 1,220 | **51.93%** |
| One Year | 1,222 | 135 | 1,087 | 11.05% |
| Two Year | 1,511 | 42 | 1,469 | 2.78% |
| **Total** | **5,271** | **1,495** | **3,776** | **28.36%** |

Month-to-Month customers accounted for approximately **48.15%** of training customers and **88.16%** of the observed Churned class. Their historical churn rate was materially higher than that of one-year and two-year contract groups.

This supports a descriptive **association**, not a claim that changing contract length would cause a particular reduction in churn. Contract values may also reflect conditions recorded at or after the outcome. Neither the feature-importance ranking nor the group comparison establishes pre-event feature availability.

## 11. Audit, Reproducibility, and Reporting Artifacts

The reviewed optimization notebook includes a final audit checkpoint validating the frozen configuration, held-out metrics, and in-memory reporting inventory. It does **not** retrain models or rescore test customers during that checkpoint.

| In-memory artifact | Rows | Interpretation / permitted use |
|---|---:|---|
| `model_audit_summary` | 1 | Frozen model settings and final held-out evaluation metrics |
| `final_test_customer_results` | 1,318 | Customer-level predictions for the **held-out test subset only** |
| `feature_importance_df` | 18 | Training-only permutation importance of original predictors |
| `contract_churn_summary` | 3 | Training-only descriptive contract categories |

### Reproduction sequence

1. Build and validate the database using the ordered scripts in `sql/`, including `11_build_ml_dataset.sql` and `12_validate_ml_dataset.sql`.
2. Confirm the expected **6,589 modeling rows** and label distribution.
3. Run `notebooks/02_ml_data_preparation.ipynb` from a clean kernel.
4. Run `notebooks/03_model_optimization.ipynb` from a clean kernel, top to bottom.
5. Check the final audit checkpoint, held-out test metrics, and reporting artifact counts.

The SQL Server connection is configured for a local development environment. Do not commit credentials, raw customer records, local machine paths, or private connection information to the public repository. Raw dataset files and local Python environments should remain covered by `.gitignore`.

### Downstream SQL reporting integration

After model selection and the final held-out test evaluation, validated reporting artifacts were persisted to SQL Server and used in the completed Power BI report. The following distinct population scopes were preserved:

- **Model metadata and evaluation metrics:** one record for the frozen model run and its held-out performance.
- **Held-out evaluation rows:** 1,318 records with actual labels, predictions, and scores, explicitly marked as test-set evaluations.
- **Training-only interpretation:** feature importance and historical contract summaries, with their population and methodology recorded.

The SQL reporting integration was subsequently completed and independently validated (**42/42** checks) as documented in [`06_reporting_integration.md`](06_reporting_integration.md). The four-page Power BI report now uses the historical modeling source, the frozen model metadata, the 1,318 held-out test predictions, and training-only interpretations in distinct views. The notebook itself does not serialize a deployable model or implement ongoing scoring.

If customer-level scores are later generated for the full historical population, their derivation and evaluation status must be separately defined. **Full-population fitted scores must not be presented as independent test predictions.**

## 12. Limitations and Responsible Interpretation

1. **No prospective validation:** The data is a historical snapshot; time-indexed, pre-event features and a future observation window have not been verified.
2. **Potential temporal leakage:** Predictors such as `contract` may reflect information entered or modified after churn; this cannot be excluded with the available snapshot.
3. **Random rather than temporal holdout:** The 80/20 split assesses retrospective generalization among similar records, not future deployment conditions or changes over time.
4. **Selection uncertainty:** Several model and threshold choices were explored on the training population; nested cross-validation reduces internal selection bias but does not remove all exploratory bias.
5. **Calibration limits:** Near-diagonal training reliability curves do not guarantee accurate real-world churn probabilities. The fixed 0.40 threshold is an operational classification setting in this experiment, not a verified individual risk probability.
6. **Interpretation is not causation:** Model reliance and historical category differences do not establish intervention effects or business ROI.
7. **Dataset coverage:** Results apply to the eligible Stayed/Churned records and the 18 selected features; the Joined group and excluded variables are outside the model's scope.

## 13. Conclusion and Downstream Implementation

The experiment produced a reproducible **retrospective churn-classification workflow**, with a fixed Random Forest classifier and a single held-out test evaluation. Its held-out performance was **F1 = 0.6949**, **Recall = 0.7460**, **Average Precision = 0.7313**, and **ROC-AUC = 0.8777** at a **0.40** classification threshold.

The most prominent training-based interpretation was the model's reliance on `contract`, supported descriptively by sharply different historical churn rates across contract categories. This remains an observational finding and is not a validated prediction of future customer behavior.

**Completed downstream work:** The reporting contract and persisted SQL artifacts passed 42 independent SQL validation checks. The Power BI dashboard was then completed with separate views for historical population analysis, held-out test evaluation, training-only feature importance and contract patterns, and methodological definitions. These reporting additions do not establish prospective prediction performance. Repository release and configuration review remain separate final steps.
