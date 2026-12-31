#!/usr/bin/env python3
"""Retain actual zero-root XCTest/XML and raw helper evidence, including failures."""
import base64
import hashlib
import json
import os
from pathlib import Path
import xml.etree.ElementTree as ET

from release_gate import source_fingerprint
from test_formula_context_reference import git_metadata
from version import ROOT

OUTPUT = ROOT / 'artifacts/sturm-zero-root-solve'
METHODS = {
    'testPositiveIrreducibleFactorsHaveProvenEmptyRealZeroSets',
    'testOriginalRationalAndIrrationalDomainExclusionsRemainAttached',
    'testOtherFactorRootsAndClosedIntervalEndpointsStayComplete',
    'testPositiveRootCountsAndFactorsBeyondTheNarrowABIStayUnresolved',
    'testLearningUsesTheActualEmptyFactorProofAndKeepsUnresolvedSiblings',
    'testNativeInputBudgetIsNotConvertedToAnEmptySolution',
    'testCancellationPropagatesBeforeAnyEmptyFactorProof',
}


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    OUTPUT.mkdir(parents=True, exist_ok=True)
    result = dict(schemaVersion=1, sourceCommit=git_metadata('rev-parse', 'HEAD'),
                  sourceFingerprint=source_fingerprint(),
                  worktreeChanges=git_metadata('status', '--porcelain').splitlines(),
                  phase=os.environ['AXIOM_STURM_PHASE'], verificationIssues=[],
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
            if group == 'AxiomMathTests.SturmZeroRootSolveTests':
                result['xctest']['methods'].append(name)
            for tag in ('failure', 'error', 'skipped'):
                for detail in case.findall(tag):
                    target = 'skipped' if tag == 'skipped' else 'failures'
                    result['xctest'][target].append(dict(classname=group, name=name,
                        tag=tag, message=detail.get('message'), detail=detail.text))
        observed = result['xctest']['methods']
        if len(observed) != len(METHODS) or set(observed) != METHODS:
            result['verificationIssues'].append('The seven fixed zero-root XCTest methods did not all execute')
    else:
        result['verificationIssues'].append('Actual XCTest XML is missing')
    result['referenceChecks'] = []
    for relative in [
        'artifacts/sturm-zero-root-solve/ReferenceResults.json',
        'artifacts/native-polynomial-solve/ReferenceResults.json',
        'artifacts/polynomial-exclusions/ReferenceResults.json',
        'artifacts/quadratic-projection/ReferenceResults.json'
    ]:
        path = ROOT / relative
        if not path.is_file():
            result['verificationIssues'].append('Missing actual reference receipt: ' + relative)
            continue
        record = json.loads(path.read_text())
        entry = {key: record.get(key) for key in
                 ('sourceCommit', 'sourceFingerprint', 'caseCount', 'cliPassed', 'mcpPassed',
                  'passed', 'verificationIssues', 'binarySHA256', 'adjacentResourceSHA256')}
        entry.update(path=relative, sha256=digest(path))
        result['referenceChecks'].append(entry)
        if record.get('sourceCommit') != result['sourceCommit'] or record.get('sourceFingerprint') != result['sourceFingerprint']:
            result['verificationIssues'].append('Reference source mismatch: ' + relative)
        if record.get('passed') is not True or record.get('verificationIssues'):
            result['verificationIssues'].append('Reference did not pass: ' + relative)
        if relative.startswith('artifacts/sturm-zero-root-solve/'):
            # Preserve the file bytes, not a reconstructed response summary.
            result['rawReferenceJSONBase64'] = base64.b64encode(path.read_bytes()).decode()
            if record.get('caseCount') != 22 or len(record.get('results', [])) != 22:
                result['verificationIssues'].append('All 22 fixed cases did not execute through both helpers')
    if result['phase'] == 'after':
        native = ROOT / 'artifacts/polynomial-real-root-count/Results.json'
        if native.is_file():
            record = json.loads(native.read_text())
            result['nativeRootCount'] = record
            result['nativeRootCountSHA256'] = digest(native)
            if (record.get('sourceCommit') != result['sourceCommit'] or record.get('passed') is not True
                    or record.get('caseCount') != 28 or record.get('passedCount') != 28
                    or record.get('verificationIssues')):
                result['verificationIssues'].append('The actual 28-case native root-count ABI check did not pass')
        else:
            result['verificationIssues'].append('Missing actual native root-count ABI receipt')
    result['fixedSHA256'] = {str(path.relative_to(ROOT)): digest(path) for path in [
        ROOT / 'Docs/ValidationCases/SturmZeroRootSolve.json',
        ROOT / 'script/test_sturm_zero_root_solve_reference.py',
        ROOT / 'Tests/AxiomMathTests/SturmZeroRootSolveTests.swift',
        ROOT / 'Docs/ValidationCases/NativePolynomialSolve.json',
        ROOT / 'Docs/ValidationCases/PolynomialExclusions.json',
        ROOT / 'Docs/ValidationCases/QuadraticProjection.json'
    ]}
    result['passed'] = (not result['verificationIssues'] and not result['xctest']['failures']
                        and not result['xctest']['skipped'])
    data = (json.dumps(result, ensure_ascii=False, indent=2) + '\n').encode()
    (OUTPUT / 'ValidationResults.json').write_bytes(data)
    print('AXIOM_STURM_SUMMARY ' + json.dumps({key: result[key] for key in
        ('sourceCommit', 'sourceFingerprint', 'phase', 'referenceChecks', 'verificationIssues', 'passed')}))
    print('AXIOM_STURM_RECEIPT_BEGIN')
    encoded = base64.b64encode(data).decode()
    for offset in range(0, len(encoded), 12000):
        print(encoded[offset:offset + 12000])
    print('AXIOM_STURM_RECEIPT_END')
    return 0 if result['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
