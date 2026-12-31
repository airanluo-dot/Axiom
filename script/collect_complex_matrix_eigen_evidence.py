#!/usr/bin/env python3
"""Preserve exact source, original failures and nonreal eigenspectrum results."""
import base64
import hashlib
import json
import os
import subprocess
import xml.etree.ElementTree as ET
from release_gate import source_fingerprint
from test_formula_context_reference import git_metadata
from version import ROOT

OUTPUT = ROOT / 'artifacts/complex-matrix-eigen'
EXPECTED_IDS = set([
  "AxiomAutomationTests.ComplexMatrixEigenTests.testBareEngineReturnsPairedDefectiveSpectrumWithoutInventingBasis",
  "AxiomAutomationTests.ComplexMatrixEigenTests.testCancellationIsNotReplacedByNumericalFailure",
  "AxiomAutomationTests.ComplexMatrixEigenTests.testCubicAndQuarticSpectraUseAllAlgebraicMultiplicities",
  "AxiomAutomationTests.ComplexMatrixEigenTests.testDistinctExactEigenvaluesCannotCollapseIntoFalseMultiplicity",
  "AxiomAutomationTests.ComplexMatrixEigenTests.testHermitianQuadraticRootsAndComplexRightVectors",
  "AxiomAutomationTests.ComplexMatrixEigenTests.testInstalledEngineUsesTheSameExactAlgebraicSpectrum",
  "AxiomAutomationTests.ComplexMatrixEigenTests.testLargeCancellationRetainsTinyNonzeroRoot",
  "AxiomAutomationTests.ComplexMatrixEigenTests.testNonsquareAndBoundedDenseWorkRemainDistinctErrors",
  "AxiomAutomationTests.ComplexMatrixEigenTests.testNonzeroRootsNeverSilentlyUnderflowOrOverflow",
  "AxiomAutomationTests.ComplexMatrixEigenTests.testOriginalDiagonalSignedZeroIsRetained",
  "AxiomAutomationTests.ComplexMatrixEigenTests.testPublicMaximumDimensionDoesNotAllocateUnrequestedVectors",
  "AxiomAutomationTests.ComplexMatrixEigenTests.testRealEigenBackendAndExactMatrixArithmeticRemainUnchanged",
  "AxiomAutomationTests.ComplexMatrixEigenTests.testRepeatedSemisimpleSpectrumKeepsIndependentDirections",
  "AxiomAutomationTests.ComplexMatrixEigenTests.testRequestedToleranceDoesNotBecomeAFloatingPointFloor",
  "AxiomAutomationTests.ComplexMatrixEigenTests.testSmallestRightVectorComponentSurvivesProjection",
  "AxiomAutomationTests.ComplexMatrixEigenTests.testUnrequestedVectorUnderflowDoesNotHideRepresentableEigenvalues",
  "AxiomAutomationTests.ComplexMatrixEigenTests.testUserFunctionBuiltinQualificationAndUnselectedBranches",
  "AxiomAutomationTests.ComplexMatrixEigenTests.testWideExactDiagonalRatioAvoidsLegacyLocalABISizeLimit",
  "AxiomAutomationTests.ComplexMatrixInverseBoundaryTests.testLargeExactRatiosDoNotInheritTheOld4096ByteProjectionLimit",
  "AxiomAutomationTests.ComplexMatrixInverseBoundaryTests.testToleranceChecksRoundedResidualWithoutChangingExactRank",
  "AxiomAutomationTests.ComplexMatrixInverseTests.testCancellationRemainsCancellation",
  "AxiomAutomationTests.ComplexMatrixInverseTests.testExactRealCellsAreNotProjectedBeforeComplexInversion",
  "AxiomAutomationTests.ComplexMatrixInverseTests.testExpandedDenseWorkBudgetIsReportedExplicitly",
  "AxiomAutomationTests.ComplexMatrixInverseTests.testExtremeFiniteComponentsAndSmallestNonzeroComponent",
  "AxiomAutomationTests.ComplexMatrixInverseTests.testNondiagonalAndDenseGaussianRationalInverses",
  "AxiomAutomationTests.ComplexMatrixInverseTests.testOriginalMaximumDimensionIsNotHalvedByInternalRealBlocks",
  "AxiomAutomationTests.ComplexMatrixInverseTests.testScalarAndComplexDiagonalInverses",
  "AxiomAutomationTests.ComplexMatrixInverseTests.testScalarZeroOrientationsAreRetainedWhereDefinedByTheInput",
  "AxiomAutomationTests.ComplexMatrixInverseTests.testSingularDimensionsAndRepresentabilityHaveDistinctErrors",
  "AxiomAutomationTests.ComplexMatrixInverseTests.testStructuredOperationPowersAndUserFunctionsShareTheInverse",
  "AxiomAutomationTests.ComplexMatrixInverseTests.testUnselectedSingularBranchIsNotEvaluated",
  "AxiomAutomationTests.ComplexMatrixRREFTests.testBareEngineReducesOriginalRankDeficientRectangle",
  "AxiomAutomationTests.ComplexMatrixRREFTests.testCancellationRemainsCancellation",
  "AxiomAutomationTests.ComplexMatrixRREFTests.testDenseWorkLimitIsAResourceError",
  "AxiomAutomationTests.ComplexMatrixRREFTests.testDifferentExactRowDenominatorsDisappearWithoutChangingRREF",
  "AxiomAutomationTests.ComplexMatrixRREFTests.testExactRankDoesNotDiscardTinyNonzeroComplexPivot",
  "AxiomAutomationTests.ComplexMatrixRREFTests.testInstalledEngineReducesOriginalRankDeficientRectangle",
  "AxiomAutomationTests.ComplexMatrixRREFTests.testNonzeroProjectionOverflowAndUnderflowAreExplicit",
  "AxiomAutomationTests.ComplexMatrixRREFTests.testOtherUnimplementedComplexOperationsRemainExplicit",
  "AxiomAutomationTests.ComplexMatrixRREFTests.testPublicMaximumDimensionRemainsAvailableForThinMatrices",
  "AxiomAutomationTests.ComplexMatrixRREFTests.testRealExactAndNumericalRREFSemanticsRemainUnchanged",
  "AxiomAutomationTests.ComplexMatrixRREFTests.testRowSwapsAndLeadingZeroColumnsKeepCanonicalPivots",
  "AxiomAutomationTests.ComplexMatrixRREFTests.testSmallestNonzeroFinalComponentIsRetained",
  "AxiomAutomationTests.ComplexMatrixRREFTests.testToleranceChecksRoundedReconstructionWithoutChangingRank",
  "AxiomAutomationTests.ComplexMatrixRREFTests.testUserOverrideBuiltinQualificationAndLazyBranches",
  "AxiomAutomationTests.ComplexMatrixRREFTests.testWideExactRatioRetainsAnOtherwiseLostPivot",
  "AxiomAutomationTests.ComplexMatrixSpaceTests.testBareEngineSharesFiveOriginalSpaceOperations",
  "AxiomAutomationTests.ComplexMatrixSpaceTests.testCancellationRemainsCancellation",
  "AxiomAutomationTests.ComplexMatrixSpaceTests.testDenseWorkAndToleranceErrorsRemainDistinct",
  "AxiomAutomationTests.ComplexMatrixSpaceTests.testExactComplexRankDoesNotDiscardTinyNonzeroPivot",
  "AxiomAutomationTests.ComplexMatrixSpaceTests.testFullRankSquareReturnsEmptyRightAndLeftBases",
  "AxiomAutomationTests.ComplexMatrixSpaceTests.testIndependentTallBasisHasCanonicalRowsColumnsAndFreeCoordinates",
  "AxiomAutomationTests.ComplexMatrixSpaceTests.testInstalledEngineSharesFiveOriginalSpaceOperations",
  "AxiomAutomationTests.ComplexMatrixSpaceTests.testLeftNullspaceUsesTransposeWithoutConjugation",
  "AxiomAutomationTests.ComplexMatrixSpaceTests.testNamedOverridesBuiltinsStructuredCallsAndLaziness",
  "AxiomAutomationTests.ComplexMatrixSpaceTests.testOriginalColumnsRetainExactFractionsAndSignedZeros",
  "AxiomAutomationTests.ComplexMatrixSpaceTests.testPublicMaximumThinShapesRemainAvailableForRequestedResults",
  "AxiomAutomationTests.ComplexMatrixSpaceTests.testRankAndOriginalColumnSelectionAvoidUnrequestedProjection",
  "AxiomAutomationTests.ComplexMatrixSpaceTests.testRealExactAndApproximateSpaceSemanticsRemainUnchanged",
  "AxiomAutomationTests.ComplexMatrixSpaceTests.testRequestedBasisRejectsNonzeroOverflowAndUnderflow",
  "AxiomAutomationTests.ComplexMatrixSpaceTests.testRoundedKernelAndRowBasisHonorRequestedTolerance",
  "AxiomAutomationTests.ComplexMatrixSpaceTests.testWideExactRatiosDetermineRankAndStayInOriginalColumns",
  "AxiomAutomationTests.MatrixBridgeTests.testApproximateBackendKeepsScaledRowsAndTypedOutput",
  "AxiomAutomationTests.MatrixBridgeTests.testApproximateNullspaceReturnsIndependentColumnBasis",
  "AxiomAutomationTests.MatrixBridgeTests.testComplexEigenvectorsAreTypedColumnsPairedWithEigenvalues",
  "AxiomAutomationTests.MatrixBridgeTests.testComplexInverseKeepsImaginaryPartsAndUnimplementedEigenStillRejects",
  "AxiomAutomationTests.MatrixBridgeTests.testDocumentAndAgentEvaluationShareTypedMatrixMultiplication",
  "AxiomAutomationTests.MatrixBridgeTests.testInstallingBackendPreservesExactDeterminantAndInverse",
  "AxiomAutomationTests.MatrixBridgeTests.testNativeSVDAndPseudoinverseReturnTypedResults",
  "AxiomAutomationTests.MatrixExpressionTests.testExactLinearSystemsDistinguishUniqueInfiniteAndInconsistent",
  "AxiomAutomationTests.MatrixExpressionTests.testMathMLAndLaTeXMatrixRoundtripKeepsMatrixSemantics",
  "AxiomAutomationTests.MatrixExpressionTests.testProfessionalPrecisionRetainsTypedMatricesAndLazyScalarDependencies",
  "AxiomAutomationTests.MatrixExpressionTests.testSourceMatrixToolsPreserveFractionsAndTheirArithmeticLabel",
  "AxiomAutomationTests.UnifiedComplexMatrixInverseTests.testBareAndInstalledEnginesShareRoundedResidualValidation",
  "AxiomAutomationTests.UnifiedComplexMatrixInverseTests.testBareEngineRetainsWideExactRationalComponents",
  "AxiomAutomationTests.UnifiedComplexMatrixInverseTests.testDenseGaussianWorkRangeHasIndependentClosedForm",
  "AxiomAutomationTests.UnifiedComplexMatrixInverseTests.testPermutedMaximumDimensionRetainsReciprocalZeroOrientation",
  "AxiomMathTests.ComplexInverseToleranceTests.testExactlyRepresentedSubnormalSurvivesStrictTolerance",
  "AxiomMathTests.ComplexInverseToleranceTests.testInconclusiveEntryBoundUsesActualTwoSidedResidual",
  "AxiomMathTests.ComplexInverseToleranceTests.testRoundedUnitFractionHonorsBothSidesOfItsResidual",
  "AxiomMathTests.GaussianDeterminantTests.testConcurrentIndependentDenseDeterminants",
  "AxiomMathTests.GaussianDeterminantTests.testNonrepresentableIntermediatesCancelExactly",
  "AxiomMathTests.GaussianDeterminantTests.testRealFractionsSurviveUntilTheFinalProjection",
  "AxiomMathTests.GaussianDeterminantTests.testScalarSignAndRepresentableSubnormalSurvive",
  "AxiomMathTests.GaussianDeterminantTests.testTriangularMatrixAboveDenseLimitRetainsItsProduct",
  "AxiomMathTests.GaussianInverseScalingTests.testDenseInversePreservesDifferencesThatWouldDisappearInBinary64",
  "AxiomMathTests.GaussianInverseScalingTests.testInverseRestoresDifferentRowScalesOnOutputColumns",
  "AxiomMathTests.GaussianInverseScalingTests.testPermutedScalarExactReciprocalKeepsSignedZero",
  "AxiomNumericsTests.MatrixRangeReplayTests.testCancellationReachesOriginalInputReplay",
  "AxiomNumericsTests.MatrixRangeReplayTests.testExactReplayKeepsRelativePivotAndConsistencyThresholds",
  "AxiomNumericsTests.MatrixRangeReplayTests.testInconsistencyIsDecidedBeforeProjectingUnrepresentableCoordinates",
  "AxiomNumericsTests.MatrixRangeReplayTests.testRestorationIsOnlyRequiredForRequestedCoordinates",
  "AxiomNumericsTests.MatrixRangeReplayTests.testRestoredSmallestCoordinateSurvivesAndUnrepresentableCoordinatesFail",
  "AxiomNumericsTests.MatrixRangeReplayTests.testRetainsOffDiagonalInformationBeforeRestoringUnits",
  "AxiomNumericsTests.SmallEigenTests.testIndependentClosedFormEigenvaluesAndNormalizedVectors",
  "AxiomNumericsTests.SmallEigenTests.testOriginalNonzeroDiagonalRootsAndStructuredCancellation"
])
RETAINED_IDS = set([
  "AxiomAutomationTests.ComplexMatrixInverseBoundaryTests.testLargeExactRatiosDoNotInheritTheOld4096ByteProjectionLimit",
  "AxiomAutomationTests.ComplexMatrixInverseBoundaryTests.testToleranceChecksRoundedResidualWithoutChangingExactRank",
  "AxiomAutomationTests.ComplexMatrixInverseTests.testCancellationRemainsCancellation",
  "AxiomAutomationTests.ComplexMatrixInverseTests.testExactRealCellsAreNotProjectedBeforeComplexInversion",
  "AxiomAutomationTests.ComplexMatrixInverseTests.testExpandedDenseWorkBudgetIsReportedExplicitly",
  "AxiomAutomationTests.ComplexMatrixInverseTests.testExtremeFiniteComponentsAndSmallestNonzeroComponent",
  "AxiomAutomationTests.ComplexMatrixInverseTests.testNondiagonalAndDenseGaussianRationalInverses",
  "AxiomAutomationTests.ComplexMatrixInverseTests.testOriginalMaximumDimensionIsNotHalvedByInternalRealBlocks",
  "AxiomAutomationTests.ComplexMatrixInverseTests.testScalarAndComplexDiagonalInverses",
  "AxiomAutomationTests.ComplexMatrixInverseTests.testScalarZeroOrientationsAreRetainedWhereDefinedByTheInput",
  "AxiomAutomationTests.ComplexMatrixInverseTests.testSingularDimensionsAndRepresentabilityHaveDistinctErrors",
  "AxiomAutomationTests.ComplexMatrixInverseTests.testStructuredOperationPowersAndUserFunctionsShareTheInverse",
  "AxiomAutomationTests.ComplexMatrixInverseTests.testUnselectedSingularBranchIsNotEvaluated",
  "AxiomAutomationTests.ComplexMatrixRREFTests.testBareEngineReducesOriginalRankDeficientRectangle",
  "AxiomAutomationTests.ComplexMatrixRREFTests.testCancellationRemainsCancellation",
  "AxiomAutomationTests.ComplexMatrixRREFTests.testDenseWorkLimitIsAResourceError",
  "AxiomAutomationTests.ComplexMatrixRREFTests.testDifferentExactRowDenominatorsDisappearWithoutChangingRREF",
  "AxiomAutomationTests.ComplexMatrixRREFTests.testExactRankDoesNotDiscardTinyNonzeroComplexPivot",
  "AxiomAutomationTests.ComplexMatrixRREFTests.testInstalledEngineReducesOriginalRankDeficientRectangle",
  "AxiomAutomationTests.ComplexMatrixRREFTests.testNonzeroProjectionOverflowAndUnderflowAreExplicit",
  "AxiomAutomationTests.ComplexMatrixRREFTests.testOtherUnimplementedComplexOperationsRemainExplicit",
  "AxiomAutomationTests.ComplexMatrixRREFTests.testPublicMaximumDimensionRemainsAvailableForThinMatrices",
  "AxiomAutomationTests.ComplexMatrixRREFTests.testRealExactAndNumericalRREFSemanticsRemainUnchanged",
  "AxiomAutomationTests.ComplexMatrixRREFTests.testRowSwapsAndLeadingZeroColumnsKeepCanonicalPivots",
  "AxiomAutomationTests.ComplexMatrixRREFTests.testSmallestNonzeroFinalComponentIsRetained",
  "AxiomAutomationTests.ComplexMatrixRREFTests.testToleranceChecksRoundedReconstructionWithoutChangingRank",
  "AxiomAutomationTests.ComplexMatrixRREFTests.testUserOverrideBuiltinQualificationAndLazyBranches",
  "AxiomAutomationTests.ComplexMatrixRREFTests.testWideExactRatioRetainsAnOtherwiseLostPivot",
  "AxiomAutomationTests.ComplexMatrixSpaceTests.testBareEngineSharesFiveOriginalSpaceOperations",
  "AxiomAutomationTests.ComplexMatrixSpaceTests.testCancellationRemainsCancellation",
  "AxiomAutomationTests.ComplexMatrixSpaceTests.testDenseWorkAndToleranceErrorsRemainDistinct",
  "AxiomAutomationTests.ComplexMatrixSpaceTests.testExactComplexRankDoesNotDiscardTinyNonzeroPivot",
  "AxiomAutomationTests.ComplexMatrixSpaceTests.testFullRankSquareReturnsEmptyRightAndLeftBases",
  "AxiomAutomationTests.ComplexMatrixSpaceTests.testIndependentTallBasisHasCanonicalRowsColumnsAndFreeCoordinates",
  "AxiomAutomationTests.ComplexMatrixSpaceTests.testInstalledEngineSharesFiveOriginalSpaceOperations",
  "AxiomAutomationTests.ComplexMatrixSpaceTests.testLeftNullspaceUsesTransposeWithoutConjugation",
  "AxiomAutomationTests.ComplexMatrixSpaceTests.testNamedOverridesBuiltinsStructuredCallsAndLaziness",
  "AxiomAutomationTests.ComplexMatrixSpaceTests.testOriginalColumnsRetainExactFractionsAndSignedZeros",
  "AxiomAutomationTests.ComplexMatrixSpaceTests.testPublicMaximumThinShapesRemainAvailableForRequestedResults",
  "AxiomAutomationTests.ComplexMatrixSpaceTests.testRankAndOriginalColumnSelectionAvoidUnrequestedProjection",
  "AxiomAutomationTests.ComplexMatrixSpaceTests.testRealExactAndApproximateSpaceSemanticsRemainUnchanged",
  "AxiomAutomationTests.ComplexMatrixSpaceTests.testRequestedBasisRejectsNonzeroOverflowAndUnderflow",
  "AxiomAutomationTests.ComplexMatrixSpaceTests.testRoundedKernelAndRowBasisHonorRequestedTolerance",
  "AxiomAutomationTests.ComplexMatrixSpaceTests.testWideExactRatiosDetermineRankAndStayInOriginalColumns",
  "AxiomAutomationTests.MatrixBridgeTests.testApproximateBackendKeepsScaledRowsAndTypedOutput",
  "AxiomAutomationTests.MatrixBridgeTests.testApproximateNullspaceReturnsIndependentColumnBasis",
  "AxiomAutomationTests.MatrixBridgeTests.testComplexEigenvectorsAreTypedColumnsPairedWithEigenvalues",
  "AxiomAutomationTests.MatrixBridgeTests.testComplexInverseKeepsImaginaryPartsAndUnimplementedEigenStillRejects",
  "AxiomAutomationTests.MatrixBridgeTests.testDocumentAndAgentEvaluationShareTypedMatrixMultiplication",
  "AxiomAutomationTests.MatrixBridgeTests.testInstallingBackendPreservesExactDeterminantAndInverse",
  "AxiomAutomationTests.MatrixBridgeTests.testNativeSVDAndPseudoinverseReturnTypedResults",
  "AxiomAutomationTests.MatrixExpressionTests.testExactLinearSystemsDistinguishUniqueInfiniteAndInconsistent",
  "AxiomAutomationTests.MatrixExpressionTests.testMathMLAndLaTeXMatrixRoundtripKeepsMatrixSemantics",
  "AxiomAutomationTests.MatrixExpressionTests.testProfessionalPrecisionRetainsTypedMatricesAndLazyScalarDependencies",
  "AxiomAutomationTests.MatrixExpressionTests.testSourceMatrixToolsPreserveFractionsAndTheirArithmeticLabel",
  "AxiomAutomationTests.UnifiedComplexMatrixInverseTests.testBareAndInstalledEnginesShareRoundedResidualValidation",
  "AxiomAutomationTests.UnifiedComplexMatrixInverseTests.testBareEngineRetainsWideExactRationalComponents",
  "AxiomAutomationTests.UnifiedComplexMatrixInverseTests.testDenseGaussianWorkRangeHasIndependentClosedForm",
  "AxiomAutomationTests.UnifiedComplexMatrixInverseTests.testPermutedMaximumDimensionRetainsReciprocalZeroOrientation",
  "AxiomMathTests.ComplexInverseToleranceTests.testExactlyRepresentedSubnormalSurvivesStrictTolerance",
  "AxiomMathTests.ComplexInverseToleranceTests.testInconclusiveEntryBoundUsesActualTwoSidedResidual",
  "AxiomMathTests.ComplexInverseToleranceTests.testRoundedUnitFractionHonorsBothSidesOfItsResidual",
  "AxiomMathTests.GaussianDeterminantTests.testConcurrentIndependentDenseDeterminants",
  "AxiomMathTests.GaussianDeterminantTests.testNonrepresentableIntermediatesCancelExactly",
  "AxiomMathTests.GaussianDeterminantTests.testRealFractionsSurviveUntilTheFinalProjection",
  "AxiomMathTests.GaussianDeterminantTests.testScalarSignAndRepresentableSubnormalSurvive",
  "AxiomMathTests.GaussianDeterminantTests.testTriangularMatrixAboveDenseLimitRetainsItsProduct",
  "AxiomMathTests.GaussianInverseScalingTests.testDenseInversePreservesDifferencesThatWouldDisappearInBinary64",
  "AxiomMathTests.GaussianInverseScalingTests.testInverseRestoresDifferentRowScalesOnOutputColumns",
  "AxiomMathTests.GaussianInverseScalingTests.testPermutedScalarExactReciprocalKeepsSignedZero",
  "AxiomNumericsTests.MatrixRangeReplayTests.testCancellationReachesOriginalInputReplay",
  "AxiomNumericsTests.MatrixRangeReplayTests.testExactReplayKeepsRelativePivotAndConsistencyThresholds",
  "AxiomNumericsTests.MatrixRangeReplayTests.testInconsistencyIsDecidedBeforeProjectingUnrepresentableCoordinates",
  "AxiomNumericsTests.MatrixRangeReplayTests.testRestorationIsOnlyRequiredForRequestedCoordinates",
  "AxiomNumericsTests.MatrixRangeReplayTests.testRestoredSmallestCoordinateSurvivesAndUnrepresentableCoordinatesFail",
  "AxiomNumericsTests.MatrixRangeReplayTests.testRetainsOffDiagonalInformationBeforeRestoringUnits",
  "AxiomNumericsTests.SmallEigenTests.testIndependentClosedFormEigenvaluesAndNormalizedVectors",
  "AxiomNumericsTests.SmallEigenTests.testOriginalNonzeroDiagonalRootsAndStructuredCancellation"
])
FIXED_PATHS = [
  "Docs/ValidationCases/ComplexMatrixInverseUnified.json",
  "script/test_complex_matrix_inverse_unified_reference.py",
  "script/test_complex_determinant_reference.py",
  "Docs/ValidationCases/MatrixOperations.json",
  "Docs/ValidationCases/MatrixRange.json",
  "Docs/ValidationCases/SmallEigen.json",
  "Docs/ValidationCases/ListControl.json",
  "Tests/AxiomAutomationTests/ComplexMatrixInverseTests.swift",
  "Tests/AxiomAutomationTests/ComplexMatrixInverseBoundaryTests.swift",
  "Tests/AxiomAutomationTests/MatrixExpressionTests.swift",
  "Tests/AxiomAutomationTests/UnifiedComplexMatrixInverseTests.swift",
  "Tests/AxiomNumericsTests/MatrixRangeReplayTests.swift",
  "Tests/AxiomNumericsTests/SmallEigenTests.swift",
  "Tests/AxiomMathTests/GaussianInverseScalingTests.swift",
  "Tests/AxiomMathTests/GaussianDeterminantTests.swift",
  "Tests/AxiomMathTests/ComplexInverseToleranceTests.swift",
  "Tests/AxiomAutomationTests/ComplexMatrixSpaceTests.swift",
  "Sources/CNativeMath/GaussianMatrix.cpp",
  "Sources/CNativeMath/include/AxiomGaussianMatrix.h",
  "script/test_complex_matrix_rref_native.py",
  "Docs/ValidationCases/ComplexMatrixEigen.json",
  "script/test_complex_matrix_eigen_reference.py",
  "Tests/AxiomAutomationTests/ComplexMatrixEigenTests.swift",
  "Sources/AxiomMath/GaussianMatrix.swift"
]
TRANSITION_PATHS = [
  "Docs/ValidationCases/ComplexMatrixRREF.json",
  "Docs/ValidationCases/ComplexMatrixSpaces.json",
  "script/test_complex_matrix_rref_reference.py",
  "script/test_complex_matrix_spaces_reference.py",
  "Tests/AxiomAutomationTests/ComplexMatrixRREFTests.swift",
  "Tests/AxiomAutomationTests/MatrixBridgeTests.swift",
  "Docs/ValidationCases/ComplexMatrixInverse.json",
  "script/test_complex_matrix_inverse_reference.py"
]
TRANSITION_REPLACEMENTS = {
  "Docs/ValidationCases/ComplexMatrixRREF.json": [
    [
      "    {\n      \"id\": \"nonreal-eigen-remains-explicit\",\n      \"requirements\": [\n        \"MAT-010\"\n      ],\n      \"request\": {\n        \"operation\": \"evaluate\",\n        \"arguments\": {\n          \"expression\": \"eigenvalues(matrix([[i,0],[0,1]]))\"\n        }\n      },\n      \"reference\": \"Independent Fraction Gaussian row reduction, canonical pivot checks and exact A[:,P] R = A reconstruction; source fractions or binary64 bits remain explicit.\",\n      \"expected\": {\n        \"kind\": \"error\",\n        \"exact\": false,\n        \"maximumULPs\": 0,\n        \"code\": \"unsupported_operation\"\n      }\n    }",
      "    {\n      \"id\": \"nonreal-eigen-remains-explicit\",\n      \"requirements\": [\n        \"MAT-010\"\n      ],\n      \"request\": {\n        \"operation\": \"evaluate\",\n        \"arguments\": {\n          \"expression\": \"eigenvalues(matrix([[i,0],[0,1]]))\"\n        }\n      },\n      \"reference\": \"The original diag(i,1) refusal is explicitly upgraded: its characteristic polynomial is (x-i)(x-1), with the original diagonal order and zero-ULP components.\",\n      \"expected\": {\n        \"kind\": \"eigenvalues\",\n        \"exact\": false,\n        \"maximumULPs\": 0,\n        \"values\": [\n          [\n            \"0\",\n            \"1\"\n          ],\n          [\n            \"1\",\n            \"0\"\n          ]\n        ]\n      }\n    }"
    ]
  ],
  "Docs/ValidationCases/ComplexMatrixSpaces.json": [
    [
      "    {\n      \"id\": \"nonreal-eigen-remains-unsupported\",\n      \"requirements\": [\n        \"MAT-017\"\n      ],\n      \"request\": {\n        \"operation\": \"evaluate\",\n        \"arguments\": {\n          \"expression\": \"eigenvalues(matrix([[i,0],[0,1]]))\"\n        }\n      },\n      \"reference\": \"This task does not implement a general nonreal eigendecomposition.\",\n      \"expected\": {\n        \"kind\": \"error\",\n        \"code\": \"unsupported_operation\"\n      }\n    }",
      "    {\n      \"id\": \"nonreal-eigen-remains-unsupported\",\n      \"requirements\": [\n        \"MAT-017\"\n      ],\n      \"request\": {\n        \"operation\": \"evaluate\",\n        \"arguments\": {\n          \"expression\": \"eigenvalues(matrix([[i,0],[0,1]]))\"\n        }\n      },\n      \"reference\": \"The original diag(i,1) refusal is explicitly upgraded: its characteristic polynomial is (x-i)(x-1), with the original diagonal order and zero-ULP components.\",\n      \"expected\": {\n        \"kind\": \"eigenvalues\",\n        \"exact\": false,\n        \"maximumULPs\": 0,\n        \"values\": [\n          [\n            \"0\",\n            \"1\"\n          ],\n          [\n            \"1\",\n            \"0\"\n          ]\n        ]\n      }\n    }"
    ]
  ],
  "script/test_complex_matrix_rref_reference.py": [
    [
      "    if expected['kind'] == 'scalar':",
      "    if expected['kind'] == 'eigenvalues':\n        actual = output['value']['list']['_0']\n        require(expected['maximumULPs'] == 0 and len(actual) == len(expected['values']),\n                'The retained diagonal spectrum has the wrong multiplicity or tolerance')\n        for item, target in zip(actual, expected['values']):\n            rational, numbers, exact = cell(item)\n            require(not exact and rational == (Q(target[0]), Q(target[1]))\n                    and numbers == (float(Q(target[0])), float(Q(target[1]))),\n                    'The original diagonal eigenvalue differs from its exact characteristic factor')\n        return\n    if expected['kind'] == 'scalar':"
    ]
  ],
  "script/test_complex_matrix_spaces_reference.py": [
    [
      "    if expected['kind'] == 'scalar':",
      "    if expected['kind'] == 'eigenvalues':\n        actual = output['value']['list']['_0']\n        require(expected['maximumULPs'] == 0 and len(actual) == len(expected['values']),\n                'The retained diagonal spectrum has the wrong multiplicity or tolerance')\n        for item, target in zip(actual, expected['values']):\n            rational, numbers, exact = cell(item)\n            require(not exact and rational == (Q(target[0]), Q(target[1]))\n                    and numbers == (float(Q(target[0])), float(Q(target[1]))),\n                    'The original diagonal eigenvalue differs from its exact characteristic factor')\n        return\n    if expected['kind'] == 'scalar':"
    ]
  ],
  "Tests/AxiomAutomationTests/ComplexMatrixRREFTests.swift": [
    [
      "        for source in [\"eigenvalues(matrix([[i,0],[0,1]]))\"] {\n            XCTAssertThrowsError(try engine.evaluate(source)) { error in\n                guard case MathError.unsupported = error else {\n                    return XCTFail(\"Expected the retained explicit backend limitation, received \\(error)\")\n                }\n            }\n        }",
      "        // Preserve the original input; nonreal spectra now use the exact algebraic backend.\n        let eigenvalues = try engine.evaluate(\"eigenvalues(matrix([[i,0],[0,1]]))\").requireList()\n        XCTAssertEqual(eigenvalues, [.complex(ComplexNumber(real: 0, imaginary: 1)),\n                                     .complex(ComplexNumber(real: 1, imaginary: 0))])"
    ]
  ],
  "Tests/AxiomAutomationTests/MatrixBridgeTests.swift": [
    [
      "        XCTAssertThrowsError(try engine.evaluate(\"eigenvalues(matrix([[i,0],[0,1]]))\")) { error in\n            guard case MathError.unsupported = error else {\n                return XCTFail(\"Expected the retained complex-eigen backend limitation, received \\(error)\")\n            }\n        }",
      "        // The same retained spectrum input is now implemented, with exact multiplicity.\n        let eigenvalues = try engine.evaluate(\"eigenvalues(matrix([[i,0],[0,1]]))\").requireList()\n        XCTAssertEqual(eigenvalues, [.complex(ComplexNumber(real: 0, imaginary: 1)),\n                                     .complex(ComplexNumber(real: 1, imaginary: 0))])"
    ]
  ],
  "Docs/ValidationCases/ComplexMatrixInverse.json": [
    [
      "    {\n      \"id\": \"unimplemented-complex-eigen-stays-explicit\",\n      \"requirements\": [\n        \"MAT-008\"\n      ],\n      \"request\": {\n        \"operation\": \"evaluate\",\n        \"arguments\": {\n          \"expression\": \"eigenvalues(matrix([[i,0],[0,1]]))\"\n        }\n      },\n      \"expected\": {\n        \"kind\": \"error\",\n        \"code\": \"unsupported_operation\"\n      },\n      \"reference\": \"This inverse extension does not claim a complex eigensystem backend.\"\n    }",
      "    {\n      \"id\": \"unimplemented-complex-eigen-stays-explicit\",\n      \"requirements\": [\n        \"MAT-008\"\n      ],\n      \"request\": {\n        \"operation\": \"evaluate\",\n        \"arguments\": {\n          \"expression\": \"eigenvalues(matrix([[i,0],[0,1]]))\"\n        }\n      },\n      \"expected\": {\n        \"kind\": \"eigenvalues\",\n        \"exact\": false,\n        \"maximumULPs\": 0,\n        \"values\": [\n          [\n            \"0\",\n            \"1\"\n          ],\n          [\n            \"1\",\n            \"0\"\n          ]\n        ]\n      },\n      \"reference\": \"The original diag(i,1) refusal is explicitly upgraded: its characteristic polynomial is (x-i)(x-1), with the original diagonal order and zero-ULP components.\"\n    }"
    ]
  ],
  "script/test_complex_matrix_inverse_reference.py": [
    [
      "    if expected['kind'] == 'scalar':",
      "    if expected['kind'] == 'eigenvalues':\n        actual = output['value']['list']['_0']\n        require(expected['maximumULPs'] == 0 and len(actual) == len(expected['values']),\n                'The retained diagonal spectrum has the wrong multiplicity or tolerance')\n        for item, target in zip(actual, expected['values']):\n            rational, numbers, exact = cell(item)\n            require(not exact and rational == (Q(target[0]), Q(target[1]))\n                    and numbers == (float(Q(target[0])), float(Q(target[1]))),\n                    'The original diagonal eigenvalue differs from its exact characteristic factor')\n        return\n    if expected['kind'] == 'scalar':"
    ]
  ]
}


def digest_bytes(value):
    return hashlib.sha256(value).hexdigest()


def git_bytes(source, path):
    # Trust only this actual checkout, including different-owner containers.
    return subprocess.check_output(['git', '-c', 'safe.directory=' + str(ROOT),
                                    '-C', str(ROOT), 'show', source + ':' + path])


def main():
    OUTPUT.mkdir(parents=True, exist_ok=True)
    phase = os.environ.get('AXIOM_COMPLEX_EIGEN_PHASE', '')
    result = dict(schemaVersion=1, sourceCommit=git_metadata('rev-parse', 'HEAD'),
                  sourceFingerprint=source_fingerprint(), worktreeChanges=git_metadata('status', '--porcelain').splitlines(),
                  phase=phase, verificationIssues=[], nativeExecuted=False, fullFeatureAcceptance=False)
    issues = result['verificationIssues']
    if phase not in ('before', 'after'):
        issues.append('Unknown verification phase')
    identity_path = OUTPUT / 'SourceIdentity.json'
    if identity_path.is_file():
        result['sourceIdentity'] = json.loads(identity_path.read_text())
        if (result['sourceIdentity'].get('sourceCommit') != result['sourceCommit']
                or result['sourceIdentity'].get('sourceFingerprint') != result['sourceFingerprint']):
            issues.append('Build identity does not match actual source')
        if phase == 'before' and result['sourceIdentity'].get('productDifferencesFromBase'):
            issues.append('Before changed product sources')
    else:
        issues.append('Build source identity is missing')
    fixed_source = os.environ.get('AXIOM_COMPLEX_EIGEN_FIXED_SOURCE') or result['sourceCommit']
    result['fixedSource'] = fixed_source
    result['fixedSHA256'] = {}
    result['fixedDifferences'] = []
    for relative in FIXED_PATHS:
        data = (ROOT / relative).read_bytes()
        original = git_bytes(fixed_source, relative)
        if data != original:
            result['fixedDifferences'].append(relative)
        result['fixedSHA256'][relative] = digest_bytes(data)
    if result['fixedDifferences']:
        issues.append('A fixed test, reference or unchanged native implementation was modified')

    result['capabilityTransitions'] = {}
    for path in TRANSITION_PATHS:
        original = git_bytes(fixed_source, path).decode()
        current = (ROOT / path).read_text()
        result['capabilityTransitions'][path] = dict(original=original, current=current,
            originalSHA256=digest_bytes(original.encode()), currentSHA256=digest_bytes(current.encode()))
        target = original
        if phase == 'after':
            for before, after in TRANSITION_REPLACEMENTS.get(path, []):
                if target.count(before) != 1:
                    issues.append('An explicit historical rejection assertion is missing or duplicated: ' + path)
                target = target.replace(before, after)
        if current != target:
            issues.append('An original fixture/test/checker changed beyond its explicit capability transition: ' + path)

    xml_path = OUTPUT / 'Tests.xml'
    tests = dict(count=0, observedIDs=[], failures=[], skipped=[])
    if xml_path.is_file():
        raw = xml_path.read_bytes()
        tests['xml'] = raw.decode()
        tests['xmlSHA256'] = digest_bytes(raw)
        root = ET.fromstring(raw)
        for node in root.iter('testcase'):
            identity = node.attrib.get('classname', '') + '.' + node.attrib.get('name', '')
            tests['observedIDs'].append(identity)
            for child in node:
                if child.tag in ('failure', 'error'):
                    tests['failures'].append(dict(identity=identity, tag=child.tag,
                                                   message=child.attrib.get('message'), detail=child.text))
                elif child.tag == 'skipped':
                    tests['skipped'].append(dict(identity=identity, detail=child.text))
        tests['count'] = len(tests['observedIDs'])
        failed = {row['identity'] for row in tests['failures']}
        if tests['count'] != len(EXPECTED_IDS) or set(tests['observedIDs']) != EXPECTED_IDS:
            issues.append('The 78 retained and 18 new public methods did not each execute exactly once')
        if tests['skipped']:
            issues.append('A selected method was skipped')
        if phase == 'before':
            if failed & RETAINED_IDS:
                issues.append('A previously verified method failed in the unchanged-product baseline')
            expected_failures = {
                'AxiomAutomationTests.ComplexMatrixEigenTests.testBareEngineReturnsPairedDefectiveSpectrumWithoutInventingBasis',
                'AxiomAutomationTests.ComplexMatrixEigenTests.testInstalledEngineUsesTheSameExactAlgebraicSpectrum'}
            if not expected_failures <= failed:
                issues.append('Both original engine failures were not reproduced')
        tests['failedMethodCount'] = len(failed)
        tests['passedMethodCount'] = tests['count'] - len(failed) - len({row['identity'] for row in tests['skipped']})
    else:
        issues.append('Actual XCTest XML is missing')
    result['xctest'] = tests

    result['referenceChecks'] = []
    references = [
        ('artifacts/complex-matrix-inverse/ReferenceResults.json', 32),
        ('artifacts/complex-matrix-unified/ReferenceResults.json', 7),
        ('artifacts/complex-matrix-determinant/ReferenceResults.json', 27),
        ('artifacts/matrix-operations/ReferenceResults.json', 97),
        ('artifacts/matrix-range/ReferenceResults.json', 124),
        ('artifacts/small-eigen/ReferenceResults.json', 20),
        ('artifacts/list-control-reference/ReferenceResults.json', 32),
        ('artifacts/complex-matrix-rref/ReferenceResults.json', 31),
        ('artifacts/complex-matrix-spaces/ReferenceResults.json', 48),
        ('artifacts/complex-matrix-eigen/ReferenceResults.json', 56)]
    for relative, count in references:
        path = ROOT / relative
        if not path.is_file():
            issues.append('Missing actual reference receipt: ' + relative)
            continue
        raw = path.read_bytes()
        record = json.loads(raw)
        entry = {key: record.get(key) for key in
                 ('sourceCommit', 'sourceFingerprint', 'caseCount', 'cliPassed', 'mcpPassed',
                  'passed', 'verificationIssues', 'binarySHA256', 'adjacentResourceSHA256')}
        if relative.startswith('artifacts/list-control-reference/'):
            entry['cliPassed'] = sum(item.get('cliPassed') is True for item in record.get('results', []))
            entry['mcpPassed'] = sum(item.get('mcpPassed') is True for item in record.get('results', []))
        entry.update(path=relative, sha256=digest_bytes(raw))
        result['referenceChecks'].append(entry)
        if record.get('sourceCommit') != result['sourceCommit'] or record.get('sourceFingerprint') != result['sourceFingerprint']:
            issues.append('Reference source mismatch: ' + relative)
        if record.get('verificationIssues') or record.get('caseCount') != count:
            issues.append('Incomplete or invalid protocol verification: ' + relative)
        original = phase == 'before' and relative.startswith('artifacts/complex-matrix-eigen/')
        if original:
            if len(record.get('results', [])) != 56 or entry.get('cliPassed') == 56 or entry.get('mcpPassed') == 56:
                issues.append('All 56 original request/reply pairs and failures must be retained')
        elif (record.get('passed') is not True or entry.get('cliPassed') != count or entry.get('mcpPassed') != count):
            issues.append('A fixed mathematical reference failed: ' + relative)
        if relative.startswith('artifacts/complex-matrix-eigen/'):
            result['rawEigenReferenceJSONBase64'] = base64.b64encode(raw).decode()

    for label, relative, count in [
            ('inverseABI', 'artifacts/complex-matrix-inverse-native/Results.json', 42),
            ('rrefABI', 'artifacts/complex-matrix-rref-native/Results.json', 26)]:
        path = ROOT / relative
        if not path.is_file():
            issues.append('Missing actual native ABI receipt: ' + relative)
            continue
        raw = path.read_bytes()
        native = json.loads(raw)
        result[label] = native
        result[label + 'SHA256'] = digest_bytes(raw)
        if (native.get('sourceCommit') != result['sourceCommit'] or native.get('sourceFingerprint') != result['sourceFingerprint']
                or native.get('caseCount') != count or native.get('passedCount') != count
                or native.get('passed') is not True or native.get('verificationIssues')):
            issues.append('A retained actual native ABI verification failed: ' + relative)
    if phase == 'after':
        path = ROOT / 'artifacts/complex-matrix-eigen-native/Results.json'
        if not path.is_file():
            issues.append('Missing actual complex algebraic eigen ABI receipt')
        else:
            raw = path.read_bytes()
            native = json.loads(raw)
            result['eigenABI'] = native
            result['eigenABISHA256'] = digest_bytes(raw)
            result['rawEigenABIJSONBase64'] = base64.b64encode(raw).decode()
            if (native.get('sourceCommit') != result['sourceCommit'] or native.get('sourceFingerprint') != result['sourceFingerprint']
                    or native.get('caseCount') != 64 or native.get('passedCount') != 64
                    or native.get('passed') is not True or native.get('verificationIssues')):
                issues.append('An actual bounded complex algebraic eigen ABI verification failed')
    native_path = ROOT / 'artifacts/native-math/IndependentReferenceResults.json'
    if native_path.is_file():
        raw = native_path.read_bytes()
        native = json.loads(raw)
        result['retainedNativeMath'] = native
        result['retainedNativeMathSHA256'] = digest_bytes(raw)
        gaussian = native.get('gaussianDeterminant', {})
        if (native.get('result') != 'passed' or len(gaussian.get('checks', [])) != 20
                or len(gaussian.get('inverseChecks', [])) != 10):
            issues.append('The retained Gaussian determinant/inverse ABI controls failed')
    else:
        issues.append('Retained native math receipt is missing')
    result['evidenceValid'] = not issues
    result['passed'] = not issues and tests['count'] == 96 and not tests['failures'] and not tests['skipped']
    raw = (json.dumps(result, ensure_ascii=False, indent=2) + '\n').encode()
    (OUTPUT / 'ValidationResults.json').write_bytes(raw)
    print('AXIOM_COMPLEX_EIGEN_SUMMARY ' + json.dumps({key: result[key] for key in
          ('sourceCommit', 'sourceFingerprint', 'phase', 'referenceChecks', 'verificationIssues', 'passed')}))
    print('AXIOM_COMPLEX_EIGEN_RECEIPT_BEGIN')
    encoded = base64.b64encode(raw).decode()
    for offset in range(0, len(encoded), 12000):
        print(encoded[offset:offset+12000])
    print('AXIOM_COMPLEX_EIGEN_RECEIPT_END')
    return 0 if result['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
