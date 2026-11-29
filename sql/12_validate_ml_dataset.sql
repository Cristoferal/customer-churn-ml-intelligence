USE CustomerChurnDB;
GO

/* ============================================================================
   PROJECT : Customer Churn Prediction & Retention Intelligence
   FILE    : 12_validate_ml_dataset.sql
   PURPOSE : Independently validate the first retrospective ML dataset.

   SOURCE : core.CustomerChurn
   TARGET : ml.ChurnModelingDataset

   VALIDATIONS:
       01. Population, unique keys and class balance
       02. Bidirectional comparison of all 20 modeled columns
       03. Structural missingness and service consistency
       04. Schema and leakage-exclusion checks

   SCOPE:
       - Read-only: neither source nor target is modified.
       - EXCEPT compares distinct rows using SQL Server equality semantics.
       - Matching row counts and unique customer keys strengthen the check.
       - Passing this audit does NOT establish prospective feature availability.
   ============================================================================ */

SET NOCOUNT ON;
GO


-- ============================================================================
-- 01. POPULATION, IDENTIFIERS AND TARGET DISTRIBUTION
-- ============================================================================
-- Expected: 6,589 unique customers, 4,720 label 0, 1,869 label 1.
-- ============================================================================

SELECT
    COUNT_BIG(*) AS TotalRecords,
    COUNT(DISTINCT customer_id) AS UniqueCustomerIDs,
    SUM(CASE WHEN churn_label = 0 THEN 1 ELSE 0 END) AS StayedLabel0,
    SUM(CASE WHEN churn_label = 1 THEN 1 ELSE 0 END) AS ChurnedLabel1,
    SUM(CASE WHEN churn_label IS NULL OR churn_label NOT IN (0, 1)
             THEN 1 ELSE 0 END) AS InvalidOrMissingLabels
FROM ml.ChurnModelingDataset;
GO


-- ============================================================================
-- 02. FULL FEATURE AND TARGET EQUIVALENCE: CORE VS. MODEL DATASET
-- ============================================================================
-- Compare identifier, derived target and all 18 selected features in both
-- directions. A correct load should return zero differences both ways.
-- ============================================================================

;WITH ExpectedFromCore AS
(
    SELECT
        c.customer_id,
        CAST(CASE WHEN c.customer_status = N'Churned' THEN 1 ELSE 0 END
             AS TINYINT) AS churn_label,
        c.age,
        c.married,
        c.number_of_dependents,
        c.phone_service,
        c.multiple_lines,
        c.internet_service,
        c.internet_type,
        c.online_security,
        c.online_backup,
        c.device_protection_plan,
        c.premium_tech_support,
        c.streaming_tv,
        c.streaming_movies,
        c.streaming_music,
        c.unlimited_data,
        c.contract,
        c.paperless_billing,
        c.payment_method
    FROM core.CustomerChurn AS c
    WHERE c.customer_status IN (N'Stayed', N'Churned')
),
ActualFromModel AS
(
    SELECT
        m.customer_id,
        m.churn_label,
        m.age,
        m.married,
        m.number_of_dependents,
        m.phone_service,
        m.multiple_lines,
        m.internet_service,
        m.internet_type,
        m.online_security,
        m.online_backup,
        m.device_protection_plan,
        m.premium_tech_support,
        m.streaming_tv,
        m.streaming_movies,
        m.streaming_music,
        m.unlimited_data,
        m.contract,
        m.paperless_billing,
        m.payment_method
    FROM ml.ChurnModelingDataset AS m
),
CoreNotInModel AS
(
    SELECT * FROM ExpectedFromCore
    EXCEPT
    SELECT * FROM ActualFromModel
),
ModelNotInCore AS
(
    SELECT * FROM ActualFromModel
    EXCEPT
    SELECT * FROM ExpectedFromCore
)
SELECT
    'CoreNotInModel' AS Validation,
    COUNT_BIG(*) AS DifferentRecords
FROM CoreNotInModel

UNION ALL

SELECT
    'ModelNotInCore',
    COUNT_BIG(*)
FROM ModelNotInCore;
GO


-- ============================================================================
-- 03. STRUCTURAL MISSINGNESS AND SERVICE CONSISTENCY
-- ============================================================================
-- Compare eligible source customers and modeled customers independently.
-- Expected: identical values in both rows. Missingness may be structural.
-- ============================================================================

SELECT
    'core eligible' AS DataLayer,
    COUNT_BIG(*) AS TotalCustomers,
    SUM(CASE WHEN internet_type IS NULL THEN 1 ELSE 0 END)
        AS MissingInternetType,
    SUM(CASE WHEN multiple_lines IS NULL THEN 1 ELSE 0 END)
        AS MissingMultipleLines,
    SUM(CASE WHEN internet_service = N'No' AND internet_type IS NOT NULL
             THEN 1 ELSE 0 END) AS NoInternetButTypePresent,
    SUM(CASE WHEN internet_service = N'Yes' AND internet_type IS NULL
             THEN 1 ELSE 0 END) AS HasInternetButTypeMissing,
    SUM(CASE WHEN phone_service = N'No' AND multiple_lines IS NOT NULL
             THEN 1 ELSE 0 END) AS NoPhoneButLinesPresent,
    SUM(CASE WHEN phone_service = N'Yes' AND multiple_lines IS NULL
             THEN 1 ELSE 0 END) AS HasPhoneButLinesMissing
FROM core.CustomerChurn
WHERE customer_status IN (N'Stayed', N'Churned')

UNION ALL

SELECT
    'ml dataset',
    COUNT_BIG(*),
    SUM(CASE WHEN internet_type IS NULL THEN 1 ELSE 0 END),
    SUM(CASE WHEN multiple_lines IS NULL THEN 1 ELSE 0 END),
    SUM(CASE WHEN internet_service = N'No' AND internet_type IS NOT NULL
             THEN 1 ELSE 0 END),
    SUM(CASE WHEN internet_service = N'Yes' AND internet_type IS NULL
             THEN 1 ELSE 0 END),
    SUM(CASE WHEN phone_service = N'No' AND multiple_lines IS NOT NULL
             THEN 1 ELSE 0 END),
    SUM(CASE WHEN phone_service = N'Yes' AND multiple_lines IS NULL
             THEN 1 ELSE 0 END)
FROM ml.ChurnModelingDataset;
GO


-- ============================================================================
-- 04. VERIFY SCHEMA AND DISALLOWED PREDICTOR COLUMNS
-- ============================================================================
-- A total of 20 columns is expected: 18 candidates, ID and target.
-- Only the actual features should be passed to a model in Python.
-- ============================================================================

SELECT
    COUNT_BIG(*) AS TotalColumns,
    SUM(CASE WHEN name IN
    (
        N'customer_status', N'churn_category', N'churn_reason',
        N'gender', N'offer', N'city', N'zip_code', N'latitude',
        N'longitude', N'number_of_referrals', N'tenure_months',
        N'avg_monthly_long_distance_charges', N'avg_monthly_gb_download',
        N'monthly_charge', N'total_charges', N'total_refunds',
        N'total_extra_data_charges', N'total_long_distance_charges',
        N'total_revenue'
    ) THEN 1 ELSE 0 END) AS ExcludedColumnsFound
FROM sys.columns
WHERE object_id = OBJECT_ID(N'ml.ChurnModelingDataset', N'U');
GO
