#!/usr/bin/env python3
"""Preserve actual partial-fraction failures and passes without replacing product evidence."""
import base64
import hashlib
import json
import os
from pathlib import Path
import xml.etree.ElementTree as ET

from release_gate import source_fingerprint
from test_formula_context_reference import git_metadata
from version import ROOT

OUTPUT = ROOT / 'artifacts/rational-partial-fractions'
METHODS = {
    'testDistinctLinearFactorsOnEveryOriginalConnectedComponent',
    'testRepeatedLinearFactorsAndNonmonicContent',
    'testQuadraticFactorsAndRepeatedQuadraticsHaveIndependentIncrements',
    'testPolynomialPartAndCancelledHolesRetainOriginalDomains',
    'testAuxiliaryNamesAndDegreeModeDoNotCaptureGeneratedBuiltins',
    'testUserDefinitionAndAlternateVariablePreserveActualIntegrand',
    'testExistingLargeCoefficientSubstitutionIsNotRestrictedByNewFactoringBudget',
    'testNewPartialFractionNativeResourceLimitIsNotSilentlyDiscarded',
    'testCancellationRemainsCancellation',
}


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    OUTPUT.mkdir(parents=True, exist_ok=True)
    result = dict(schemaVersion=1, sourceCommit=git_metadata('rev-parse', 'HEAD'),
                  sourceFingerprint=source_fingerprint(),
                  worktreeChanges=git_metadata('status', '--porcelain').splitlines(),
                  phase=os.environ['AXIOM_PARTIAL_FRACTIONS_PHASE'], verificationIssues=[],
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
            if group == 'AxiomMathTests.RationalPartialFractionIntegrationTests':
                result['xctest']['methods'].append(name)
            for tag in ('failure', 'error', 'skipped'):
                for detail in case.findall(tag):
                    target = 'skipped' if tag == 'skipped' else 'failures'
                    result['xctest'][target].append(dict(classname=group, name=name,
                        tag=tag, message=detail.get('message'), detail=detail.text))
        observed = result['xctest']['methods']
        if len(observed) != len(METHODS) or set(observed) != METHODS:
            result['verificationIssues'].append('The nine fixed integration XCTest methods did not all execute')
        if result['xctest']['count'] != (41 if result['phase'] == 'after' else 39):
            result['verificationIssues'].append('All 30 retained, nine original new and any after-only quadratic control methods must execute')
    else:
        result['verificationIssues'].append('Actual XCTest XML is missing')
    if result['phase'] == 'after':
        extra = ROOT / 'Tests/AxiomMathTests/RationalPartialFractionQuadraticTests.swift'
        if not extra.is_file():
            result['verificationIssues'].append('Additional fixed quadratic-control source is missing')
        else:
            result['additionalTestSHA256'] = {str(extra.relative_to(ROOT)): digest(extra)}
        if xml.is_file():
            expected = {'testRepeatedRealQuadraticsOnAllThreeComponents',
                        'testShiftedNonmonicRepeatedQuadraticWithLinearNumerator'}
            observed = [case.get('name', '') for case in ET.parse(xml).getroot().iter('testcase')
                        if case.get('classname') == 'AxiomMathTests.RationalPartialFractionQuadraticTests']
            if len(observed) != 2 or set(observed) != expected:
                result['verificationIssues'].append('Both additional discriminant/translation controls must execute')
    result['referenceChecks'] = []
    for relative, count in [
        ('artifacts/rational-partial-fractions/ReferenceResults.json', 20),
        ('artifacts/polynomial-factor/ReferenceResults.json', 21),
        ('artifacts/sturm-zero-root-solve/ReferenceResults.json', 22),
        ('artifacts/list-control-reference/ReferenceResults.json', 32),
    ]:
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
        if relative.startswith('artifacts/rational-partial-fractions/'):
            result['rawReferenceJSONBase64'] = base64.b64encode(path.read_bytes()).decode()
            if len(record.get('results', [])) != 20:
                result['verificationIssues'].append('All 20 fixed integration cases did not execute through both helpers')
    result['fixedSHA256'] = {str(path.relative_to(ROOT)): digest(path) for path in [
        ROOT / 'Docs/ValidationCases/RationalPartialFractionIntegration.json',
        ROOT / 'script/test_rational_partial_fractions_reference.py',
        ROOT / 'Tests/AxiomMathTests/RationalPartialFractionIntegrationTests.swift',
        ROOT / 'Tests/AxiomMathTests/ElementaryIntegrationTests.swift',
        ROOT / 'Tests/AxiomMathTests/IntegrationFunctionContextTests.swift',
        ROOT / 'Tests/AxiomAutomationTests/IntegrationContextOperationTests.swift',
        ROOT / 'Docs/ValidationCases/SturmZeroRootSolve.json',
        ROOT / 'Tests/Fixtures/polynomial-factor-reference.json',
        ROOT / 'Docs/ValidationCases/ListControl.json',
    ]}
    result['passed'] = (not result['verificationIssues'] and not result['xctest']['failures']
                        and not result['xctest']['skipped'])
    data = (json.dumps(result, ensure_ascii=False, indent=2) + '\n').encode()
    (OUTPUT / 'ValidationResults.json').write_bytes(data)
    print('AXIOM_PARTIAL_FRACTIONS_SUMMARY ' + json.dumps({key: result[key] for key in
        ('sourceCommit', 'sourceFingerprint', 'phase', 'referenceChecks', 'verificationIssues', 'passed')}))
    print('AXIOM_PARTIAL_FRACTIONS_RECEIPT_BEGIN')
    encoded = base64.b64encode(data).decode()
    for offset in range(0, len(encoded), 12000):
        print(encoded[offset:offset + 12000])
    print('AXIOM_PARTIAL_FRACTIONS_RECEIPT_END')
    return 0 if result['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
