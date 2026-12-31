#!/usr/bin/env python3
"""Preserve exact source, original failures and nonreal vector-space results."""
import base64
import hashlib
import json
import os
import subprocess
import xml.etree.ElementTree as ET
from release_gate import source_fingerprint
from test_formula_context_reference import git_metadata
from version import ROOT

OUTPUT = ROOT / 'artifacts/complex-matrix-spaces'
EXPECTED_IDS = set([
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
  "script/test_complex_matrix_rref_reference.py",
  "Docs/ValidationCases/ComplexMatrixInverse.json",
  "script/test_complex_matrix_inverse_reference.py",
  "Docs/ValidationCases/ComplexMatrixInverseUnified.json",
  "script/test_complex_matrix_inverse_unified_reference.py",
  "script/test_complex_determinant_reference.py",
  "Docs/ValidationCases/MatrixOperations.json",
  "Docs/ValidationCases/MatrixRange.json",
  "Docs/ValidationCases/SmallEigen.json",
  "Docs/ValidationCases/ListControl.json",
  "Tests/AxiomAutomationTests/ComplexMatrixInverseTests.swift",
  "Tests/AxiomAutomationTests/ComplexMatrixInverseBoundaryTests.swift",
  "Tests/AxiomAutomationTests/MatrixBridgeTests.swift",
  "Tests/AxiomAutomationTests/MatrixExpressionTests.swift",
  "Tests/AxiomAutomationTests/UnifiedComplexMatrixInverseTests.swift",
  "Tests/AxiomNumericsTests/MatrixRangeReplayTests.swift",
  "Tests/AxiomNumericsTests/SmallEigenTests.swift",
  "Tests/AxiomMathTests/GaussianInverseScalingTests.swift",
  "Tests/AxiomMathTests/GaussianDeterminantTests.swift",
  "Tests/AxiomMathTests/ComplexInverseToleranceTests.swift",
  "Docs/ValidationCases/ComplexMatrixSpaces.json",
  "script/test_complex_matrix_spaces_reference.py",
  "Tests/AxiomAutomationTests/ComplexMatrixSpaceTests.swift",
  "Sources/CNativeMath/GaussianMatrix.cpp",
  "Sources/CNativeMath/include/AxiomGaussianMatrix.h",
  "script/test_complex_matrix_rref_native.py"
]
RREF_FIXTURE = 'Docs/ValidationCases/ComplexMatrixRREF.json'
RREF_TESTS = 'Tests/AxiomAutomationTests/ComplexMatrixRREFTests.swift'


def digest_bytes(value):
    return hashlib.sha256(value).hexdigest()


def git_bytes(source, path):
    # Trust only this actual checkout, including different-owner containers.
    return subprocess.check_output(['git', '-c', 'safe.directory=' + str(ROOT),
                                    '-C', str(ROOT), 'show', source + ':' + path])


def main():
    OUTPUT.mkdir(parents=True, exist_ok=True)
    phase = os.environ.get('AXIOM_COMPLEX_SPACES_PHASE', '')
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
    fixed_source = os.environ.get('AXIOM_COMPLEX_SPACES_FIXED_SOURCE') or result['sourceCommit']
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

    original_fixture_text = git_bytes(fixed_source, RREF_FIXTURE).decode()
    current_fixture_text = (ROOT / RREF_FIXTURE).read_text()
    original_tests = git_bytes(fixed_source, RREF_TESTS).decode()
    current_tests = (ROOT / RREF_TESTS).read_text()
    result['rrefCapabilityTransition'] = dict(
        originalFixture=original_fixture_text, currentFixture=current_fixture_text,
        originalTests=original_tests, currentTests=current_tests,
        originalFixtureSHA256=digest_bytes(original_fixture_text.encode()),
        currentFixtureSHA256=digest_bytes(current_fixture_text.encode()),
        originalTestsSHA256=digest_bytes(original_tests.encode()),
        currentTestsSHA256=digest_bytes(current_tests.encode()))
    if phase == 'before':
        if (original_fixture_text != current_fixture_text
                or original_tests != current_tests):
            issues.append('Before must retain the original RREF rank rejection controls')
    else:
        old_fixture = json.loads(original_fixture_text)
        new_fixture = json.loads(current_fixture_text)
        if ({key: value for key, value in old_fixture.items() if key != 'cases'} !=
                {key: value for key, value in new_fixture.items() if key != 'cases'}):
            issues.append('Original RREF fixture metadata changed')
        old_cases = old_fixture['cases']
        new_cases = new_fixture['cases']
        if len(old_cases) != 31 or len(new_cases) != 31 or [x['id'] for x in old_cases] != [x['id'] for x in new_cases]:
            issues.append('Original RREF case count, order or IDs changed')
        else:
            changed = []
            for old, new in zip(old_cases, new_cases):
                if old == new:
                    continue
                changed.append(old['id'])
                old_without = {key: value for key, value in old.items() if key != 'expected'}
                new_without = {key: value for key, value in new.items() if key != 'expected'}
                if (old['id'] != 'nonreal-rank-remains-explicit' or old_without != new_without
                        or old['expected'].get('code') != 'unsupported_operation'
                        or new['expected'] != dict(kind='scalar', exact=False, maximumULPs=0, value='1')):
                    issues.append('A RREF input, tolerance or unrelated expected result changed')
            if changed != ['nonreal-rank-remains-explicit']:
                issues.append('The former rank refusal was not explicitly upgraded exactly once')
        old_line = '        for source in ["rank(matrix([[i,1],[-1,i]]))", "eigenvalues(matrix([[i,0],[0,1]]))"] {'
        new_line = ('        XCTAssertEqual(try engine.evaluate("rank(matrix([[i,1],[-1,i]]))"), .integer(1))\n'
                    '        for source in ["eigenvalues(matrix([[i,0],[0,1]]))"] {')
        expected_tests = original_tests.replace(old_line, new_line)
        if old_line not in original_tests or current_tests != expected_tests:
            issues.append('The original RREF XCTest changed beyond the explicit rank capability assertion')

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
            issues.append('The 62 retained and 16 new public methods did not each execute exactly once')
        if tests['skipped']:
            issues.append('A selected method was skipped')
        if phase == 'before':
            if failed & RETAINED_IDS:
                issues.append('A previously verified method failed in the unchanged-product baseline')
            expected_failures = {
                'AxiomAutomationTests.ComplexMatrixSpaceTests.testBareEngineSharesFiveOriginalSpaceOperations',
                'AxiomAutomationTests.ComplexMatrixSpaceTests.testInstalledEngineSharesFiveOriginalSpaceOperations'}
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
        ('artifacts/complex-matrix-spaces/ReferenceResults.json', 48)]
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
        original = phase == 'before' and relative.startswith('artifacts/complex-matrix-spaces/')
        if original:
            if len(record.get('results', [])) != 48 or entry.get('cliPassed') == 48 or entry.get('mcpPassed') == 48:
                issues.append('All 48 original request/reply pairs and failures must be retained')
        elif (record.get('passed') is not True or entry.get('cliPassed') != count or entry.get('mcpPassed') != count):
            issues.append('A fixed mathematical reference failed: ' + relative)
        if relative.startswith('artifacts/complex-matrix-spaces/'):
            result['rawSpacesReferenceJSONBase64'] = base64.b64encode(raw).decode()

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
    result['passed'] = not issues and tests['count'] == 78 and not tests['failures'] and not tests['skipped']
    raw = (json.dumps(result, ensure_ascii=False, indent=2) + '\n').encode()
    (OUTPUT / 'ValidationResults.json').write_bytes(raw)
    print('AXIOM_COMPLEX_SPACES_SUMMARY ' + json.dumps({key: result[key] for key in
          ('sourceCommit', 'sourceFingerprint', 'phase', 'referenceChecks', 'verificationIssues', 'passed')}))
    print('AXIOM_COMPLEX_SPACES_RECEIPT_BEGIN')
    encoded = base64.b64encode(raw).decode()
    for offset in range(0, len(encoded), 12000):
        print(encoded[offset:offset+12000])
    print('AXIOM_COMPLEX_SPACES_RECEIPT_END')
    return 0 if result['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
