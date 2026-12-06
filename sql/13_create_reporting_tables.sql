/* ============================================================================
   13_create_reporting_tables.sql
   Project: Customer Churn Prediction and Retention Intelligence System
   Database: CustomerChurnDB
   Purpose: Create four reporting tables for the frozen retrospective ML run.

   Verified source metadata:
     reporting schema exists
     ml.ChurnModelingDataset.customer_id: NVARCHAR(20) NOT NULL, primary key
     ml.ChurnModelingDataset.churn_label: TINYINT NOT NULL

   Safety:
     - Does not insert, update, or delete any customer/model data.
     - Does not drop or alter staging, core, or ML tables.
     - Safe to rerun when these reporting tables already exist.
     - Uses a transaction; any DDL error rolls back the transaction.

   Data scopes:
     ModelRuns             : final model metadata and held-out test metrics
     ModelTestPredictions  : held-out test customers only (expected: 1,318)
     FeatureImportance     : training-only permutation importance (18 features)
     ContractChurnSummary  : training-only descriptive statistics (3 categories)

   Important: No foreign key is added from ModelTestPredictions.CustomerID to
   ml.ChurnModelingDataset.customer_id. This preserves historical model-run
   records if the source dataset is rebuilt. CustomerID compatibility and
   source membership will be verified in 14_validate_reporting_data.sql.
   ============================================================================ */

USE [CustomerChurnDB];
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

-- --------------------------------------------------------------------------
-- 01. Verify database prerequisites before any DDL.
-- --------------------------------------------------------------------------

IF SCHEMA_ID(N'reporting') IS NULL
    THROW 51001, 'Schema reporting does not exist. Run 02_create_schemas.sql first.', 1;

IF OBJECT_ID(N'ml.ChurnModelingDataset', N'U') IS NULL
    THROW 51002, 'Source table ml.ChurnModelingDataset does not exist.', 1;

IF NOT EXISTS (
    SELECT 1
    FROM sys.columns AS c
    INNER JOIN sys.types AS t
        ON t.user_type_id = c.user_type_id
    WHERE c.object_id = OBJECT_ID(N'ml.ChurnModelingDataset', N'U')
      AND c.name = N'customer_id'
      AND t.name = N'nvarchar'
      AND c.max_length = 40   -- NVARCHAR(20) = 40 bytes
      AND c.is_nullable = 0
)
    THROW 51003, 'Source customer_id metadata differs from NVARCHAR(20) NOT NULL.', 1;

IF NOT EXISTS (
    SELECT 1
    FROM sys.columns AS c
    INNER JOIN sys.types AS t
        ON t.user_type_id = c.user_type_id
    WHERE c.object_id = OBJECT_ID(N'ml.ChurnModelingDataset', N'U')
      AND c.name = N'churn_label'
      AND t.name = N'tinyint'
      AND c.is_nullable = 0
)
    THROW 51004, 'Source churn_label metadata differs from TINYINT NOT NULL.', 1;

-- Do not silently accept same-named objects of incompatible types.
IF EXISTS (
    SELECT 1
    FROM sys.objects
    WHERE schema_id = SCHEMA_ID(N'reporting')
      AND name IN (
          N'ModelRuns', N'ModelTestPredictions',
          N'FeatureImportance', N'ContractChurnSummary'
      )
      AND type <> 'U'
)
    THROW 51005, 'A reporting object has a reserved table name but is not a user table.', 1;

BEGIN TRY
    BEGIN TRANSACTION;

    -- ----------------------------------------------------------------------
    -- 02. Parent: one row per immutable finalized model run.
    --      RunKey is supplied by the loader and prevents duplicate imports.
    --      NULL ClassWeight represents scikit-learn class_weight=None.
    -- ----------------------------------------------------------------------
    IF OBJECT_ID(N'reporting.ModelRuns', N'U') IS NULL
    BEGIN
        CREATE TABLE [reporting].[ModelRuns]
        (
            [ModelRunID]          INT IDENTITY(1,1) NOT NULL,
            [RunKey]              NVARCHAR(120) NOT NULL,
            [ModelName]           NVARCHAR(100) NOT NULL,
            [SourceDataset]       NVARCHAR(200) NOT NULL,
            [EvaluationScope]     NVARCHAR(40) NOT NULL,
            [TrainingCustomers]   INT NOT NULL,
            [TestCustomers]       INT NOT NULL,
            [NumberOfEstimators]  INT NOT NULL,
            [MaxDepth]            INT NULL,
            [MinSamplesLeaf]      INT NOT NULL,
            [ClassWeight]         NVARCHAR(40) NULL,
            [DecisionThreshold]   DECIMAL(12,10) NOT NULL,
            [TestAccuracy]        DECIMAL(12,10) NOT NULL,
            [TestPrecision]       DECIMAL(12,10) NOT NULL,
            [TestRecall]          DECIMAL(12,10) NOT NULL,
            [TestF1]              DECIMAL(12,10) NOT NULL,
            [TestROCAUC]          DECIMAL(12,10) NOT NULL,
            [TestAP]              DECIMAL(12,10) NOT NULL,
            [TestBrier]           DECIMAL(12,10) NOT NULL,
            [TestLogLoss]         DECIMAL(18,10) NOT NULL,
            [CreatedAtUtc]        DATETIME2(3) NOT NULL
                CONSTRAINT [DF_ModelRuns_CreatedAtUtc] DEFAULT SYSUTCDATETIME(),

            CONSTRAINT [PK_ModelRuns]
                PRIMARY KEY CLUSTERED ([ModelRunID]),
            CONSTRAINT [UQ_ModelRuns_RunKey]
                UNIQUE NONCLUSTERED ([RunKey]),
            CONSTRAINT [CK_ModelRuns_EvaluationScope]
                CHECK ([EvaluationScope] = N'Held-Out Test'),
            CONSTRAINT [CK_ModelRuns_PositiveCounts]
                CHECK ([TrainingCustomers] > 0 AND [TestCustomers] > 0
                       AND [NumberOfEstimators] > 0
                       AND ([MaxDepth] IS NULL OR [MaxDepth] > 0)
                       AND [MinSamplesLeaf] > 0),
            CONSTRAINT [CK_ModelRuns_Threshold]
                CHECK ([DecisionThreshold] > 0 AND [DecisionThreshold] < 1),
            CONSTRAINT [CK_ModelRuns_TestMetrics]
                CHECK ([TestAccuracy] BETWEEN 0 AND 1
                       AND [TestPrecision] BETWEEN 0 AND 1
                       AND [TestRecall] BETWEEN 0 AND 1
                       AND [TestF1] BETWEEN 0 AND 1
                       AND [TestROCAUC] BETWEEN 0 AND 1
                       AND [TestAP] BETWEEN 0 AND 1
                       AND [TestBrier] BETWEEN 0 AND 1
                       AND [TestLogLoss] >= 0)
        );
    END;

    -- ----------------------------------------------------------------------
    -- 03. Test-only prediction records, one customer per model run.
    --      PredictionOutcome is computed to avoid conflicting labels.
    -- ----------------------------------------------------------------------
    IF OBJECT_ID(N'reporting.ModelTestPredictions', N'U') IS NULL
    BEGIN
        CREATE TABLE [reporting].[ModelTestPredictions]
        (
            [ModelRunID]             INT NOT NULL,
            [CustomerID]             NVARCHAR(20) NOT NULL,
            [ActualChurnLabel]       TINYINT NOT NULL,
            [PredictedChurnLabel]    TINYINT NOT NULL,
            [ChurnScore]             DECIMAL(12,10) NOT NULL,
            [PredictionOutcome] AS (
                CASE
                    WHEN [ActualChurnLabel] = 1 AND [PredictedChurnLabel] = 1 THEN N'TP'
                    WHEN [ActualChurnLabel] = 0 AND [PredictedChurnLabel] = 1 THEN N'FP'
                    WHEN [ActualChurnLabel] = 1 AND [PredictedChurnLabel] = 0 THEN N'FN'
                    ELSE N'TN'
                END
            ) PERSISTED,

            CONSTRAINT [PK_ModelTestPredictions]
                PRIMARY KEY CLUSTERED ([ModelRunID], [CustomerID]),
            CONSTRAINT [FK_ModelTestPredictions_ModelRuns]
                FOREIGN KEY ([ModelRunID])
                REFERENCES [reporting].[ModelRuns] ([ModelRunID]),
            CONSTRAINT [CK_ModelTestPredictions_Labels]
                CHECK ([ActualChurnLabel] IN (0, 1)
                       AND [PredictedChurnLabel] IN (0, 1)),
            CONSTRAINT [CK_ModelTestPredictions_Score]
                CHECK ([ChurnScore] BETWEEN 0 AND 1)
        );
    END;

    -- ----------------------------------------------------------------------
    -- 04. Training-only permutation importance, one row per original feature.
    --      Negative importance values are allowed (permutation noise).
    -- ----------------------------------------------------------------------
    IF OBJECT_ID(N'reporting.FeatureImportance', N'U') IS NULL
    BEGIN
        CREATE TABLE [reporting].[FeatureImportance]
        (
            [ModelRunID]     INT NOT NULL,
            [FeatureName]    NVARCHAR(128) NOT NULL,
            [FeatureRank]    INT NOT NULL,
            [APDecreaseMean] DECIMAL(18,10) NOT NULL,
            [APDecreaseStd]  DECIMAL(18,10) NOT NULL,
            [AnalysisScope]  NVARCHAR(20) NOT NULL
                CONSTRAINT [DF_FeatureImportance_AnalysisScope] DEFAULT N'Training',

            CONSTRAINT [PK_FeatureImportance]
                PRIMARY KEY CLUSTERED ([ModelRunID], [FeatureName]),
            CONSTRAINT [UQ_FeatureImportance_Rank]
                UNIQUE NONCLUSTERED ([ModelRunID], [FeatureRank]),
            CONSTRAINT [FK_FeatureImportance_ModelRuns]
                FOREIGN KEY ([ModelRunID])
                REFERENCES [reporting].[ModelRuns] ([ModelRunID]),
            CONSTRAINT [CK_FeatureImportance_Rank]
                CHECK ([FeatureRank] > 0),
            CONSTRAINT [CK_FeatureImportance_Std]
                CHECK ([APDecreaseStd] >= 0),
            CONSTRAINT [CK_FeatureImportance_Scope]
                CHECK ([AnalysisScope] = N'Training')
        );
    END;

    -- ----------------------------------------------------------------------
    -- 05. Training-only aggregate churn by contractual category.
    --      ChurnRate and TrainingShare are fractions between zero and one.
    -- ----------------------------------------------------------------------
    IF OBJECT_ID(N'reporting.ContractChurnSummary', N'U') IS NULL
    BEGIN
        CREATE TABLE [reporting].[ContractChurnSummary]
        (
            [ModelRunID]     INT NOT NULL,
            [ContractType]   NVARCHAR(100) NOT NULL,
            [Customers]      INT NOT NULL,
            [Churned]        INT NOT NULL,
            [Stayed]         INT NOT NULL,
            [ChurnRate]      DECIMAL(12,10) NOT NULL,
            [TrainingShare]  DECIMAL(12,10) NOT NULL,
            [AnalysisScope]  NVARCHAR(20) NOT NULL
                CONSTRAINT [DF_ContractChurnSummary_AnalysisScope] DEFAULT N'Training',

            CONSTRAINT [PK_ContractChurnSummary]
                PRIMARY KEY CLUSTERED ([ModelRunID], [ContractType]),
            CONSTRAINT [FK_ContractChurnSummary_ModelRuns]
                FOREIGN KEY ([ModelRunID])
                REFERENCES [reporting].[ModelRuns] ([ModelRunID]),
            CONSTRAINT [CK_ContractChurnSummary_Counts]
                CHECK ([Customers] > 0 AND [Churned] >= 0
                       AND [Stayed] >= 0
                       AND [Customers] = [Churned] + [Stayed]),
            CONSTRAINT [CK_ContractChurnSummary_Rates]
                CHECK ([ChurnRate] BETWEEN 0 AND 1
                       AND [TrainingShare] BETWEEN 0 AND 1),
            CONSTRAINT [CK_ContractChurnSummary_Scope]
                CHECK ([AnalysisScope] = N'Training')
        );
    END;

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    THROW;
END CATCH;
GO

-- --------------------------------------------------------------------------
-- 06. Read-only post-creation summary. On the first run, all row counts are 0.
-- --------------------------------------------------------------------------
SELECT
    s.name AS SchemaName,
    t.name AS TableName,
    SUM(CASE WHEN p.index_id IN (0, 1) THEN p.rows ELSE 0 END) AS CurrentRows
FROM sys.tables AS t
INNER JOIN sys.schemas AS s
    ON s.schema_id = t.schema_id
INNER JOIN sys.partitions AS p
    ON p.object_id = t.object_id
WHERE s.name = N'reporting'
  AND t.name IN (
      N'ModelRuns', N'ModelTestPredictions',
      N'FeatureImportance', N'ContractChurnSummary'
  )
GROUP BY s.name, t.name
ORDER BY
    CASE t.name
        WHEN N'ModelRuns' THEN 1
        WHEN N'ModelTestPredictions' THEN 2
        WHEN N'FeatureImportance' THEN 3
        WHEN N'ContractChurnSummary' THEN 4
    END;

SELECT COUNT(*) AS ReportingTablesCreated
FROM sys.tables AS t
INNER JOIN sys.schemas AS s
    ON s.schema_id = t.schema_id
WHERE s.name = N'reporting'
  AND t.name IN (
      N'ModelRuns', N'ModelTestPredictions',
      N'FeatureImportance', N'ContractChurnSummary'
  );
GO
