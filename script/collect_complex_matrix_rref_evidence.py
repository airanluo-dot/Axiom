#!/usr/bin/env python3
"""Bind original RREF failures and after results to the actual compiled source."""
import base64
import hashlib
import json
import os
import xml.etree.ElementTree as ET
from release_gate import source_fingerprint
from test_formula_context_reference import git_metadata
from version import ROOT

OUTPUT = ROOT / 'artifacts/complex-matrix-rref'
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
  "AxiomMathTests.ComplexInverseToleranceTests.testExactlyRepresentedSubnormalSurvivesStrictTolerance",
  "AxiomMathTests.ComplexInverseToleranceTests.testRoundedUnitFractionHonorsBothSidesOfItsResidual",
  "AxiomMathTests.GaussianDeterminantTests.testConcurrentIndependentDenseDeterminants",
  "AxiomMathTests.ComplexInverseToleranceTests.testInconclusiveEntryBoundUsesActualTwoSidedResidual",
  "AxiomMathTests.GaussianDeterminantTests.testScalarSignAndRepresentableSubnormalSurvive",
  "AxiomMathTests.GaussianDeterminantTests.testNonrepresentableIntermediatesCancelExactly",
  "AxiomMathTests.GaussianDeterminantTests.testTriangularMatrixAboveDenseLimitRetainsItsProduct",
  "AxiomMathTests.GaussianDeterminantTests.testRealFractionsSurviveUntilTheFinalProjection",
  "AxiomMathTests.GaussianInverseScalingTests.testPermutedScalarExactReciprocalKeepsSignedZero",
  "AxiomNumericsTests.MatrixRangeReplayTests.testCancellationReachesOriginalInputReplay",
  "AxiomMathTests.GaussianInverseScalingTests.testDenseInversePreservesDifferencesThatWouldDisappearInBinary64",
  "AxiomMathTests.GaussianInverseScalingTests.testInverseRestoresDifferentRowScalesOnOutputColumns",
  "AxiomNumericsTests.MatrixRangeReplayTests.testInconsistencyIsDecidedBeforeProjectingUnrepresentableCoordinates",
  "AxiomNumericsTests.MatrixRangeReplayTests.testRestorationIsOnlyRequiredForRequestedCoordinates",
  "AxiomNumericsTests.MatrixRangeReplayTests.testRestoredSmallestCoordinateSurvivesAndUnrepresentableCoordinatesFail",
  "AxiomNumericsTests.MatrixRangeReplayTests.testExactReplayKeepsRelativePivotAndConsistencyThresholds",
  "AxiomNumericsTests.MatrixRangeReplayTests.testRetainsOffDiagonalInformationBeforeRestoringUnits",
  "AxiomAutomationTests.ComplexMatrixInverseBoundaryTests.testLargeExactRatiosDoNotInheritTheOld4096ByteProjectionLimit",
  "AxiomAutomationTests.ComplexMatrixInverseTests.testCancellationRemainsCancellation",
  "AxiomAutomationTests.ComplexMatrixInverseBoundaryTests.testToleranceChecksRoundedResidualWithoutChangingExactRank",
  "AxiomAutomationTests.ComplexMatrixInverseTests.testExactRealCellsAreNotProjectedBeforeComplexInversion",
  "AxiomAutomationTests.ComplexMatrixInverseTests.testExpandedDenseWorkBudgetIsReportedExplicitly",
  "AxiomNumericsTests.SmallEigenTests.testIndependentClosedFormEigenvaluesAndNormalizedVectors",
  "AxiomNumericsTests.SmallEigenTests.testOriginalNonzeroDiagonalRootsAndStructuredCancellation",
  "AxiomAutomationTests.ComplexMatrixInverseTests.testExtremeFiniteComponentsAndSmallestNonzeroComponent",
  "AxiomAutomationTests.ComplexMatrixInverseTests.testNondiagonalAndDenseGaussianRationalInverses",
  "AxiomAutomationTests.ComplexMatrixInverseTests.testScalarAndComplexDiagonalInverses",
  "AxiomAutomationTests.ComplexMatrixInverseTests.testScalarZeroOrientationsAreRetainedWhereDefinedByTheInput",
  "AxiomAutomationTests.ComplexMatrixInverseTests.testSingularDimensionsAndRepresentabilityHaveDistinctErrors",
  "AxiomAutomationTests.ComplexMatrixInverseTests.testUnselectedSingularBranchIsNotEvaluated",
  "AxiomAutomationTests.ComplexMatrixInverseTests.testStructuredOperationPowersAndUserFunctionsShareTheInverse",
  "AxiomAutomationTests.MatrixBridgeTests.testApproximateBackendKeepsScaledRowsAndTypedOutput",
  "AxiomAutomationTests.MatrixBridgeTests.testApproximateNullspaceReturnsIndependentColumnBasis",
  "AxiomAutomationTests.MatrixBridgeTests.testComplexEigenvectorsAreTypedColumnsPairedWithEigenvalues",
  "AxiomAutomationTests.MatrixBridgeTests.testComplexInverseKeepsImaginaryPartsAndUnimplementedEigenStillRejects",
  "AxiomAutomationTests.MatrixBridgeTests.testInstallingBackendPreservesExactDeterminantAndInverse",
  "AxiomAutomationTests.MatrixBridgeTests.testDocumentAndAgentEvaluationShareTypedMatrixMultiplication",
  "AxiomAutomationTests.MatrixBridgeTests.testNativeSVDAndPseudoinverseReturnTypedResults",
  "AxiomAutomationTests.MatrixExpressionTests.testExactLinearSystemsDistinguishUniqueInfiniteAndInconsistent",
  "AxiomAutomationTests.MatrixExpressionTests.testMathMLAndLaTeXMatrixRoundtripKeepsMatrixSemantics",
  "AxiomAutomationTests.UnifiedComplexMatrixInverseTests.testBareAndInstalledEnginesShareRoundedResidualValidation",
  "AxiomAutomationTests.MatrixExpressionTests.testSourceMatrixToolsPreserveFractionsAndTheirArithmeticLabel",
  "AxiomAutomationTests.MatrixExpressionTests.testProfessionalPrecisionRetainsTypedMatricesAndLazyScalarDependencies",
  "AxiomAutomationTests.UnifiedComplexMatrixInverseTests.testBareEngineRetainsWideExactRationalComponents",
  "AxiomAutomationTests.UnifiedComplexMatrixInverseTests.testDenseGaussianWorkRangeHasIndependentClosedForm",
  "AxiomAutomationTests.UnifiedComplexMatrixInverseTests.testPermutedMaximumDimensionRetainsReciprocalZeroOrientation",
  "AxiomAutomationTests.ComplexMatrixInverseTests.testOriginalMaximumDimensionIsNotHalvedByInternalRealBlocks"
])
FIXED = [
  "Docs/ValidationCases/ComplexMatrixRREF.json",
  "script/test_complex_matrix_rref_reference.py",
  "Tests/AxiomAutomationTests/ComplexMatrixRREFTests.swift",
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
  "Tests/AxiomMathTests/ComplexInverseToleranceTests.swift"
]


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    OUTPUT.mkdir(parents=True, exist_ok=True)
    result = dict(schemaVersion=1, sourceCommit=git_metadata('rev-parse', 'HEAD'),
                  sourceFingerprint=source_fingerprint(),
                  worktreeChanges=git_metadata('status', '--porcelain').splitlines(),
                  phase=os.environ['AXIOM_COMPLEX_RREF_PHASE'],
                  verificationIssues=[], nativeExecuted=False, fullFeatureAcceptance=False)
    issues = result['verificationIssues']
    if result['phase'] not in ('before', 'after'):
        issues.append('Unknown validation phase')
    identity_path = OUTPUT / 'SourceIdentity.json'
    if identity_path.is_file():
        identity = json.loads(identity_path.read_text())
        result['sourceIdentity'] = identity
        if identity.get('sourceCommit') != result['sourceCommit'] or identity.get('sourceFingerprint') != result['sourceFingerprint']:
            issues.append('Actual source differs from the identified checkpoint')
        if result['phase'] == 'before' and identity.get('productDifferencesFromBase'):
            issues.append('The original-failure run changed product code')
    else:
        issues.append('Actual source identity is missing')
    fixed_base = os.environ.get('AXIOM_COMPLEX_RREF_FIXED_SOURCE') or result['sourceCommit']
    result['fixedSource'] = fixed_base
    changed = git_metadata('diff', '--name-only', fixed_base, '--', *FIXED).splitlines()
    result['fixedChanges'] = changed
    if changed:
        issues.append('A frozen original test, input, expectation or checker changed')
    result['fixedSHA256'] = {}
    for relative in FIXED:
        path = ROOT / relative
        if path.is_file():
            result['fixedSHA256'][relative] = digest(path)
        else:
            issues.append('Missing frozen file: ' + relative)
    xml = OUTPUT / 'Tests.xml'
    tests = dict(count=0, observedIDs=[], failures=[], skipped=[])
    result['xctest'] = tests
    failed_ids = set()
    if xml.is_file():
        tests['xmlSHA256'] = digest(xml)
        tests['xml'] = xml.read_text()
        for case in ET.parse(xml).getroot().iter('testcase'):
            identity = case.get('classname', '') + '.' + case.get('name', '')
            tests['observedIDs'].append(identity)
            for tag in ('failure', 'error', 'skipped'):
                for item in case.findall(tag):
                    target = 'skipped' if tag == 'skipped' else 'failures'
                    tests[target].append(dict(identity=identity, tag=tag,
                        message=item.get('message'), detail=item.text))
                    if tag != 'skipped':
                        failed_ids.add(identity)
        tests['count'] = len(tests['observedIDs'])
        if tests['count'] != len(EXPECTED_IDS) or set(tests['observedIDs']) != EXPECTED_IDS:
            issues.append('The 47 retained and 15 new public API methods did not each execute exactly once')
        if tests['skipped']:
            issues.append('A selected public API method was skipped')
        if failed_ids & RETAINED_IDS:
            issues.append('A previously validated retained matrix method failed')
        if result['phase'] == 'before':
            required_failures = {
                'AxiomAutomationTests.ComplexMatrixRREFTests.testBareEngineReducesOriginalRankDeficientRectangle',
                'AxiomAutomationTests.ComplexMatrixRREFTests.testInstalledEngineReducesOriginalRankDeficientRectangle',
            }
            if not required_failures <= failed_ids:
                issues.append('The two actual original engine failures were not both reproduced')
        tests['failedMethodCount'] = len(failed_ids)
        tests['passedMethodCount'] = tests['count'] - len(failed_ids) - len({x['identity'] for x in tests['skipped']})
    else:
        issues.append('Actual XCTest XML is missing')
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
    ]
    for relative, expected_count in references:
        path = ROOT / relative
        if not path.is_file():
            issues.append('Missing actual reference receipt: ' + relative)
            continue
        record = json.loads(path.read_text())
        entry = {key: record.get(key) for key in
                 ('sourceCommit', 'sourceFingerprint', 'caseCount', 'cliPassed', 'mcpPassed',
                  'passed', 'verificationIssues', 'binarySHA256', 'adjacentResourceSHA256')}
        if relative.startswith('artifacts/list-control-reference/'):
            entry['cliPassed'] = sum(item.get('cliPassed') is True for item in record.get('results', []))
            entry['mcpPassed'] = sum(item.get('mcpPassed') is True for item in record.get('results', []))
        entry.update(path=relative, sha256=digest(path))
        result['referenceChecks'].append(entry)
        if record.get('sourceCommit') != result['sourceCommit'] or record.get('sourceFingerprint') != result['sourceFingerprint']:
            issues.append('Reference source mismatch: ' + relative)
        if record.get('verificationIssues') or record.get('caseCount') != expected_count:
            issues.append('Incomplete or invalid protocol verification: ' + relative)
        original_rref = result['phase'] == 'before' and relative.startswith('artifacts/complex-matrix-rref/')
        if original_rref:
            if len(record.get('results', [])) != 31:
                issues.append('All original 31 request/reply pairs must be retained')
            if entry.get('cliPassed') == 31 or entry.get('mcpPassed') == 31:
                issues.append('The original nonreal RREF failure did not occur on both helpers')
        elif (record.get('passed') is not True or entry.get('cliPassed') != expected_count
              or entry.get('mcpPassed') != expected_count):
            issues.append('A fixed mathematical reference failed: ' + relative)
        if relative.startswith('artifacts/complex-matrix-rref/'):
            result['rawRREFReferenceJSONBase64'] = base64.b64encode(path.read_bytes()).decode()
    abi_path = ROOT / 'artifacts/complex-matrix-inverse-native/Results.json'
    if abi_path.is_file():
        abi = json.loads(abi_path.read_text())
        result['retainedInverseABI'] = abi
        result['retainedInverseABISHA256'] = digest(abi_path)
        if (abi.get('sourceCommit') != result['sourceCommit'] or abi.get('sourceFingerprint') != result['sourceFingerprint']
                or abi.get('caseCount') != 42 or abi.get('passedCount') != 42 or abi.get('passed') is not True
                or abi.get('verificationIssues')):
            issues.append('The retained 42 actual rational inverse ABI checks failed')
    else:
        issues.append('Retained rational inverse ABI receipt is missing')
    native_path = ROOT / 'artifacts/native-math/IndependentReferenceResults.json'
    if native_path.is_file():
        native = json.loads(native_path.read_text())
        gaussian = native.get('gaussianDeterminant', {})
        result['retainedNativeMath'] = native
        result['retainedNativeMathSHA256'] = digest(native_path)
        if (native.get('result') != 'passed' or len(gaussian.get('checks', [])) != 20
                or len(gaussian.get('inverseChecks', [])) != 10
                or gaussian.get('symbol') != 'gr_mat_det_fflu'
                or gaussian.get('inverseSymbol') != 'gr_mat_nonsingular_solve_den_fflu'):
            issues.append('The retained actual Gaussian determinant/inverse ABI checks failed')
    else:
        issues.append('Retained native math ABI receipt is missing')
    if result['phase'] == 'after':
        rref_abi = ROOT / 'artifacts/complex-matrix-rref-native/Results.json'
        if rref_abi.is_file():
            native = json.loads(rref_abi.read_text())
            result['rrefNativeABI'] = native
            result['rrefNativeABISHA256'] = digest(rref_abi)
            if (native.get('sourceCommit') != result['sourceCommit']
                    or native.get('sourceFingerprint') != result['sourceFingerprint']
                    or native.get('caseCount') != 26 or native.get('passedCount') != 26
                    or native.get('passed') is not True or native.get('verificationIssues')
                    or native.get('symbol') != 'gr_mat_rref_den_fflu'):
                issues.append('The actual bounded nonreal RREF ABI verification failed')
        else:
            issues.append('Actual nonreal RREF ABI receipt is missing')
    result['evidenceValid'] = not issues
    result['passed'] = not issues and not tests['failures'] and not tests['skipped']
    data = (json.dumps(result, ensure_ascii=False, indent=2) + '\n').encode()
    (OUTPUT / 'ValidationResults.json').write_bytes(data)
    print('AXIOM_COMPLEX_RREF_SUMMARY ' + json.dumps({key: result[key] for key in
        ('sourceCommit', 'sourceFingerprint', 'phase', 'referenceChecks', 'verificationIssues', 'passed')}))
    print('AXIOM_COMPLEX_RREF_RECEIPT_BEGIN')
    encoded = base64.b64encode(data).decode()
    for offset in range(0, len(encoded), 12000):
        print(encoded[offset:offset + 12000])
    print('AXIOM_COMPLEX_RREF_RECEIPT_END')
    return 0 if result['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
