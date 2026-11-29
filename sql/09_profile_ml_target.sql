
USE CustomerChurnDB;
GO

/* ============================================================================
   PROJECT : Customer Churn Prediction & Retention Intelligence
   FILE    : 09_profile_ml_target.sql
   PURPOSE : Profile the target variable and proposed ML population.

   SOURCE TABLE:
       core.CustomerChurn

   OBJECTIVES:
       01. Examine the original customer status distribution.
       02. Estimate the eligible binary classification population.
       03. Define and evaluate the proposed binary target.
       04. Verify target integrity and customer uniqueness.
       05. Explore churn distribution across contract types.

   MODELING ASSUMPTIONS:
       - Stayed  = 0 (non-churned)
       - Churned = 1 (churned)
       - Joined  = provisionally excluded

   IMPORTANT:
       This is a retrospective classification experiment.
       No prospective predictive performance is established.

   NOTE:
       Read-only analysis. No data is modified.
   ============================================================================ */

SET NOCOUNT ON;
GO


-- ============================================================================
-- 01. CUSTOMER STATUS DISTRIBUTION
-- ============================================================================
-- Purpose : Examine all status categories in the core dataset.
-- ============================================================================

WITH StatusDistribution AS
(
    SELECT
        customer_status,
        COUNT_BIG(*) AS TotalCustomers

    FROM core.CustomerChurn

    GROUP BY
        customer_status
)

SELECT
    customer_status AS CustomerStatus,
    TotalCustomers,

    CAST(
        100.0 * TotalCustomers /
        NULLIF(SUM(TotalCustomers) OVER (), 0)
        AS DECIMAL(6,2)
    ) AS Percentage

FROM StatusDistribution

ORDER BY
    TotalCustomers DESC;
GO


-- ============================================================================
-- 02. MODELING POPULATION ELIGIBILITY
-- ============================================================================
-- Purpose : Estimate the proposed binary classification population.
--
-- Eligible : Stayed and Churned
-- Excluded : Joined
-- Other    : Missing or unexpected customer statuses
-- ============================================================================

WITH PopulationClassification AS
(
    SELECT
        CASE
            WHEN customer_status IN (N'Stayed', N'Churned')
                THEN N'Eligible'

            WHEN customer_status = N'Joined'
                THEN N'Excluded - Joined'

            ELSE N'Review - Unexpected Status'
        END AS PopulationGroup

    FROM core.CustomerChurn
),

PopulationSummary AS
(
    SELECT
        PopulationGroup,
        COUNT_BIG(*) AS TotalCustomers

    FROM PopulationClassification

    GROUP BY
        PopulationGroup
)

SELECT
    PopulationGroup,
    TotalCustomers,

    CAST(
        100.0 * TotalCustomers /
        NULLIF(SUM(TotalCustomers) OVER (), 0)
        AS DECIMAL(6,2)
    ) AS Percentage

FROM PopulationSummary

ORDER BY
    TotalCustomers DESC;
GO


-- ============================================================================
-- 03. BINARY TARGET DISTRIBUTION
-- ============================================================================
-- Purpose : Assign the proposed binary labels and measure class balance.
--
-- Label 0 : Stayed
-- Label 1 : Churned
--
-- No physical target column is created at this stage.
-- ============================================================================

WITH ModelingPopulation AS
(
    SELECT
        customer_id,
        customer_status,

        CASE
            WHEN customer_status = N'Churned'
                THEN 1

            WHEN customer_status = N'Stayed'
                THEN 0
        END AS churn_label

    FROM core.CustomerChurn

    WHERE customer_status IN
    (
        N'Stayed',
        N'Churned'
    )
),

TargetDistribution AS
(
    SELECT
        churn_label,
        customer_status,
        COUNT_BIG(*) AS TotalCustomers

    FROM ModelingPopulation

    GROUP BY
        churn_label,
        customer_status
)

SELECT
    churn_label AS ChurnLabel,
    customer_status AS CustomerStatus,
    TotalCustomers,

    CAST(
        100.0 * TotalCustomers /
        NULLIF(SUM(TotalCustomers) OVER (), 0)
        AS DECIMAL(6,2)
    ) AS Percentage

FROM TargetDistribution

ORDER BY
    ChurnLabel;
GO


-- ============================================================================
-- 04. TARGET INTEGRITY VALIDATION
-- ============================================================================
-- Purpose : Verify keys and labels in the proposed modeling population.
-- ============================================================================

WITH ModelingPopulation AS
(
    SELECT
        customer_id,

        CASE
            WHEN customer_status = N'Churned' THEN 1
            WHEN customer_status = N'Stayed' THEN 0
        END AS churn_label

    FROM core.CustomerChurn

    WHERE customer_status IN
    (
        N'Stayed',
        N'Churned'
    )
)

SELECT
    COUNT_BIG(*) AS TotalEligibleCustomers,

    COUNT(DISTINCT customer_id) AS UniqueCustomers,

    SUM(
        CASE
            WHEN customer_id IS NULL
              OR LTRIM(RTRIM(customer_id)) = N''
            THEN 1 ELSE 0
        END
    ) AS MissingCustomerIDs,

    SUM(
        CASE
            WHEN churn_label IS NULL
            THEN 1 ELSE 0
        END
    ) AS MissingTargetLabels,

    SUM(
        CASE
            WHEN churn_label NOT IN (0, 1)
            THEN 1 ELSE 0
        END
    ) AS InvalidTargetLabels

FROM ModelingPopulation;
GO


-- ============================================================================
-- 05. CHURN DISTRIBUTION BY CONTRACT
-- ============================================================================
-- Purpose : Explore the observed relationship between contract type
--           and the binary customer status.
--
-- IMPORTANT:
-- This is descriptive analysis, not evidence of causation.
-- ============================================================================

WITH ContractProfile AS
(
    SELECT
        contract,

        COUNT_BIG(*) AS TotalCustomers,

        SUM(
            CASE
                WHEN customer_status = N'Churned'
                THEN 1 ELSE 0
            END
        ) AS ChurnedCustomers,

        SUM(
            CASE
                WHEN customer_status = N'Stayed'
                THEN 1 ELSE 0
            END
        ) AS StayedCustomers

    FROM core.CustomerChurn

    WHERE customer_status IN
    (
        N'Stayed',
        N'Churned'
    )

    GROUP BY
        contract
)

SELECT
    contract AS ContractType,
    TotalCustomers,
    StayedCustomers,
    ChurnedCustomers,

    CAST(
        100.0 * ChurnedCustomers /
        NULLIF(TotalCustomers, 0)
        AS DECIMAL(6,2)
    ) AS ChurnRatePercentage

FROM ContractProfile

ORDER BY
    ChurnRatePercentage DESC;
GO
