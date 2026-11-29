USE CustomerChurnDB;
GO

/* ============================================================================
   PROJECT : Customer Churn Prediction & Retention Intelligence
   FILE    : 11_build_ml_dataset.sql
   PURPOSE : Build the first restricted retrospective classification dataset.

   SOURCE TABLE:
       core.CustomerChurn

   TARGET TABLE:
       ml.ChurnModelingDataset

   DATASET POLICY:
       - Eligible statuses : Stayed, Churned
       - Target labels     : Stayed = 0, Churned = 1
       - Joined            : Excluded from initial binary experiment
       - Predictors        : 18 snapshot-based candidate features
       - Tracking key      : customer_id (NEVER a predictor)
       - Leakage columns   : churn_reason/churn_category excluded
       - On-hold variables : excluded, per docs/03_ml_feature_audit.md
       - NULL values       : preserved, not imputed

   LIMITATION:
       This dataset supports RETROSPECTIVE classification only. The source
       does not establish pre-outcome feature availability; no prospective
       churn prediction performance can be claimed.

   EXECUTION RULES:
       - Creates the target table only if absent.
       - Loads only when target table is empty.
       - Uses one transaction for inserting and checking records.
       - Does not change core/staging data.
   ============================================================================ */

SET NOCOUNT ON;
SET XACT_ABORT ON;
GO


-- ============================================================================
-- 01. CREATE MODELING DATASET TABLE (IF ABSENT)
-- ============================================================================
-- Purpose : Separate the curated feature set from the original core table.
--           Tracking ID and target are stored but are NOT model predictors.
-- ============================================================================

IF SCHEMA_ID(N'ml') IS NULL
BEGIN
    THROW 51010, 'Schema ml is missing. Run 02_create_schemas.sql.', 1;
END;
GO

IF OBJECT_ID(N'ml.ChurnModelingDataset', N'U') IS NULL
BEGIN
    CREATE TABLE ml.ChurnModelingDataset
    (
        customer_id NVARCHAR(20) NOT NULL,
        churn_label TINYINT NOT NULL,

        age INT NULL,
        married NVARCHAR(100) NULL,
        number_of_dependents INT NULL,

        phone_service NVARCHAR(100) NULL,
        multiple_lines NVARCHAR(100) NULL,
        internet_service NVARCHAR(100) NULL,
        internet_type NVARCHAR(100) NULL,
        online_security NVARCHAR(100) NULL,
        online_backup NVARCHAR(100) NULL,
        device_protection_plan NVARCHAR(100) NULL,
        premium_tech_support NVARCHAR(100) NULL,
        streaming_tv NVARCHAR(100) NULL,
        streaming_movies NVARCHAR(100) NULL,
        streaming_music NVARCHAR(100) NULL,
        unlimited_data NVARCHAR(100) NULL,

        contract NVARCHAR(100) NULL,
        paperless_billing NVARCHAR(100) NULL,
        payment_method NVARCHAR(100) NULL,

        CONSTRAINT PK_ml_ChurnModelingDataset
            PRIMARY KEY CLUSTERED (customer_id),

        CONSTRAINT CK_ml_ChurnModelingDataset_churn_label
            CHECK (churn_label IN (0, 1))
    );
END;
GO


-- ============================================================================
-- 02. LOAD ELIGIBLE CUSTOMERS IN A CONTROLLED TRANSACTION
-- ============================================================================
-- Purpose : Preserve selected core values without premature transformations.
-- ============================================================================

BEGIN TRY
    BEGIN TRANSACTION;

    -- Confirm expected source population for this version of the dataset.
    IF
    (
        SELECT COUNT_BIG(*)
        FROM core.CustomerChurn
        WHERE customer_status IN (N'Stayed', N'Churned')
    ) <> 6589
    BEGIN
        THROW 51011, 'Unexpected eligible population in core.', 1;
    END;

    -- Reject a second run rather than silently duplicating or overwriting.
    IF EXISTS (SELECT 1 FROM ml.ChurnModelingDataset)
    BEGIN
        THROW 51012, 'Modeling dataset is not empty; load cancelled.', 1;
    END;

    INSERT INTO ml.ChurnModelingDataset
    (
        customer_id,
        churn_label,
        age,
        married,
        number_of_dependents,
        phone_service,
        multiple_lines,
        internet_service,
        internet_type,
        online_security,
        online_backup,
        device_protection_plan,
        premium_tech_support,
        streaming_tv,
        streaming_movies,
        streaming_music,
        unlimited_data,
        contract,
        paperless_billing,
        payment_method
    )
    SELECT
        c.customer_id,
        CASE
            WHEN c.customer_status = N'Churned' THEN 1
            WHEN c.customer_status = N'Stayed' THEN 0
        END AS churn_label,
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
    WHERE c.customer_status IN (N'Stayed', N'Churned');

    -- Validate size, labels, and identifier uniqueness before committing.
    IF (SELECT COUNT_BIG(*) FROM ml.ChurnModelingDataset) <> 6589
    BEGIN
        THROW 51013, 'Modeling dataset row-count validation failed.', 1;
    END;

    IF
    (
        SELECT COUNT_BIG(*)
        FROM ml.ChurnModelingDataset
        WHERE churn_label = 0
    ) <> 4720
    OR
    (
        SELECT COUNT_BIG(*)
        FROM ml.ChurnModelingDataset
        WHERE churn_label = 1
    ) <> 1869
    BEGIN
        THROW 51014, 'Modeling dataset class-count validation failed.', 1;
    END;

    COMMIT TRANSACTION;
    PRINT 'Restricted retrospective ML dataset loaded successfully.';
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0
    BEGIN
        ROLLBACK TRANSACTION;
    END;

    PRINT 'ML dataset load failed. Transaction rolled back.';
    THROW;
END CATCH;
GO


-- ============================================================================
-- 03. VERIFY DATASET SIZE, LABELS, AND UNIQUENESS
-- ============================================================================

SELECT
    COUNT_BIG(*) AS TotalRecords,
    COUNT(DISTINCT customer_id) AS UniqueCustomers,
    SUM(CASE WHEN churn_label = 0 THEN 1 ELSE 0 END) AS StayedLabel0,
    SUM(CASE WHEN churn_label = 1 THEN 1 ELSE 0 END) AS ChurnedLabel1,
    SUM(CASE WHEN churn_label IS NULL THEN 1 ELSE 0 END) AS MissingLabels
FROM ml.ChurnModelingDataset;
GO


-- ============================================================================
-- 04. VERIFY SELECTED COLUMNS AND EXCLUDED LEAKAGE FIELDS
-- ============================================================================
-- Expect: 20 columns = 18 candidate predictors + customer_id + churn_label.
-- Expect: zero direct leakage fields included.
-- ============================================================================

SELECT
    COUNT_BIG(*) AS TotalColumns,
    SUM(
        CASE
            WHEN c.name IN
            (
                N'customer_status', N'churn_category', N'churn_reason',
                N'total_revenue', N'total_charges', N'tenure_months'
            )
            THEN 1 ELSE 0
        END
    ) AS ProhibitedColumns
FROM sys.columns AS c
WHERE c.object_id = OBJECT_ID(N'ml.ChurnModelingDataset');
GO


-- ============================================================================
-- 05. VERIFY STRUCTURAL MISSING VALUES WERE PRESERVED
-- ============================================================================
-- Expected: 1,344 missing internet_type; 644 missing multiple_lines.
-- ============================================================================

SELECT
    COUNT_BIG(*) AS TotalEligibleCustomers,
    SUM(CASE WHEN internet_type IS NULL THEN 1 ELSE 0 END)
        AS MissingInternetType,
    SUM(CASE WHEN multiple_lines IS NULL THEN 1 ELSE 0 END)
        AS MissingMultipleLines
FROM ml.ChurnModelingDataset;
GO
