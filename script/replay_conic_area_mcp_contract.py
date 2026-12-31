#!/usr/bin/env python3
"""Replay the immutable Build 75 area replies through the old and repaired fixture contracts.

This observes original responses only. It never starts CLI/MCP, creates a user
document, substitutes an expected result, or claims a new product execution.
"""
import argparse
from copy import deepcopy
from datetime import datetime, timezone
import hashlib
import importlib.util
import json
from pathlib import Path

from release_gate import source_fingerprint
from test_conic_area_reference import check as current_check
from test_polynomial_factor_reference import scalar_result
from test_exact_geometry_reference import unpack_cli, unpack_mcp
from test_formula_context_reference import git_metadata
from version import ROOT

BEFORE = ROOT/'Docs/Evidence/ConicAreaMCPContract/Before'
SOURCE = BEFORE/'Source.json'
TARGET = 'stored-document-measure'
ORIGINAL_IDS = {
    'sourceCommit': '8b6f40954c2ed392ef7839be9ec05658e3d81823',
    'sourceFingerprint': '634e0a2202a2fe318f267da4aa9f03e1806b17efc7c315fb2ae481cd81509893',
}


def digest(raw):
    return hashlib.sha256(raw).hexdigest()


def evaluate(case, record, checker):
    cli, cli_error, cli_issues = unpack_cli(record['CLI']['reply'])
    mcp, mcp_error, mcp_issues = unpack_mcp(
        record['MCP']['reply'], numeric_scalar=scalar_result(case))
    if record['MCP']['reply'].get('id') != case['id']:
        mcp_issues.append('Original MCP reply identity differs from its request')
    cli_issues += checker(case, cli, cli_error)
    mcp_issues += checker(case, mcp, mcp_error)
    if cli != mcp or cli_error != mcp_error:
        mcp_issues.append('CLI/MCP results differ')
    return {'CLI': {'passed': not cli_issues, 'issues': cli_issues},
            'MCP': {'passed': not mcp_issues, 'issues': mcp_issues}}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path,
                        default=ROOT/'artifacts/conic-area-mcp-contract/ReplayResults.json')
    args = parser.parse_args()
    fingerprint = source_fingerprint()
    source = json.loads(SOURCE.read_text())
    before_raw = (BEFORE/'Fixture.json').read_bytes()
    if digest(before_raw) != source['fixtureSHA256']:
        raise ValueError('Original failing fixture bytes changed')
    before = json.loads(before_raw)
    current_raw = (ROOT/'Docs/ValidationCases/ConicArea.json').read_bytes()
    current = json.loads(current_raw)
    repaired_only = deepcopy(before)
    target = [case for case in repaired_only['cases'] if case['id'] == TARGET]
    if len(target) != 1 or 'numericScalar' in target[0]:
        raise ValueError('The fixed negative fixture must retain the lost scalar declaration')
    target[0]['numericScalar'] = True
    if current != repaired_only:
        raise ValueError('The repair must change only the original numeric scalar declaration')
    before_cases, after_cases = before['cases'], current['cases']
    if len(before_cases) != 38 or len({case['id'] for case in before_cases}) != 38:
        raise ValueError('Expected the original 38 distinct requests')
    before_checker_path = BEFORE/'Checker.py'
    if digest(before_checker_path.read_bytes()) != source['checkerSHA256']:
        raise ValueError('Original checker bytes changed')
    spec = importlib.util.spec_from_file_location('original_conic_area_checker', before_checker_path)
    original_checker = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(original_checker)
    report = {
        'schemaVersion': 1, 'sourceCommit': git_metadata('rev-parse', 'HEAD'),
        'sourceFingerprint': fingerprint, 'recordedAtUTC': datetime.now(timezone.utc).isoformat(),
        'originalSource': source, 'beforeFixtureSHA256': digest(before_raw),
        'repairedFixtureSHA256': digest(current_raw),
        'beforeCheckerSHA256': digest(before_checker_path.read_bytes()),
        'afterCheckerSHA256': digest((ROOT/'script/test_conic_area_reference.py').read_bytes()),
        'caseCount': 38, 'configurations': [], 'verificationIssues': [],
        'productExecution': False, 'nativeExecution': False,
        'scope': 'Original Debug/Release replies, byte-verified against the official archive readback, evaluated through original and repaired fixture metadata. Fresh helpers are a separate workflow step.',
    }
    for info in source['receipts']:
        raw = (ROOT/info['path']).read_bytes()
        if len(raw) != info['bytes'] or digest(raw) != info['sha256']:
            raise ValueError('Original helper receipt bytes changed: ' + info['configuration'])
        receipt = json.loads(raw)
        if any(receipt.get(key) != value for key, value in ORIGINAL_IDS.items()):
            raise ValueError('Original helper source identity changed')
        if receipt.get('caseCount') != 38 or receipt.get('cliPassed') != 38 or receipt.get('mcpPassed') != 37 or receipt.get('verificationIssues'):
            raise ValueError('Unexpected original area summary')
        originals = receipt['results']
        if [row['id'] for row in originals] != [case['id'] for case in before_cases]:
            raise ValueError('Original request identities or order changed')
        failed = [row['id'] for row in originals if not row['CLI']['passed'] or not row['MCP']['passed']]
        if failed != [TARGET]:
            raise ValueError('The nested original outcomes do not contain exactly the observed failure')
        rows = []
        for old_case, new_case, original in zip(before_cases, after_cases, originals):
            if original['request'] != old_case['request'] or original['expected'] != old_case['expected']:
                raise ValueError('Original mathematical input or expectation changed: ' + old_case['id'])
            old = evaluate(old_case, original, original_checker.check)
            new = evaluate(new_case, original, current_check)
            for interface in ('CLI', 'MCP'):
                if old[interface] != {key: original[interface][key] for key in ('passed', 'issues')}:
                    raise ValueError('Old checker no longer reproduces the original issues: ' + old_case['id'])
                if not new[interface]['passed']:
                    raise ValueError('Repaired checker rejected an original result: ' + old_case['id'])
            rows.append({'id': old_case['id'], 'before': old, 'after': new})
        report['configurations'].append({
            **info, 'before': {'cliPassed': 38, 'mcpPassed': 37, 'failedCases': failed},
            'after': {'cliPassed': 38, 'mcpPassed': 38}, 'results': rows,
            'originalMissingDeclarationStillRejected': True,
        })
    if source_fingerprint() != fingerprint:
        raise ValueError('Source changed during replay')
    report.update(passed=True, finishedAt=datetime.now(timezone.utc).isoformat())
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(report, indent=2) + '\n')
    print(json.dumps({
        'caseCount': report['caseCount'], 'configurations': [
            {key: row[key] for key in ('configuration', 'before', 'after',
                                      'originalMissingDeclarationStillRejected')}
            for row in report['configurations']],
        'passed': True, 'productExecution': False,
    }))
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
