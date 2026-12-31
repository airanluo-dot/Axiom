#!/usr/bin/env python3
"""Actual CLI/MCP polynomial-solve checks with exact rational/surd references."""
import argparse
from collections import Counter
from datetime import datetime, timezone
from decimal import Decimal, localcontext
from fractions import Fraction as Q
import json
import math
from pathlib import Path
import platform
import re
import subprocess

from release_gate import source_fingerprint
from test_exact_geometry_reference import decoded_lines, digest, run
from test_formula_context_reference import git_metadata
from test_list_control_reference import adjacent_resources
from test_polynomial_factor_reference import invoke
from version import ROOT, version

FIXTURE = ROOT / 'Docs/ValidationCases/NativePolynomialSolve.json'
SURD = re.compile(r'^\(-\(([^()]*)\) ([+-]) builtin\(sqrt,([^()]*)\)\)/\(2\*\(([^()]*)\)\)$')


def decimal(q):
    return Decimal(q.numerator) / Decimal(q.denominator)


def reference_value(source):
    if source == 'plastic':
        # Independent test-only high-precision reference for x^3-x-1.
        value = Decimal('1.3')
        for _ in range(32):
            value -= (value ** 3 - value - 1) / (3 * value * value - 1)
        if abs(value ** 3 - value - 1) > Decimal('1e-100'):
            raise ValueError('Independent cubic reference did not converge')
        return value
    negative = source.startswith('-sqrt(')
    if source.startswith('sqrt(') or negative:
        return decimal(Q(source[6:-1] if negative else source[5:-1])).sqrt() * (-1 if negative else 1)
    return decimal(Q(source))


def surd_key(offset, sign, square):
    if square < 0: raise ValueError('An exact real root has a negative radical')
    numerator = math.isqrt(square.numerator); denominator = math.isqrt(square.denominator)
    if numerator * numerator == square.numerator and denominator * denominator == square.denominator:
        return ('rational', offset + sign * Q(numerator, denominator))
    return ('surd', offset, sign, square)


def reference_key(source):
    negative = source.startswith('-sqrt(')
    if source.startswith('sqrt(') or negative:
        return surd_key(Q(0), -1 if negative else 1, Q(source[6:-1] if negative else source[5:-1]))
    return ('rational', Q(source))


def exact_key(source):
    try:
        return ('rational', Q(source))
    except ValueError:
        match = SURD.fullmatch(source)
        if not match: raise ValueError('Unrecognized exact-root representation: ' + source)
        b, sign, discriminant, a = match.groups()
        a, b, discriminant = Q(a), Q(b), Q(discriminant)
        if not a: raise ValueError('An exact quadratic root divides by zero')
        multiplier = Q(-1 if sign == '-' else 1) / (2 * a)
        return surd_key(-b / (2 * a), -1 if multiplier < 0 else 1, multiplier * multiplier * discriminant)


def check_coordinates(actual, expected, limits, label):
    if not isinstance(actual, list) or len(actual) != len(expected):
        return [label + ' cardinality differs from the independent reference']
    issues = []
    for index, (number, source) in enumerate(zip(actual, expected)):
        if type(number) not in (int, float) or not math.isfinite(number):
            issues.append(label + ' contains an invalid/nonfinite coordinate'); continue
        reference = reference_value(source)
        if source == 'plastic':
            allowed = Decimal(limits['numericalCoordinateAbsoluteTolerance'])
        else:
            allowed = Decimal.from_float(math.ulp(float(reference))) * limits['maximumULPs']
        if abs(Decimal.from_float(float(number)) - reference) > allowed:
            issues.append(f'{label}[{index}] differs from its independent coordinate reference')
        if reference and number == 0:
            issues.append(label + ' lost a nonzero root coordinate')
    return issues


def check(case, output, error):
    issues = []
    try:
        if error is not None or not isinstance(output, dict):
            raise ValueError('Unexpected solve operation error: ' + str(error))
        expected = case['expected']
        if output.get('status') != expected['status']: issues.append('Solution status differs')
        if output.get('isComplete') is not expected['isComplete']: issues.append('Completeness claim differs')
        issues += check_coordinates(output.get('roots'), expected['roots'], expected, 'roots')
        exact = output.get('exactRoots')
        if not isinstance(exact, list) or not all(isinstance(value, str) for value in exact):
            issues.append('Missing exact-root strings')
        elif Counter(map(exact_key, exact)) != Counter(map(reference_key, expected['exactRoots'])):
            issues.append('Exact rational/surd root identities or multiplicities differ')
        if 'excludedPoints' in expected:
            issues += check_coordinates(output.get('excludedPoints'), expected['excludedPoints'], expected, 'excludedPoints')
        if not isinstance(output.get('method'), str) or not output['method']:
            issues.append('Missing method metadata')
        if not isinstance(output.get('notes'), list): issues.append('Missing solve notes')
    except (ValueError, KeyError, TypeError, ArithmeticError) as failure:
        issues.append(str(failure))
    return issues


def main(*, fixture_path=FIXTURE, default_output=ROOT / 'artifacts/native-polynomial-solve/ReferenceResults.json',
         check_case=check, entry_point=Path(__file__), scope=__doc__):
    parser = argparse.ArgumentParser(description=scope)
    parser.add_argument('--binary-dir', type=Path, default=ROOT / '.build/debug')
    parser.add_argument('--output', type=Path, default=default_output)
    parser.add_argument('--baseline', action='store_true')
    parser.add_argument('--binary-source-root', type=Path)
    args = parser.parse_args(); binary = args.binary_dir.resolve()
    cases = json.loads(fixture_path.read_text())['cases']
    if not cases or len({case['id'] for case in cases}) != len(cases):
        raise ValueError('Empty reference suite or duplicate case IDs')
    receipt = {'schemaVersion': 1, 'startedAt': datetime.now(timezone.utc).isoformat(), 'sourceCommit': git_metadata('rev-parse', 'HEAD'),
               'sourceFingerprint': source_fingerprint(), 'worktreeChanges': git_metadata('status', '--porcelain').splitlines(),
               'system': platform.system(), 'architecture': platform.machine(), 'baselineOnly': args.baseline, 'swiftWasRun': False,
               'fixture': str(fixture_path.relative_to(ROOT)), 'entryPointSHA256': digest(entry_point),
               'fixtureSHA256': digest(fixture_path), 'scriptSHA256': digest(Path(__file__)), 'caseCount': len(cases),
               'binarySHA256': {name: digest(binary / name) for name in ('axiom', 'axiom-mcp')},
               'adjacentResourceSHA256': adjacent_resources(binary), 'transcripts': {}, 'results': [], 'verificationIssues': [],
               'scope': scope + ' Neither full algebra nor UI acceptance is established.'}
    if args.binary_source_root:
        source = args.binary_source_root.resolve()
        receipt['separatelyInspectedBinarySource'] = {'path': str(source),
            'head': subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=source, text=True).strip(),
            'status': subprocess.check_output(['git', 'status', '--porcelain'], cwd=source, text=True).splitlines(),
            'limit': 'The inspected checkout is separate from the verifier source; executable hashes/resources identify the actual programs.'}
    try:
        version_call = run([binary / 'axiom', '--version']); receipt['transcripts']['version'] = version_call
        replies, issues = decoded_lines(version_call, 'CLI version'); receipt['verificationIssues'] += issues
        if len(replies) != 1: raise ValueError('Expected one actual version response')
        receipt['version'] = replies[0]
        if not args.baseline and (replies[0]['version'] != version()['semver'] or replies[0]['build'] != str(version()['build'])):
            raise ValueError('Built executable resources differ from this checkout version')
        cli, record, issues = invoke(binary, 'CLI', cases); receipt['transcripts']['CLI'] = record; receipt['verificationIssues'] += issues
        mcp, record, issues = invoke(binary, 'MCP', cases); receipt['transcripts']['MCP'] = record; receipt['verificationIssues'] += issues
        with localcontext() as context:
            context.prec = 140
            for case in cases:
                cr, co, ce, ci = cli[case['id']]; mr, mo, me, mi = mcp[case['id']]
                ci += check_case(case, co, ce); mi += check_case(case, mo, me)
                if co != mo or ce != me: mi.append('CLI/MCP results differ')
                receipt['results'].append({'id': case['id'], 'request': case['request'], 'expected': case['expected'],
                                           'CLI': {'passed': not ci, 'issues': ci, 'reply': cr},
                                           'MCP': {'passed': not mi, 'issues': mi, 'reply': mr}})
    except (ValueError, KeyError, TypeError, ArithmeticError) as failure:
        receipt['verificationIssues'].append(str(failure))
    receipt['sourceFingerprintAfter'] = source_fingerprint()
    if receipt['sourceFingerprintAfter'] != receipt['sourceFingerprint']: receipt['verificationIssues'].append('Source changed during verification')
    if (digest(fixture_path) != receipt['fixtureSHA256'] or digest(Path(__file__)) != receipt['scriptSHA256']
            or digest(entry_point) != receipt['entryPointSHA256']):
        receipt['verificationIssues'].append('Fixed references or checker changed during verification')
    if {name: digest(binary / name) for name in ('axiom', 'axiom-mcp')} != receipt['binarySHA256']:
        receipt['verificationIssues'].append('An actual executable changed during verification')
    if adjacent_resources(binary) != receipt['adjacentResourceSHA256']: receipt['verificationIssues'].append('Actual executable resources changed during verification')
    receipt['cliPassed'] = sum(item['CLI']['passed'] for item in receipt['results'])
    receipt['mcpPassed'] = sum(item['MCP']['passed'] for item in receipt['results'])
    receipt['passed'] = not receipt['verificationIssues'] and receipt['cliPassed'] == receipt['mcpPassed'] == len(cases)
    receipt['finishedAt'] = datetime.now(timezone.utc).isoformat()
    args.output.parent.mkdir(parents=True, exist_ok=True); args.output.write_text(json.dumps(receipt, indent=2) + '\n')
    print(json.dumps({key: receipt[key] for key in ('caseCount', 'cliPassed', 'mcpPassed', 'verificationIssues', 'passed')}))
    return 0 if receipt['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
