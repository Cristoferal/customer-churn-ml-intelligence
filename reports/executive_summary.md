# Customer Churn Intelligence - Executive Summary

**Project:** Customer Churn Prediction and Retention Intelligence System  
**Audience:** Business intelligence stakeholders, analytics teams, and technical reviewers  
**Status:** Completed historical analysis, model evaluation, SQL reporting integration, and Power BI dashboard  
**Scope:** Retrospective customer classification - **not** a deployed or validated future-churn forecast

## Executive overview

This project integrates SQL Server, Python/scikit-learn, and Power BI to study historical telecommunications churn. A validated customer dataset, a supervised classification experiment, and an interactive four-page dashboard provide a traceable view of recorded churn outcomes, the classifier's test-set performance, and the historical customer attributes most relevant to its decisions.

**Key outcome:** A frozen Random Forest identified **279 of 374** customers labeled Churned in an independent historical test partition (**74.60% recall**). Of **429** customers flagged Churned, **279** were correct (**65.03% precision**). These results evaluate the model's ability to distinguish past outcomes; they do **not** prove it can predict future cancellations or that retention actions will succeed.

## Performance at a glance

| Indicator | Result |
|---|---:|
| Eligible historical customers | **6,589** |
| Observed historical churn | **1,869 customers (28.37%)** |
| Training / independent test | **5,271 / 1,318 customers** |
| Selected model | **Random Forest - 200 trees** |
| Classification threshold | **40% model score** |
| Held-out test accuracy | **81.41%** |
| Held-out test precision | **65.03%** |
| Held-out test recall | **74.60%** |
| Held-out test F1-score | **69.49%** |
| Held-out test ROC-AUC / AP | **0.8777 / 0.7313** |

**Accuracy should not be viewed in isolation:** the data includes more Stayed than Churned customers. The project's majority-class baseline achieved approximately 71.64% training cross-validation accuracy while failing to identify any Churned customers. The final model offers materially more informative separation within the historical evaluation setting.

### What the test results mean

| Test outcome | Customers | Interpretation |
|---|---:|---|
| True positive | **279** | Historical Churned customers correctly flagged |
| False negative | **95** | Historical Churned customers the model missed |
| False positive | **150** | Historical Stayed customers flagged incorrectly |
| True negative | **794** | Historical Stayed customers correctly classified |
| **Total evaluated** | **1,318** | Independent historical holdout |

At the fixed 40% classification threshold, the model prioritizes identifying a larger share of Churned customers at the cost of some false alarms. The appropriate threshold for an actual business campaign would require **intervention costs, customer impact, capacity constraints, and outcome-based testing**, none of which were assessed here.

## Key historical findings

### Contract type is the strongest model reliance signal

On the **training population only**, shuffling the original `contract` feature lowered the fitted model's Average Precision by **0.2834** on average. It ranked first among 18 predictors in training-based permutation importance; `online_security`, `age`, `number_of_dependents`, and `premium_tech_support` followed.

This measures model reliance-not the causal impact of a contract type or the percentage of churn explained by the feature.

### Churn proportions differ substantially by contract

| Historical training segment | Customers | Recorded churn rate |
|---|---:|---:|
| Month-to-Month | 2,538 | **51.93%** |
| One Year | 1,222 | **11.05%** |
| Two Year | 1,511 | **2.78%** |
| **Training population** | **5,271** | **28.36%** |

Month-to-Month customers made up about 48% of the training population but represented approximately 88% of its historically Churned records. This is a useful **descriptive concentration**, not evidence that moving customers to longer contracts would prevent churn. Recorded contract attributes may also contain information that was unavailable before the outcome.

## Business intelligence deliverables

The completed Power BI project presents each population under a distinct analytical purpose:

| Dashboard page | Decision-support purpose |
|---|---|
| **01. Customer Overview** | Understand the **6,589 eligible historical records**, churn prevalence, and observed patterns by contract, internet type, and payment method |
| **02. ML Performance** | Review the **1,318 historical held-out evaluations**, test metrics, classification outcomes, score bands, and record-level test results |
| **03. Retention Intelligence** | Examine **training-only** feature importance and historical contract patterns for analytical investigation |
| **04. Methodology & Definitions** | Explain terminology, population differences, experiment settings, and interpretation limitations |

The SQL reporting layer stores one frozen model run, 1,318 test records, 18 original-feature importance results, and three training-only contract categories. The final reporting audit passed **42 of 42 SQL validation checks**; a repeated load was recognized as already present instead of duplicating the run.

## Recommended next business steps

1. **Establish an event-time data foundation.** Capture when customer attributes are observed, when churn occurs, and the future observation window so genuinely pre-outcome features can be constructed.
2. **Test performance on a later cohort.** Evaluate generalization under chronological separation and examine recall, precision, score quality, and subgroup stability.
3. **Define an intervention strategy before selecting a business threshold.** Incorporate outreach costs, customer experience, resource limits, and a measured treatment/control design.
4. **Only then consider operational scoring.** A deployed workflow would need model serialization, controlled data refresh, monitoring, versioning, and appropriate access to customer information.

These are **future validation and operationalization steps**, not capabilities already delivered by this project.

## Interpretation and decision boundary

- **Retrospective, not prospective:** The model was evaluated against labels in a historical snapshot. It is not a validated early-warning system for upcoming churn.
- **Association, not causation:** Neither permutation importance nor observed contract-group differences establishes the effectiveness of a retention intervention.
- **Scores are not verified future-risk probabilities:** The fixed 0.40 threshold is a modeling decision rule; individual probabilities have not been validated for a future business use case.
- **Population scopes must remain separate:** The historical overview has 6,589 eligible records, the independent test has 1,318, and training-based interpretations have 5,271. Segment filters may change displayed metrics without changing the frozen model.

## Conclusion

The project delivers a **validated historical classification experiment, auditable SQL reporting layer, and interactive Power BI analysis**. Its strongest demonstrated result is identifying approximately three in four historically churned customers in a held-out sample, with a clear precision/false-positive trade-off. Its strongest descriptive finding is a marked difference in recorded churn across contract categories.

The current system provides a well-documented analytical foundation. **Prospective accuracy, retention uplift, and business return remain open questions that require additional data and controlled evaluation.**

---

**Technical references:** [`model_evaluation_report.md`](model_evaluation_report.md) · [`docs/05_model_training_evaluation.md`](../docs/05_model_training_evaluation.md) · [`docs/06_reporting_integration.md`](../docs/06_reporting_integration.md) · [`powerbi/`](../powerbi/)
