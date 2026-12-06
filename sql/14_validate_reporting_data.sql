/* ============================================================================
   14_validate_reporting_data.sql
   Project : Customer Churn Prediction and Retention Intelligence System
   Database: CustomerChurnDB
   Purpose : Read-only quality checks for the finalized retrospective ML run.

   Run scope:
     ModelRuns            : one frozen model run and final held-out metrics
     ModelTestPredictions : 1,318 held-out customers, with actual labels and scores
     FeatureImportance    : 18 original predictors, training-only
     ContractChurnSummary : 3 contract categories, training-only

   Notes:
     - This script does not write or modify persistent database objects.
     - All checks are scoped to the immutable RunKey below.
     - Small numerical tolerances account for DECIMAL(12,10) score storage.
     - ROC-AUC and Average Precision are recomputed from stored, rounded
       customer scores, with proper treatment of tied scores.
     - Checks against the current source snapshot will fail if the source
       dataset has been rebuilt or changed since this retrospective run.
     - A failure raises a SQL error AFTER the validation result sets print.
   ============================================================================ */

USE [CustomerChurnDB];
GO

SET NOCOUNT ON;

DECLARE @RunKey NVARCHAR(120) = N'telco-churn-rf-retrospective-v1';
DECLARE @Tolerance FLOAT = 0.00005;

-- --------------------------------------------------------------------------
-- 01. Require the four reporting tables and the original modeling source.
-- --------------------------------------------------------------------------
IF OBJECT_ID(N'reporting.ModelRuns', N'U') IS NULL
    THROW 51101, 'Missing table reporting.ModelRuns.', 1;
IF OBJECT_ID(N'reporting.ModelTestPredictions', N'U') IS NULL
    THROW 51102, 'Missing table reporting.ModelTestPredictions.', 1;
IF OBJECT_ID(N'reporting.FeatureImportance', N'U') IS NULL
    THROW 51103, 'Missing table reporting.FeatureImportance.', 1;
IF OBJECT_ID(N'reporting.ContractChurnSummary', N'U') IS NULL
    THROW 51104, 'Missing table reporting.ContractChurnSummary.', 1;
IF OBJECT_ID(N'ml.ChurnModelingDataset', N'U') IS NULL
    THROW 51105, 'Missing source table ml.ChurnModelingDataset.', 1;

DECLARE @ModelRunID INT;
DECLARE @TrainingCustomers INT;
DECLARE @TestCustomers INT;
DECLARE @NumberOfEstimators INT;
DECLARE @MaxDepth INT;
DECLARE @MinSamplesLeaf INT;
DECLARE @DecisionThreshold FLOAT;
DECLARE @StoredAccuracy FLOAT;
DECLARE @StoredPrecision FLOAT;
DECLARE @StoredRecall FLOAT;
DECLARE @StoredF1 FLOAT;
DECLARE @StoredROCAUC FLOAT;
DECLARE @StoredAP FLOAT;
DECLARE @StoredBrier FLOAT;
DECLARE @StoredLogLoss FLOAT;
DECLARE @ModelName NVARCHAR(100);
DECLARE @SourceDataset NVARCHAR(200);
DECLARE @EvaluationScope NVARCHAR(40);
DECLARE @ClassWeight NVARCHAR(40);

IF (SELECT COUNT(*) FROM reporting.ModelRuns WHERE RunKey = @RunKey) <> 1
    THROW 51106, 'Expected exactly one ModelRuns record for the specified RunKey.', 1;

SELECT
    @ModelRunID = ModelRunID,
    @TrainingCustomers = TrainingCustomers,
    @TestCustomers = TestCustomers,
    @NumberOfEstimators = NumberOfEstimators,
    @MaxDepth = MaxDepth,
    @MinSamplesLeaf = MinSamplesLeaf,
    @DecisionThreshold = CONVERT(FLOAT, DecisionThreshold),
    @StoredAccuracy = CONVERT(FLOAT, TestAccuracy),
    @StoredPrecision = CONVERT(FLOAT, TestPrecision),
    @StoredRecall = CONVERT(FLOAT, TestRecall),
    @StoredF1 = CONVERT(FLOAT, TestF1),
    @StoredROCAUC = CONVERT(FLOAT, TestROCAUC),
    @StoredAP = CONVERT(FLOAT, TestAP),
    @StoredBrier = CONVERT(FLOAT, TestBrier),
    @StoredLogLoss = CONVERT(FLOAT, TestLogLoss),
    @ModelName = ModelName,
    @SourceDataset = SourceDataset,
    @EvaluationScope = EvaluationScope,
    @ClassWeight = ClassWeight
FROM reporting.ModelRuns
WHERE RunKey = @RunKey;

DECLARE @Checks TABLE
(
    CheckID INT IDENTITY(1,1) PRIMARY KEY,
    CheckGroup NVARCHAR(70) NOT NULL,
    CheckName NVARCHAR(120) NOT NULL,
    ObservedValue NVARCHAR(120) NOT NULL,
    ExpectedValue NVARCHAR(120) NOT NULL,
    Status VARCHAR(4) NOT NULL
);

-- --------------------------------------------------------------------------
-- 02. Count, identity and metadata checks.
-- --------------------------------------------------------------------------
DECLARE @PredictionCount INT;
DECLARE @DistinctCustomers INT;
DECLARE @FeatureCount INT;
DECLARE @ContractCount INT;
DECLARE @ScopeErrors INT;
DECLARE @InvalidScoreCount INT;
DECLARE @IncorrectThresholdCount INT;
DECLARE @BadSourceMembership INT;
DECLARE @SourceCount INT;
DECLARE @SourceStayed INT;
DECLARE @SourceChurned INT;
DECLARE @TrainingContractCustomers INT;
DECLARE @TrainingContractChurned INT;
DECLARE @TrainingContractStayed INT;
DECLARE @InvalidContractRates INT;
DECLARE @ContractShareTotal FLOAT;
DECLARE @FeatureMinRank INT;
DECLARE @FeatureMaxRank INT;
DECLARE @FeatureDistinctRanks INT;
DECLARE @TopContractFeatureCount INT;

SELECT
    @PredictionCount = COUNT(*),
    @DistinctCustomers = COUNT(DISTINCT CustomerID),
    @InvalidScoreCount = COALESCE(SUM(CASE
        WHEN ActualChurnLabel NOT IN (0,1)
          OR PredictedChurnLabel NOT IN (0,1)
          OR ChurnScore NOT BETWEEN 0 AND 1
        THEN 1 ELSE 0 END), 0),
    @IncorrectThresholdCount = COALESCE(SUM(CASE
        WHEN ABS(CONVERT(FLOAT, ChurnScore) - @DecisionThreshold) > 0.0000000001
         AND PredictedChurnLabel <> CASE
             WHEN CONVERT(FLOAT, ChurnScore) >= @DecisionThreshold THEN 1 ELSE 0 END
        THEN 1 ELSE 0 END), 0)
FROM reporting.ModelTestPredictions
WHERE ModelRunID = @ModelRunID;

SELECT
    @FeatureCount = COUNT(*),
    @FeatureMinRank = MIN(FeatureRank),
    @FeatureMaxRank = MAX(FeatureRank),
    @FeatureDistinctRanks = COUNT(DISTINCT FeatureRank),
    @ScopeErrors = COALESCE(SUM(CASE WHEN AnalysisScope <> N'Training'
                                   THEN 1 ELSE 0 END), 0)
FROM reporting.FeatureImportance
WHERE ModelRunID = @ModelRunID;

SELECT @TopContractFeatureCount = COUNT(*)
FROM reporting.FeatureImportance
WHERE ModelRunID = @ModelRunID
  AND FeatureName = N'contract'
  AND FeatureRank = 1;

SELECT
    @ContractCount = COUNT(*),
    @TrainingContractCustomers = COALESCE(SUM(Customers),0),
    @TrainingContractChurned = COALESCE(SUM(Churned),0),
    @TrainingContractStayed = COALESCE(SUM(Stayed),0),
    @ContractShareTotal = COALESCE(SUM(CONVERT(FLOAT,TrainingShare)),0),
    @InvalidContractRates = COALESCE(SUM(CASE
        WHEN AnalysisScope <> N'Training'
          OR Customers <> Churned + Stayed
          OR ABS(CONVERT(FLOAT,ChurnRate) -
                 CONVERT(FLOAT,Churned)/NULLIF(Customers,0)) > 0.0000001
          OR ABS(CONVERT(FLOAT,TrainingShare) -
                 CONVERT(FLOAT,Customers)/NULLIF(@TrainingCustomers,0)) > 0.0000001
        THEN 1 ELSE 0 END),0)
FROM reporting.ContractChurnSummary
WHERE ModelRunID = @ModelRunID;

SELECT
    @SourceCount = COUNT(*),
    @SourceStayed = SUM(CASE WHEN churn_label = 0 THEN 1 ELSE 0 END),
    @SourceChurned = SUM(CASE WHEN churn_label = 1 THEN 1 ELSE 0 END)
FROM ml.ChurnModelingDataset;

SELECT @BadSourceMembership = COUNT(*)
FROM reporting.ModelTestPredictions AS p
LEFT JOIN ml.ChurnModelingDataset AS s
    ON s.customer_id = p.CustomerID
WHERE p.ModelRunID = @ModelRunID
  AND (s.customer_id IS NULL OR s.churn_label <> p.ActualChurnLabel);

INSERT INTO @Checks (CheckGroup, CheckName, ObservedValue, ExpectedValue, Status)
VALUES
(N'Metadata', N'Algorithm', COALESCE(@ModelName, N'NULL'), N'Random Forest',
 CASE WHEN @ModelName = N'Random Forest' THEN 'PASS' ELSE 'FAIL' END),
(N'Metadata', N'Source dataset', COALESCE(@SourceDataset, N'NULL'), N'ml.ChurnModelingDataset',
 CASE WHEN @SourceDataset = N'ml.ChurnModelingDataset' THEN 'PASS' ELSE 'FAIL' END),
(N'Metadata', N'Evaluation population', COALESCE(@EvaluationScope, N'NULL'), N'Held-Out Test',
 CASE WHEN @EvaluationScope = N'Held-Out Test' THEN 'PASS' ELSE 'FAIL' END),
(N'Metadata', N'Training count', CONVERT(NVARCHAR(120),@TrainingCustomers), N'5271',
 CASE WHEN @TrainingCustomers = 5271 THEN 'PASS' ELSE 'FAIL' END),
(N'Metadata', N'Test count', CONVERT(NVARCHAR(120),@TestCustomers), N'1318',
 CASE WHEN @TestCustomers = 1318 THEN 'PASS' ELSE 'FAIL' END),
(N'Metadata', N'Number of trees', CONVERT(NVARCHAR(120),@NumberOfEstimators), N'200',
 CASE WHEN @NumberOfEstimators = 200 THEN 'PASS' ELSE 'FAIL' END),
(N'Metadata', N'Maximum depth', CONVERT(NVARCHAR(120),@MaxDepth), N'8',
 CASE WHEN @MaxDepth = 8 THEN 'PASS' ELSE 'FAIL' END),
(N'Metadata', N'Minimum leaf size', CONVERT(NVARCHAR(120),@MinSamplesLeaf), N'5',
 CASE WHEN @MinSamplesLeaf = 5 THEN 'PASS' ELSE 'FAIL' END),
(N'Metadata', N'Class weight', COALESCE(@ClassWeight,N'NULL'), N'NULL',
 CASE WHEN @ClassWeight IS NULL THEN 'PASS' ELSE 'FAIL' END),
(N'Metadata', N'Decision threshold', CONVERT(NVARCHAR(120),@DecisionThreshold), N'0.4',
 CASE WHEN ABS(@DecisionThreshold - 0.4) < 0.0000001 THEN 'PASS' ELSE 'FAIL' END),
(N'Counts', N'Test prediction rows', CONVERT(NVARCHAR(120),@PredictionCount), N'1318',
 CASE WHEN @PredictionCount = 1318 THEN 'PASS' ELSE 'FAIL' END),
(N'Counts', N'Distinct test customers', CONVERT(NVARCHAR(120),@DistinctCustomers), N'1318',
 CASE WHEN @DistinctCustomers = 1318 THEN 'PASS' ELSE 'FAIL' END),
(N'Counts', N'Feature importance rows', CONVERT(NVARCHAR(120),@FeatureCount), N'18',
 CASE WHEN @FeatureCount = 18 THEN 'PASS' ELSE 'FAIL' END),
(N'Counts', N'Contract summary rows', CONVERT(NVARCHAR(120),@ContractCount), N'3',
 CASE WHEN @ContractCount = 3 THEN 'PASS' ELSE 'FAIL' END),
(N'Integrity', N'Invalid labels or scores', CONVERT(NVARCHAR(120),@InvalidScoreCount), N'0',
 CASE WHEN @InvalidScoreCount = 0 THEN 'PASS' ELSE 'FAIL' END),
(N'Integrity', N'Prediction-threshold disagreement', CONVERT(NVARCHAR(120),@IncorrectThresholdCount), N'0',
 CASE WHEN @IncorrectThresholdCount = 0 THEN 'PASS' ELSE 'FAIL' END),
(N'Integrity', N'Customer ID / source label differences', CONVERT(NVARCHAR(120),@BadSourceMembership), N'0',
 CASE WHEN @BadSourceMembership = 0 THEN 'PASS' ELSE 'FAIL' END),
(N'Source', N'Source customer count', CONVERT(NVARCHAR(120),@SourceCount), N'6589',
 CASE WHEN @SourceCount = 6589 THEN 'PASS' ELSE 'FAIL' END),
(N'Source', N'Stayed in source', CONVERT(NVARCHAR(120),@SourceStayed), N'4720',
 CASE WHEN @SourceStayed = 4720 THEN 'PASS' ELSE 'FAIL' END),
(N'Source', N'Churned in source', CONVERT(NVARCHAR(120),@SourceChurned), N'1869',
 CASE WHEN @SourceChurned = 1869 THEN 'PASS' ELSE 'FAIL' END),
(N'Training', N'Feature ranks 1-18',
  CONCAT(@FeatureMinRank,N'..',@FeatureMaxRank,N' / distinct=',@FeatureDistinctRanks),
  N'1..18 / distinct=18',
  CASE WHEN @FeatureMinRank=1 AND @FeatureMaxRank=18 AND @FeatureDistinctRanks=18
       THEN 'PASS' ELSE 'FAIL' END),
(N'Training', N'Feature scope errors', CONVERT(NVARCHAR(120),@ScopeErrors), N'0',
 CASE WHEN @ScopeErrors=0 THEN 'PASS' ELSE 'FAIL' END),
(N'Training', N'Contract is highest-ranked feature',
  CONVERT(NVARCHAR(120),@TopContractFeatureCount), N'1',
 CASE WHEN @TopContractFeatureCount = 1 THEN 'PASS' ELSE 'FAIL' END),
(N'Training', N'Contract customer total', CONVERT(NVARCHAR(120),@TrainingContractCustomers), N'5271',
 CASE WHEN @TrainingContractCustomers = 5271 THEN 'PASS' ELSE 'FAIL' END),
(N'Training', N'Contract churned total', CONVERT(NVARCHAR(120),@TrainingContractChurned), N'1495',
 CASE WHEN @TrainingContractChurned = 1495 THEN 'PASS' ELSE 'FAIL' END),
(N'Training', N'Contract stayed total', CONVERT(NVARCHAR(120),@TrainingContractStayed), N'3776',
 CASE WHEN @TrainingContractStayed = 3776 THEN 'PASS' ELSE 'FAIL' END),
(N'Training', N'Contract category/rate/scope errors', CONVERT(NVARCHAR(120),@InvalidContractRates), N'0',
 CASE WHEN @InvalidContractRates = 0 THEN 'PASS' ELSE 'FAIL' END),
(N'Training', N'Contract shares sum to one', CONVERT(NVARCHAR(120),@ContractShareTotal), N'1',
 CASE WHEN ABS(@ContractShareTotal - 1.0) < 0.0000001 THEN 'PASS' ELSE 'FAIL' END);

-- --------------------------------------------------------------------------
-- 03. Reconstruct the held-out confusion matrix from stored labels.
-- --------------------------------------------------------------------------
DECLARE @TN INT, @FP INT, @FN INT, @TP INT;
DECLARE @ActualStayed INT, @ActualChurned INT;

SELECT
    @TN = COALESCE(SUM(CASE WHEN ActualChurnLabel=0 AND PredictedChurnLabel=0 THEN 1 ELSE 0 END),0),
    @FP = COALESCE(SUM(CASE WHEN ActualChurnLabel=0 AND PredictedChurnLabel=1 THEN 1 ELSE 0 END),0),
    @FN = COALESCE(SUM(CASE WHEN ActualChurnLabel=1 AND PredictedChurnLabel=0 THEN 1 ELSE 0 END),0),
    @TP = COALESCE(SUM(CASE WHEN ActualChurnLabel=1 AND PredictedChurnLabel=1 THEN 1 ELSE 0 END),0),
    @ActualStayed = COALESCE(SUM(CASE WHEN ActualChurnLabel=0 THEN 1 ELSE 0 END),0),
    @ActualChurned = COALESCE(SUM(CASE WHEN ActualChurnLabel=1 THEN 1 ELSE 0 END),0)
FROM reporting.ModelTestPredictions
WHERE ModelRunID = @ModelRunID;

INSERT INTO @Checks (CheckGroup, CheckName, ObservedValue, ExpectedValue, Status)
VALUES
(N'Confusion',N'True negatives',CONVERT(NVARCHAR(120),@TN),N'794',
 CASE WHEN @TN=794 THEN 'PASS' ELSE 'FAIL' END),
(N'Confusion',N'False positives',CONVERT(NVARCHAR(120),@FP),N'150',
 CASE WHEN @FP=150 THEN 'PASS' ELSE 'FAIL' END),
(N'Confusion',N'False negatives',CONVERT(NVARCHAR(120),@FN),N'95',
 CASE WHEN @FN=95 THEN 'PASS' ELSE 'FAIL' END),
(N'Confusion',N'True positives',CONVERT(NVARCHAR(120),@TP),N'279',
 CASE WHEN @TP=279 THEN 'PASS' ELSE 'FAIL' END),
(N'Confusion',N'Test Stayed population',CONVERT(NVARCHAR(120),@ActualStayed),N'944',
 CASE WHEN @ActualStayed=944 THEN 'PASS' ELSE 'FAIL' END),
(N'Confusion',N'Test Churned population',CONVERT(NVARCHAR(120),@ActualChurned),N'374',
 CASE WHEN @ActualChurned=374 THEN 'PASS' ELSE 'FAIL' END);

-- --------------------------------------------------------------------------
-- 04. Independently recompute all final metrics from stored test results.
--      Average Precision follows a stepwise precision-recall definition.
--      ROC-AUC uses pair concordance, including half-credit for tied scores.
-- --------------------------------------------------------------------------
DECLARE @CalculatedAccuracy FLOAT =
    CONVERT(FLOAT,@TN+@TP)/NULLIF(@PredictionCount,0);
DECLARE @CalculatedPrecision FLOAT =
    CONVERT(FLOAT,@TP)/NULLIF(@TP+@FP,0);
DECLARE @CalculatedRecall FLOAT =
    CONVERT(FLOAT,@TP)/NULLIF(@TP+@FN,0);
DECLARE @CalculatedF1 FLOAT =
    CONVERT(FLOAT,2*@TP)/NULLIF(2*@TP+@FP+@FN,0);
DECLARE @CalculatedBrier FLOAT;
DECLARE @CalculatedLogLoss FLOAT;
DECLARE @CalculatedAP FLOAT;
DECLARE @CalculatedROCAUC FLOAT;

SELECT
    @CalculatedBrier = AVG(POWER(
        CONVERT(FLOAT,ChurnScore) - CONVERT(FLOAT,ActualChurnLabel), 2.0
    )),
    @CalculatedLogLoss = AVG(
        CASE WHEN ActualChurnLabel = 1 THEN
            -LOG(CASE
                WHEN CONVERT(FLOAT,ChurnScore) <= 1.0E-15 THEN 1.0E-15
                WHEN CONVERT(FLOAT,ChurnScore) >= 1.0 - 1.0E-15 THEN 1.0 - 1.0E-15
                ELSE CONVERT(FLOAT,ChurnScore) END)
        ELSE
            -LOG(1.0 - CASE
                WHEN CONVERT(FLOAT,ChurnScore) <= 1.0E-15 THEN 1.0E-15
                WHEN CONVERT(FLOAT,ChurnScore) >= 1.0 - 1.0E-15 THEN 1.0 - 1.0E-15
                ELSE CONVERT(FLOAT,ChurnScore) END)
        END
    )
FROM reporting.ModelTestPredictions
WHERE ModelRunID = @ModelRunID;

;WITH ScoreGroups AS
(
    SELECT
        ChurnScore,
        SUM(CASE WHEN ActualChurnLabel=1 THEN 1 ELSE 0 END) AS Positives,
        SUM(CASE WHEN ActualChurnLabel=0 THEN 1 ELSE 0 END) AS Negatives
    FROM reporting.ModelTestPredictions
    WHERE ModelRunID = @ModelRunID
    GROUP BY ChurnScore
),
RunningScores AS
(
    SELECT
        ChurnScore, Positives, Negatives,
        SUM(Positives) OVER
          (ORDER BY ChurnScore DESC ROWS UNBOUNDED PRECEDING) AS CumulativePositives,
        SUM(Negatives) OVER
          (ORDER BY ChurnScore DESC ROWS UNBOUNDED PRECEDING) AS CumulativeNegatives
    FROM ScoreGroups
)
SELECT
    @CalculatedAP = SUM(
        (CONVERT(FLOAT,Positives)/NULLIF(@ActualChurned,0))
        * (CONVERT(FLOAT,CumulativePositives)/
           NULLIF(CumulativePositives+CumulativeNegatives,0))
    ),
    @CalculatedROCAUC = SUM(
        CONVERT(FLOAT,Positives)
        * (@ActualStayed - CumulativeNegatives + 0.5*Negatives)
    ) / NULLIF(CONVERT(FLOAT,@ActualStayed)*@ActualChurned,0)
FROM RunningScores;

DECLARE @ComparedMetrics TABLE
(
    MetricName NVARCHAR(60),
    StoredValue FLOAT,
    CalculatedValue FLOAT
);

INSERT INTO @ComparedMetrics (MetricName, StoredValue, CalculatedValue)
VALUES
    (N'Accuracy', @StoredAccuracy, @CalculatedAccuracy),
    (N'Precision', @StoredPrecision, @CalculatedPrecision),
    (N'Recall', @StoredRecall, @CalculatedRecall),
    (N'F1', @StoredF1, @CalculatedF1),
    (N'ROC-AUC', @StoredROCAUC, @CalculatedROCAUC),
    (N'Average Precision', @StoredAP, @CalculatedAP),
    (N'Brier Score', @StoredBrier, @CalculatedBrier),
    (N'Log Loss', @StoredLogLoss, @CalculatedLogLoss);

INSERT INTO @Checks (CheckGroup, CheckName, ObservedValue, ExpectedValue, Status)
SELECT
    N'Metrics',
    MetricName,
    COALESCE(CONVERT(NVARCHAR(120),CAST(CalculatedValue AS DECIMAL(18,10))), N'NULL'),
    COALESCE(CONVERT(NVARCHAR(120),CAST(StoredValue AS DECIMAL(18,10))), N'NULL'),
    CASE WHEN CalculatedValue IS NOT NULL AND StoredValue IS NOT NULL
              AND ABS(CalculatedValue-StoredValue) <= @Tolerance
         THEN 'PASS' ELSE 'FAIL' END
FROM @ComparedMetrics;

-- --------------------------------------------------------------------------
-- 05. Present auditable results before raising any validation error.
-- --------------------------------------------------------------------------
SELECT
    @ModelRunID AS ModelRunID,
    @RunKey AS RunKey,
    @ModelName AS ModelName,
    @DecisionThreshold AS DecisionThreshold,
    @TrainingCustomers AS TrainingCustomers,
    @TestCustomers AS TestCustomers;

SELECT
    CheckGroup,
    CheckName,
    ObservedValue,
    ExpectedValue,
    Status
FROM @Checks
ORDER BY CheckID;

SELECT
    MetricName,
    CAST(StoredValue AS DECIMAL(18,10)) AS StoredValue,
    CAST(CalculatedValue AS DECIMAL(18,10)) AS CalculatedValue,
    CAST(CalculatedValue - StoredValue AS DECIMAL(18,10)) AS Difference
FROM @ComparedMetrics;

SELECT
    COUNT(*) AS TotalChecks,
    SUM(CASE WHEN Status='PASS' THEN 1 ELSE 0 END) AS PassedChecks,
    SUM(CASE WHEN Status='FAIL' THEN 1 ELSE 0 END) AS FailedChecks
FROM @Checks;

IF EXISTS (SELECT 1 FROM @Checks WHERE Status='FAIL')
    THROW 51150, 'SQL reporting validation FAILED. Review the check results; no data was changed.', 1;

PRINT 'SQL REPORTING VALIDATION PASSED — all checks succeeded; no data was changed.';
GO
