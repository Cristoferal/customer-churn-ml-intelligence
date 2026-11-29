# Machine Learning Dataset - Validation Report

## 1. Overview

This report documents the validation of `ml.ChurnModelingDataset`, created from the validated `core.CustomerChurn` table.

The objective is to confirm the integrity, consistency, and structure of the dataset prepared for the initial retrospective machine learning classification experiment.

## 2. Dataset Configuration

| Property | Value |
|---|---|
| Source table | core.CustomerChurn |
| Target table | ml.ChurnModelingDataset |
| Eligible customers | 6,589 |
| Predictive feature candidates | 18 |
| Target column | churn_label |
| Identifier column | customer_id |
| Total columns | 20 |

The modeling population excludes customers with the `Joined` status.

## 3. Target Distribution

| Target | Customer Status | Customers |
|---|---|---:|
| 0 | Stayed | 4,720 |
| 1 | Churned | 1,869 |
| **Total** | | **6,589** |

All eligible records have unique customer identifiers and valid binary target labels.

## 4. Validation Results

### 4.1. Record and Target Integrity

- Total records: 6,589
- Unique customer identifiers: 6,589
- Stayed customers: 4,720
- Churned customers: 1,869
- Invalid or missing labels: 0

### 4.2. Bidirectional Record Comparison

| Validation | Different Records |
|---|---:|
| CoreNotInModel | 0 |
| ModelNotInCore | 0 |

The implemented SQL Server comparisons detected no differences between the corresponding records and selected fields in the core and ML layers.

### 4.3. Structural Missingness

| Indicator | Core | ML |
|---|---:|---:|
| Missing Internet Type | 1,344 | 1,344 |
| Missing Multiple Lines | 644 | 644 |

No inconsistencies were detected between service availability and the corresponding missing service-related fields.

### 4.4. Schema Validation

- Expected columns: 20
- Actual columns: 20
- Excluded columns detected: 0

## 5. Methodological Limitations

The dataset contains a historical customer snapshot.

Although direct post-outcome leakage variables such as `churn_reason` and `churn_category` were excluded, the temporal availability of the selected service and commercial characteristics cannot be fully established.

Therefore, this dataset is intended for retrospective classification experiments, not validated prospective churn prediction.

The dataset has not yet undergone machine learning preprocessing or train/test splitting.

## 6. Related Files

- `sql/09_profile_ml_target.sql`
- `sql/10_audit_ml_features.sql`
- `sql/11_build_ml_dataset.sql`
- `sql/12_validate_ml_dataset.sql`
- `docs/03_ml_feature_audit.md`

## 7. Conclusion

The initial machine learning dataset was successfully constructed and validated.

All implemented checks passed, with no record differences detected between the core and modeling layers.

The dataset is ready for Python-based preprocessing and retrospective classification experiments.