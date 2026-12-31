#!/usr/bin/env python3
"""Verify natural-language precision and document context through real helpers."""
import argparse
import copy
from datetime import datetime, timezone
from decimal import Decimal, localcontext, ROUND_HALF_EVEN
import json
import math
from pathlib import Path
import platform
import re
import subprocess

from release_gate import source_fingerprint
from test_formula_context_reference import ProtocolRunner, digest, git_metadata
from test_list_control_reference import adjacent_resources
from version import ROOT, version

FIXTURE = ROOT / 'Docs/ValidationCases/NaturalPrecisionContext.json'
OUTPUT = ROOT / 'artifacts/natural-precision/ReferenceResults.json'


def require(condition, message):
    if not condition:
        raise ValueError(message)


def check(case, packet, document):
    issues = list(packet['issues'])
    try:
        value, expected = packet['value'], case['expected']
        require(not issues and isinstance(value, dict), 'The actual shared operation did not return a successful object')
        kind = expected['kind']
        if kind == 'integral':
            actual = value.get('value')
            require(type(actual) in (float, int) and math.isfinite(actual), 'Integral is not finite')
            require(abs(actual - expected['value']) <= 1e-9, 'Integral differs from the independent exact polynomial reference')
            require(value.get('converged') is True, 'The integral did not report convergence')
        elif kind == 'solve':
            for key in ('status', 'isComplete', 'roots', 'exactRoots'):
                require(value.get(key) == expected[key], 'Equation ' + key + ' differs from the exact reference')
        elif kind == 'decimal':
            with localcontext() as context:
                context.prec = expected['digits'] + 30
                reference = (Decimal(expected['numerator']) / Decimal(expected['denominator'])).quantize(
                    Decimal(1).scaleb(-expected['digits']), rounding=ROUND_HALF_EVEN)
            require(value.get('decimal') == format(reference, 'f'), 'Scalar high precision differs from independent Decimal rounding')
        elif kind == 'preview':
            require(value.get('operation') == expected['operation'], 'Preview selected a different ordinary operation')
            arguments = copy.deepcopy(expected['arguments'])
            arguments['document'] = document
            require(value.get('arguments') == arguments, 'Preview discarded or changed the source document or requested operands/precision')
        else:
            raise ValueError('Unknown independent reference kind')
    except (ValueError, TypeError, KeyError, ArithmeticError) as error:
        issues.append(str(error))
    return issues


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir', type=Path, default=ROOT / '.build/debug')
    parser.add_argument('--output', type=Path, default=OUTPUT)
    args = parser.parse_args()
    binary, output = args.binary_dir.resolve(), args.output.resolve()
    receipt = {'schemaVersion': 1, 'recordedAt': datetime.now(timezone.utc).isoformat(),
               'sourceCommit': None, 'system': platform.system(), 'architecture': platform.machine(),
               'verificationIssues': [], 'results': [], 'rawTranscripts': {}, 'passed': False,
               'nativeUIExecuted': False, 'releaseAcceptance': 'pending'}
    runners = {}
    try:
        source = git_metadata('rev-parse', 'HEAD')
        require(re.fullmatch('[0-9a-f]{40}', source) is not None, 'Missing actual source commit')
        fixture = json.loads(FIXTURE.read_text())
        cases, document = fixture['cases'], fixture['document']
        require(fixture.get('schemaVersion') == 1 and len(cases) == fixture['expectedCaseCount']
                and len({case['id'] for case in cases}) == len(cases), 'Fixed case inventory differs')
        receipt.update(sourceCommit=source, sourceFingerprint=source_fingerprint(),
                       worktreeChanges=git_metadata('status', '--porcelain').splitlines(),
                       fixtureSHA256=digest(FIXTURE), scriptSHA256=digest(Path(__file__)),
                       binarySHA256={name: digest(binary / name) for name in ('axiom', 'axiom-mcp')},
                       adjacentResourceSHA256=adjacent_resources(binary), reference=fixture['reference'])
        version_call = subprocess.run([str(binary / 'axiom'), '--version'], cwd=ROOT, capture_output=True, text=True, timeout=30)
        receipt['versionTranscript'] = {'exitCode': version_call.returncode, 'stdout': version_call.stdout, 'stderr': version_call.stderr}
        require(version_call.returncode == 0 and not version_call.stderr.strip(), 'Real helper version failed')
        actual_version = json.loads(version_call.stdout)
        receipt['version'] = actual_version
        require(actual_version.get('version') == version()['semver']
                and actual_version.get('build') == str(version()['build']), 'Helper version differs from source')
        requests = {}
        for case in cases:
            arguments = copy.deepcopy(case['arguments'])
            arguments['document'] = copy.deepcopy(document)
            requests[case['id']] = {'operation': case['operation'], 'arguments': arguments}
        protocols = {}
        for name in ('CLI', 'MCP'):
            runner = ProtocolRunner(binary, name, actual_version)
            runners[name] = runner
            try:
                packets = runner.exchange(requests)
                protocols[name] = {case['id']: dict(packets[case['id']],
                    issues=check(case, packets[case['id']], document)) for case in cases}
            except Exception as error:
                receipt['verificationIssues'].append(name + ': ' + type(error).__name__ + ': ' + str(error))
                protocols[name] = {}
        for case in cases:
            cli, mcp = protocols['CLI'].get(case['id']), protocols['MCP'].get(case['id'])
            agreement = []
            if cli and mcp and not cli['issues'] and not mcp['issues'] and cli['value'] != mcp['value']:
                agreement.append('CLI and MCP returned different successful values')
            receipt['results'].append(dict(case,
                CLI=cli, MCP=mcp, agreementIssues=agreement,
                cliPassed=bool(cli and not cli['issues']),
                mcpPassed=bool(mcp and not mcp['issues'] and not agreement)))
        require(git_metadata('rev-parse', 'HEAD') == source and source_fingerprint() == receipt['sourceFingerprint'],
                'Actual source changed during verification')
        require(digest(FIXTURE) == receipt['fixtureSHA256'] and digest(Path(__file__)) == receipt['scriptSHA256'],
                'Fixed input or verifier changed during verification')
        require(all(digest(binary / name) == value for name, value in receipt['binarySHA256'].items())
                and adjacent_resources(binary) == receipt['adjacentResourceSHA256'], 'Real helpers or resources changed during verification')
    except Exception as error:
        receipt['verificationIssues'].append(type(error).__name__ + ': ' + str(error))
    receipt['rawTranscripts'] = {name: runner.transcripts for name, runner in runners.items()}
    receipt['caseCount'] = len(receipt['results'])
    receipt['cliPassed'] = sum(row['cliPassed'] for row in receipt['results'])
    receipt['mcpPassed'] = sum(row['mcpPassed'] for row in receipt['results'])
    receipt['failedCases'] = [row['id'] for row in receipt['results'] if not row['cliPassed'] or not row['mcpPassed']]
    expected_count = json.loads(FIXTURE.read_text())['expectedCaseCount']
    receipt['passed'] = (not receipt['verificationIssues'] and not receipt['failedCases']
                         and receipt['caseCount'] == receipt['cliPassed'] == receipt['mcpPassed'] == expected_count)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + '\n')
    print(json.dumps({key: receipt[key] for key in ('sourceCommit', 'caseCount', 'cliPassed', 'mcpPassed',
                                                  'failedCases', 'verificationIssues', 'passed')}))
    return 0 if receipt['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
