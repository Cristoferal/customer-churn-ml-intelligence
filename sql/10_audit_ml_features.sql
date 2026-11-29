USE CustomerChurnDB;
GO

/* ============================================================================
   PROJECT : Customer Churn Prediction & Retention Intelligence
   FILE    : 10_audit_ml_features.sql
   PURPOSE : Audit the 38 core customer fields before ML feature selection.

   SOURCE TABLES:
       core.CustomerChurn
       stg.DataDictionary

   MODELING POPULATION:
       Stayed / Churned only (6,589 customers)

   AUDIT SECTIONS:
       01. Feature inventory and preliminary decisions
       02. Missing values and cardinality by field
       03. Post-outcome leakage indicators
       04. Row-level timestamp availability
       05. Source data dictionary reference

   IMPORTANT:
       All proposed predictors remain subject to temporal review.
       These queries do NOT approve a feature for prospective prediction.
       Read-only: no project data is modified.
   ============================================================================ */

SET NOCOUNT ON;
GO

-- ============================================================================
-- 01. FEATURE INVENTORY AND PRELIMINARY DECISIONS
-- ============================================================================
-- Purpose : Classify all core columns by role and initial risk.
-- Output  : 38 rows. "Review" does not mean "approved for modeling".
-- ============================================================================

WITH FeatureCatalog AS
(
    SELECT
        v.ColumnName,
        v.FeatureGroup,
        v.AuditDecision,
        v.Reason
    FROM (VALUES
        (N'customer_id', N'Identifier', N'Exclude', N'Unique key, not a predictor'),
        (N'gender', N'Demographics', N'Review - snapshot', N'Check availability at prediction time'),
        (N'age', N'Demographics', N'Review - snapshot', N'Check availability at prediction time'),
        (N'married', N'Demographics', N'Review - snapshot', N'Check availability at prediction time'),
        (N'number_of_dependents', N'Demographics', N'Review - snapshot', N'Check availability at prediction time'),
        (N'city', N'Geography', N'Review - cardinality', N'Potentially many categories; verify timing'),
        (N'zip_code', N'Geography', N'Review - cardinality', N'Geographic identifier; verify timing'),
        (N'latitude', N'Geography', N'Review - cardinality', N'Location may act as a proxy; verify timing'),
        (N'longitude', N'Geography', N'Review - cardinality', N'Location may act as a proxy; verify timing'),
        (N'number_of_referrals', N'Customer history', N'Hold - temporal', N'Potentially accumulated during observation period'),
        (N'tenure_months', N'Customer history', N'Hold - temporal', N'Tenure measured at snapshot; event timing unknown'),
        (N'offer', N'Marketing', N'Review - snapshot', N'Confirm when offer was assigned'),
        (N'phone_service', N'Services', N'Review - snapshot', N'Current service status may be post-outcome'),
        (N'avg_monthly_long_distance_charges', N'Usage and charges', N'Hold - temporal', N'Historical average; timing must be verified'),
        (N'multiple_lines', N'Services', N'Review - snapshot', N'Current service status may be post-outcome'),
        (N'internet_service', N'Services', N'Review - snapshot', N'Current service status may be post-outcome'),
        (N'internet_type', N'Services', N'Review - snapshot', N'Current service status may be post-outcome'),
        (N'avg_monthly_gb_download', N'Usage and charges', N'Hold - temporal', N'Historical average; timing must be verified'),
        (N'online_security', N'Services', N'Review - snapshot', N'Current service status may be post-outcome'),
        (N'online_backup', N'Services', N'Review - snapshot', N'Current service status may be post-outcome'),
        (N'device_protection_plan', N'Services', N'Review - snapshot', N'Current service status may be post-outcome'),
        (N'premium_tech_support', N'Services', N'Review - snapshot', N'Current service status may be post-outcome'),
        (N'streaming_tv', N'Services', N'Review - snapshot', N'Current service status may be post-outcome'),
        (N'streaming_movies', N'Services', N'Review - snapshot', N'Current service status may be post-outcome'),
        (N'streaming_music', N'Services', N'Review - snapshot', N'Current service status may be post-outcome'),
        (N'unlimited_data', N'Services', N'Review - snapshot', N'Current service status may be post-outcome'),
        (N'contract', N'Commercial', N'Review - snapshot', N'Contract at snapshot; verify prior availability'),
        (N'paperless_billing', N'Commercial', N'Review - snapshot', N'Current billing preference may have changed'),
        (N'payment_method', N'Commercial', N'Review - snapshot', N'Current payment method may have changed'),
        (N'monthly_charge', N'Usage and charges', N'Hold - temporal', N'Billing value at snapshot; event timing unknown'),
        (N'total_charges', N'Cumulative financial', N'Hold - temporal', N'Cumulative amount can include outcome-period activity'),
        (N'total_refunds', N'Cumulative financial', N'Hold - temporal', N'Cumulative amount can include outcome-period activity'),
        (N'total_extra_data_charges', N'Cumulative financial', N'Hold - temporal', N'Cumulative amount can include outcome-period activity'),
        (N'total_long_distance_charges', N'Cumulative financial', N'Hold - temporal', N'Cumulative amount can include outcome-period activity'),
        (N'total_revenue', N'Cumulative financial', N'Hold - temporal', N'Cumulative amount can include outcome-period activity'),
        (N'customer_status', N'Target', N'Target only', N'Defines churn_label; never use as predictor'),
        (N'churn_category', N'Post-outcome leakage', N'Exclude', N'Information about churn outcome'),
        (N'churn_reason', N'Post-outcome leakage', N'Exclude', N'Information about churn outcome')
    ) AS v(ColumnName, FeatureGroup, AuditDecision, Reason)
)
SELECT
    c.column_id AS ColumnOrder,
    c.name AS ColumnName,
    t.name AS SQLDataType,
    COALESCE(f.FeatureGroup, N'UNCLASSIFIED') AS FeatureGroup,
    COALESCE(f.AuditDecision, N'REVIEW REQUIRED') AS AuditDecision,
    f.Reason
FROM sys.columns AS c
INNER JOIN sys.types AS t
    ON c.user_type_id = t.user_type_id
LEFT JOIN FeatureCatalog AS f
    ON c.name = f.ColumnName
WHERE c.object_id = OBJECT_ID(N'core.CustomerChurn')
ORDER BY c.column_id;
GO

-- ============================================================================
-- 02. MISSING VALUES AND CARDINALITY BY FIELD
-- ============================================================================
-- Purpose : Profile all 38 fields within the 6,589 eligible customers.
-- Cardinality = number of distinct non-missing values in one field.
-- "None" remains a valid text category; blank strings count as missing.
-- ============================================================================

WITH FieldValues AS
(
    SELECT
        v.FieldName,
        NULLIF(LTRIM(RTRIM(v.RawValue)), N'') AS FieldValue
    FROM core.CustomerChurn AS c
    CROSS APPLY (VALUES
        (N'customer_id', c.customer_id),
        (N'gender', c.gender),
        (N'age', CONVERT(NVARCHAR(256), c.age)),
        (N'married', c.married),
        (N'number_of_dependents', CONVERT(NVARCHAR(256), c.number_of_dependents)),
        (N'city', c.city),
        (N'zip_code', c.zip_code),
        (N'latitude', CONVERT(NVARCHAR(256), c.latitude)),
        (N'longitude', CONVERT(NVARCHAR(256), c.longitude)),
        (N'number_of_referrals', CONVERT(NVARCHAR(256), c.number_of_referrals)),
        (N'tenure_months', CONVERT(NVARCHAR(256), c.tenure_months)),
        (N'offer', c.offer),
        (N'phone_service', c.phone_service),
        (N'avg_monthly_long_distance_charges', CONVERT(NVARCHAR(256), c.avg_monthly_long_distance_charges)),
        (N'multiple_lines', c.multiple_lines),
        (N'internet_service', c.internet_service),
        (N'internet_type', c.internet_type),
        (N'avg_monthly_gb_download', CONVERT(NVARCHAR(256), c.avg_monthly_gb_download)),
        (N'online_security', c.online_security),
        (N'online_backup', c.online_backup),
        (N'device_protection_plan', c.device_protection_plan),
        (N'premium_tech_support', c.premium_tech_support),
        (N'streaming_tv', c.streaming_tv),
        (N'streaming_movies', c.streaming_movies),
        (N'streaming_music', c.streaming_music),
        (N'unlimited_data', c.unlimited_data),
        (N'contract', c.contract),
        (N'paperless_billing', c.paperless_billing),
        (N'payment_method', c.payment_method),
        (N'monthly_charge', CONVERT(NVARCHAR(256), c.monthly_charge)),
        (N'total_charges', CONVERT(NVARCHAR(256), c.total_charges)),
        (N'total_refunds', CONVERT(NVARCHAR(256), c.total_refunds)),
        (N'total_extra_data_charges', CONVERT(NVARCHAR(256), c.total_extra_data_charges)),
        (N'total_long_distance_charges', CONVERT(NVARCHAR(256), c.total_long_distance_charges)),
        (N'total_revenue', CONVERT(NVARCHAR(256), c.total_revenue)),
        (N'customer_status', c.customer_status),
        (N'churn_category', c.churn_category),
        (N'churn_reason', c.churn_reason)
    ) AS v(FieldName, RawValue)
    WHERE c.customer_status IN (N'Stayed', N'Churned')
)
SELECT
    FieldName,
    COUNT_BIG(*) AS TotalEligibleCustomers,
    SUM(CASE WHEN FieldValue IS NULL THEN 1 ELSE 0 END) AS MissingValues,
    COUNT(DISTINCT FieldValue) AS DistinctNonMissingValues,
    CAST(
        100.0 * SUM(CASE WHEN FieldValue IS NULL THEN 1 ELSE 0 END)
        / NULLIF(COUNT_BIG(*), 0) AS DECIMAL(6,2)
    ) AS MissingPercentage
FROM FieldValues
GROUP BY FieldName
ORDER BY MissingValues DESC, FieldName;
GO

-- ============================================================================
-- 03. POST-OUTCOME LEAKAGE INDICATORS
-- ============================================================================
-- Purpose : Check how often churn reason/category are populated by status.
-- These fields directly describe the outcome and are never predictors.
-- ============================================================================

SELECT
    customer_status AS CustomerStatus,
    COUNT_BIG(*) AS TotalCustomers,
    SUM(CASE WHEN NULLIF(LTRIM(RTRIM(churn_category)), N'') IS NOT NULL
             THEN 1 ELSE 0 END) AS WithChurnCategory,
    SUM(CASE WHEN NULLIF(LTRIM(RTRIM(churn_reason)), N'') IS NOT NULL
             THEN 1 ELSE 0 END) AS WithChurnReason
FROM core.CustomerChurn
GROUP BY customer_status
ORDER BY customer_status;
GO

-- ============================================================================
-- 04. ROW-LEVEL TIMESTAMP AVAILABILITY
-- ============================================================================
-- Purpose : Check whether core stores date/time typed columns.
-- A zero result means that this table cannot establish when each feature
-- was known relative to the customer's churn outcome.
-- ============================================================================

SELECT
    COUNT(*) AS DateTimeTypedColumns
FROM sys.columns AS c
INNER JOIN sys.types AS t
    ON c.user_type_id = t.user_type_id
WHERE c.object_id = OBJECT_ID(N'core.CustomerChurn')
  AND t.name IN
  (
      N'date', N'datetime', N'datetime2',
      N'datetimeoffset', N'smalldatetime', N'time'
  );
GO

-- ============================================================================
-- 05. SOURCE DATA DICTIONARY REFERENCE
-- ============================================================================
-- Purpose : Inspect official field descriptions for selected risky fields.
-- Descriptions clarify definitions but do NOT prove historical availability.
-- ============================================================================

SELECT
    [Table] AS SourceTable,
    [Field] AS SourceField,
    [Description] AS FieldDescription
FROM stg.DataDictionary
WHERE [Field] IN
(
    N'Customer Status',
    N'Churn Category',
    N'Churn Reason',
    N'Tenure in Months',
    N'Contract',
    N'Offer',
    N'Monthly Charge',
    N'Total Charges',
    N'Total Revenue'
)
ORDER BY [Field];
GO
