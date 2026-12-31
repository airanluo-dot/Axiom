#!/usr/bin/env python3
"""Verify original polynomial restrictions and exact exclusions through real CLI and MCP."""
from collections import Counter
from decimal import Decimal
from fractions import Fraction as Q
import json
import math
from pathlib import Path
import re

from test_native_polynomial_solve_reference import decimal, exact_key, main, reference_value, surd_key
from version import ROOT


FIXTURE = ROOT / 'Docs/ValidationCases/PolynomialExclusions.json'
SHIFTED_ROOT = re.compile(r'^(.*?)([+-]?)sqrt\(([^()]+)\)$')


def reference(source):
    """An exact key and independent coordinate for rational or shifted-surd input."""
    if source == 'plastic':
        return None, reference_value(source)
    match = SHIFTED_ROOT.fullmatch(source)
    if match:
        shift, operator, radicand = match.groups()
        center, sign, square = Q(shift or 0), -1 if operator == '-' else 1, Q(radicand)
        return surd_key(center, sign, square), decimal(center) + sign * decimal(square).sqrt()
    return ('rational', Q(source)), decimal(Q(source))


def coordinates(actual, values, label, approximate, tolerance):
    if not isinstance(actual, list) or len(actual) != len(values):
        return [label + ' cardinality differs from the original domain or solution']
    issues = []
    for i, (observed, source) in enumerate(zip(actual, values)):
        if type(observed) not in (int, float) or not math.isfinite(observed):
            issues.append(f'{label}[{i}] is not a finite coordinate')
            continue
        key, target = reference(source)
        if key is None or approximate:
            if abs(Decimal.from_float(float(observed)) - target) > tolerance:
                issues.append(f'{label}[{i}] is outside the independent numerical bound')
        elif float(observed) != float(target):
            issues.append(f'{label}[{i}] differs from the independent nearest binary64 projection')
    return issues


def exact_values(actual, values, label):
    if not isinstance(actual, list) or not all(isinstance(value, str) for value in actual):
        return ['Missing exact-value strings for ' + label]
    targets = Counter(reference(source)[0] for source in values if source != 'plastic')
    if Counter(map(exact_key, actual)) != targets:
        return [label + ' has a different rational/surd identity or multiplicity']
    return []


def check(case, output, error):
    expected = case['expected']
    if 'error' in expected:
        if not isinstance(error, dict) or error.get('code') != expected['error'] or not error.get('message'):
            return ['Expected the explicit bound representation error']
        return []
    if error is not None or not isinstance(output, dict):
        return ['Unexpected solve operation error: ' + str(error)]
    issues = []
    try:
        if case['request']['operation'] == 'explain.solve':
            if not output.get('steps'):
                issues.append('Missing actual learning derivation')
            output = output['solution']
        if output.get('status') != expected['status']:
            issues.append('Solution classification differs')
        for field in ['isComplete', 'exclusionsAreComplete']:
            if output.get(field) is not expected[field]:
                issues.append('Incorrect or missing ' + field)
        issues += coordinates(output.get('roots'), expected['roots'], 'roots', not expected['exactRoots'],
                              Decimal(LIMITS['numericalRootAbsoluteTolerance']))
        issues += exact_values(output.get('exactRoots'), expected['exactRoots'], 'exactRoots')
        issues += coordinates(output.get('excludedPoints'), expected['excludedPoints'], 'excludedPoints', False,
                              Decimal(LIMITS['numericalCubicExclusionAbsoluteTolerance']))
        issues += exact_values(output.get('exactExcludedPoints'), expected['excludedPoints'], 'exactExcludedPoints')
        if not isinstance(output.get('method'), str) or not output['method']:
            issues.append('Missing method metadata')
        if not isinstance(output.get('notes'), list):
            issues.append('Missing notes')
        elif not expected['exclusionsAreComplete'] and not any('domain' in note.lower() for note in output['notes']):
            issues.append('Missing incomplete-domain diagnostic')
    except (ValueError, TypeError, KeyError, ArithmeticError) as failure:
        issues.append(str(failure))
    return issues


LIMITS = json.loads(FIXTURE.read_text())['reference']

if __name__ == '__main__':
    raise SystemExit(main(fixture_path=FIXTURE, check_case=check, entry_point=Path(__file__), scope=__doc__,
        default_output=ROOT / 'artifacts/polynomial-exclusions/ReferenceResults.json'))
