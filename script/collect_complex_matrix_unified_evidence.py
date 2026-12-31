#!/usr/bin/env python3
"""Preserve fixed unification failures and passes; no prior result substitutes for this source."""
import base64
import hashlib
import json
import os
from pathlib import Path
import xml.etree.ElementTree as ET

from release_gate import source_fingerprint
from test_formula_context_reference import git_metadata
from version import ROOT

OUTPUT = ROOT / 'artifacts/complex-matrix-unified'
METHODS = {
    'testScalarAndComplexDiagonalInverses',
    'testNondiagonalAndDenseGaussianRationalInverses',
    'testExactRealCellsAreNotProjectedBeforeComplexInversion',
    'testStructuredOperationPowersAndUserFunctionsShareTheInverse',
    'testUnselectedSingularBranchIsNotEvaluated',
    'testSingularDimensionsAndRepresentabilityHaveDistinctErrors',
    'testExtremeFiniteComponentsAndSmallestNonzeroComponent',
    'testScalarZeroOrientationsAreRetainedWhereDefinedByTheInput',
    'testOriginalMaximumDimensionIsNotHalvedByInternalRealBlocks',
    'testExpandedDenseWorkBudgetIsReportedExplicitly',
    'testCancellationRemainsCancellation',
}


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    OUTPUT.mkdir(parents=True, exist_ok=True)
    result = dict(schemaVersion=1, sourceCommit=git_metadata('rev-parse', 'HEAD'),
                  sourceFingerprint=source_fingerprint(),
                  worktreeChanges=git_metadata('status', '--porcelain').splitlines(),
                  phase=os.environ['AXIOM_COMPLEX_MATRIX_UNIFIED_PHASE'], verificationIssues=[],
                  nativeExecuted=False, fullFeatureAcceptance=False)
    identity = OUTPUT / 'SourceIdentity.json'
    if identity.is_file():
        result['sourceIdentity'] = json.loads(identity.read_text())
        if result['sourceIdentity']['sourceCommit'] != result['sourceCommit']:
            result['verificationIssues'].append('Source identity changed')
        if result['sourceIdentity']['sourceFingerprint'] != result['sourceFingerprint']:
            result['verificationIssues'].append('Product/test source fingerprint changed')
    else:
        result['verificationIssues'].append('The source identity step did not complete')
    xml = OUTPUT / 'Tests.xml'
    result['xctest'] = dict(count=0, groups={}, methods=[], failures=[], skipped=[])
    if xml.is_file():
        result['xctest']['xmlSHA256'] = digest(xml)
        result['xctest']['xml'] = xml.read_text()
        for case in ET.parse(xml).getroot().iter('testcase'):
            group, name = case.get('classname', ''), case.get('name', '')
            result['xctest']['count'] += 1
            result['xctest']['groups'][group] = result['xctest']['groups'].get(group, 0) + 1
            if group == 'AxiomAutomationTests.ComplexMatrixInverseTests':
                result['xctest']['methods'].append(name)
            for tag in ('failure', 'error', 'skipped'):
                for detail in case.findall(tag):
                    target = 'skipped' if tag == 'skipped' else 'failures'
                    result['xctest'][target].append(dict(classname=group, name=name,
                        tag=tag, message=detail.get('message'), detail=detail.text))
        observed = result['xctest']['methods']
        if len(observed) != len(METHODS) or set(observed) != METHODS:
            result['verificationIssues'].append('The eleven fixed complex inverse XCTest methods did not all execute')
        if result['xctest']['count'] != (47 if result['phase'] == 'after' else 39):
            result['verificationIssues'].append('The original 32, three retained scaling and four unification methods must execute; after also retains five determinant and three tolerance methods')
    else:
        result['verificationIssues'].append('Actual XCTest XML is missing')
    if result['phase'] in ('before', 'after'):
        extra_methods = set()
        if xml.is_file():
            for case in ET.parse(xml).getroot().iter('testcase'):
                if case.get('classname') == 'AxiomAutomationTests.ComplexMatrixInverseBoundaryTests':
                    extra_methods.add(case.get('name'))
        expected_extra = {
            'testLargeExactRatiosDoNotInheritTheOld4096ByteProjectionLimit',
            'testToleranceChecksRoundedResidualWithoutChangingExactRank',
        }
        if extra_methods != expected_extra:
            result['verificationIssues'].append('The two independent after-boundary controls did not execute')
        abi_path = ROOT / 'artifacts/complex-matrix-inverse-native/Results.json'
        if abi_path.is_file():
            result['nativeABI'] = json.loads(abi_path.read_text())
            result['nativeABISHA256'] = digest(abi_path)
            abi = result['nativeABI']
            if (abi.get('sourceCommit') != result['sourceCommit']
                    or abi.get('sourceFingerprint') != result['sourceFingerprint']
                    or abi.get('caseCount') != 42 or abi.get('passedCount') != 42
                    or abi.get('passed') is not True or abi.get('verificationIssues')):
                result['verificationIssues'].append('Actual same-source native inverse ABI verification failed')
        else:
            result['verificationIssues'].append('Actual native inverse ABI receipt is missing')
        result['additionalTestSHA256'] = {
            'Tests/AxiomAutomationTests/ComplexMatrixInverseBoundaryTests.swift':
                digest(ROOT / 'Tests/AxiomAutomationTests/ComplexMatrixInverseBoundaryTests.swift'),
            'Tests/AxiomAutomationTests/MatrixBridgeTests.swift':
                digest(ROOT / 'Tests/AxiomAutomationTests/MatrixBridgeTests.swift'),
        }
    result['referenceChecks'] = []
    references = [
        ('artifacts/complex-matrix-inverse/ReferenceResults.json', 32),
        ('artifacts/matrix-operations/ReferenceResults.json', 97),
        ('artifacts/matrix-range/ReferenceResults.json', 124),
        ('artifacts/small-eigen/ReferenceResults.json', 20),
        ('artifacts/list-control-reference/ReferenceResults.json', 32),
        ('artifacts/complex-matrix-unified/ReferenceResults.json', 7),
    ]
    if result['phase'] == 'after':
        references.append(('artifacts/complex-matrix-determinant/ReferenceResults.json', 27))
    for relative, count in references:
        path = ROOT / relative
        if not path.is_file():
            result['verificationIssues'].append('Missing actual reference receipt: ' + relative)
            continue
        record = json.loads(path.read_text())
        entry = {key: record.get(key) for key in
                 ('sourceCommit', 'sourceFingerprint', 'caseCount', 'cliPassed', 'mcpPassed',
                  'passed', 'verificationIssues', 'binarySHA256', 'adjacentResourceSHA256', 'requestCounts')}
        if relative.startswith('artifacts/list-control-reference/'):
            # This retained checker records per-case protocol booleans instead
            # of aggregate counts. Count those actual observations explicitly.
            entry['cliPassed'] = sum(item.get('cliPassed') is True for item in record.get('results', []))
            entry['mcpPassed'] = sum(item.get('mcpPassed') is True for item in record.get('results', []))
        entry.update(path=relative, sha256=digest(path))
        result['referenceChecks'].append(entry)
        if record.get('sourceCommit') != result['sourceCommit'] or record.get('sourceFingerprint') != result['sourceFingerprint']:
            result['verificationIssues'].append('Reference source mismatch: ' + relative)
        if record.get('passed') is not True or record.get('verificationIssues'):
            result['verificationIssues'].append('Reference did not pass: ' + relative)
        if entry.get('caseCount') != count or entry.get('cliPassed') != count or entry.get('mcpPassed') != count:
            result['verificationIssues'].append('A fixed reference case set is incomplete or failed: ' + relative)
        if relative.startswith('artifacts/complex-matrix-inverse/'):
            result['rawReferenceJSONBase64'] = base64.b64encode(path.read_bytes()).decode()
            if len(record.get('results', [])) != 32:
                result['verificationIssues'].append('All 32 fixed inverse cases did not execute through both helpers')
    if xml.is_file():
        observed_groups = {}
        for case in ET.parse(xml).getroot().iter('testcase'):
            observed_groups.setdefault(case.get('classname'), []).append(case.get('name'))
        required = {
            'AxiomMathTests.GaussianInverseScalingTests': {
                'testInverseRestoresDifferentRowScalesOnOutputColumns',
                'testDenseInversePreservesDifferencesThatWouldDisappearInBinary64',
                'testPermutedScalarExactReciprocalKeepsSignedZero',
            },
            'AxiomAutomationTests.UnifiedComplexMatrixInverseTests': {
                'testBareAndInstalledEnginesShareRoundedResidualValidation',
                'testDenseGaussianWorkRangeHasIndependentClosedForm',
                'testPermutedMaximumDimensionRetainsReciprocalZeroOrientation',
                'testBareEngineRetainsWideExactRationalComponents',
            },
        }
        if result['phase'] == 'after':
            required['AxiomMathTests.ComplexInverseToleranceTests'] = {
                'testRoundedUnitFractionHonorsBothSidesOfItsResidual',
                'testInconclusiveEntryBoundUsesActualTwoSidedResidual',
                'testExactlyRepresentedSubnormalSurvivesStrictTolerance',
            }
        for group, expected in required.items():
            observed = observed_groups.get(group, [])
            if len(observed) != len(expected) or set(observed) != expected:
                result['verificationIssues'].append('Missing or duplicate fixed public API methods: ' + group)
        if result['phase'] == 'after' and len(observed_groups.get('AxiomMathTests.GaussianDeterminantTests', [])) != 5:
            result['verificationIssues'].append('Five retained Gaussian determinant methods did not execute')
    unified = OUTPUT / 'ReferenceResults.json'
    if unified.is_file():
        result['rawUnifiedReferenceJSONBase64'] = base64.b64encode(unified.read_bytes()).decode()
    if result['phase'] == 'after':
        native_math = ROOT / 'artifacts/native-math/IndependentReferenceResults.json'
        if native_math.is_file():
            result['nativeMathRawJSONBase64'] = base64.b64encode(native_math.read_bytes()).decode()
            result['nativeMathSHA256'] = digest(native_math)
            native = json.loads(native_math.read_text())
            gaussian = native.get('gaussianDeterminant', {})
            if (native.get('result') != 'passed' or len(gaussian.get('checks', [])) != 20
                    or len(gaussian.get('inverseChecks', [])) != 10
                    or gaussian.get('symbol') != 'gr_mat_det_fflu'
                    or gaussian.get('inverseSymbol') != 'gr_mat_nonsingular_solve_den_fflu'):
                result['verificationIssues'].append('All 20 determinant and 10 inverse actual Gaussian ABI controls must pass')
        else:
            result['verificationIssues'].append('Retained native math and Gaussian ABI receipt is missing')
    result['fixedSHA256'] = {str(path.relative_to(ROOT)): digest(path) for path in [
        ROOT / 'Docs/ValidationCases/ComplexMatrixInverse.json',
        ROOT / 'script/test_complex_matrix_inverse_reference.py',
        ROOT / 'Tests/AxiomAutomationTests/ComplexMatrixInverseTests.swift',
        ROOT / 'Tests/AxiomAutomationTests/MatrixExpressionTests.swift',
        ROOT / 'Tests/AxiomNumericsTests/MatrixRangeReplayTests.swift',
        ROOT / 'Tests/AxiomNumericsTests/SmallEigenTests.swift',
        ROOT / 'Docs/ValidationCases/MatrixOperations.json',
        ROOT / 'Docs/ValidationCases/MatrixRange.json',
        ROOT / 'Docs/ValidationCases/SmallEigen.json',
        ROOT / 'Docs/ValidationCases/ListControl.json',
        ROOT / 'Tests/AxiomAutomationTests/ComplexMatrixInverseBoundaryTests.swift',
        ROOT / 'Tests/AxiomAutomationTests/MatrixBridgeTests.swift',
        ROOT / 'Tests/AxiomMathTests/GaussianInverseScalingTests.swift',
        ROOT / 'Tests/AxiomAutomationTests/UnifiedComplexMatrixInverseTests.swift',
        ROOT / 'Docs/ValidationCases/ComplexMatrixInverseUnified.json',
        ROOT / 'script/test_complex_matrix_inverse_unified_reference.py',
    ]}
    result['passed'] = (not result['verificationIssues'] and not result['xctest']['failures']
                        and not result['xctest']['skipped'])
    data = (json.dumps(result, ensure_ascii=False, indent=2) + '\n').encode()
    (OUTPUT / 'ValidationResults.json').write_bytes(data)
    print('AXIOM_COMPLEX_MATRIX_UNIFIED_SUMMARY ' + json.dumps({key: result[key] for key in
        ('sourceCommit', 'sourceFingerprint', 'phase', 'referenceChecks', 'verificationIssues', 'passed')}))
    print('AXIOM_COMPLEX_MATRIX_UNIFIED_RECEIPT_BEGIN')
    encoded = base64.b64encode(data).decode()
    for offset in range(0, len(encoded), 12000):
        print(encoded[offset:offset + 12000])
    print('AXIOM_COMPLEX_MATRIX_UNIFIED_RECEIPT_END')
    return 0 if result['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
