#!/usr/bin/env python3
"""Verify exact zero-real-root proofs and unchanged unresolved branches through actual CLI/MCP."""
from collections import Counter
from decimal import Decimal
from fractions import Fraction as Q
import json
import math
from pathlib import Path

from test_native_polynomial_solve_reference import exact_key, main, reference_key, reference_value
from version import ROOT

FIXTURE = ROOT / 'Docs/ValidationCases/SturmZeroRootSolve.json'


def multiply(a, b):
    result = [Q(0)] * (len(a) + len(b) - 1)
    for i, x in enumerate(a):
        for j, y in enumerate(b):
            result[i + j] += x * y
    return result


def verify_fixed_certificates():
    document = json.loads(FIXTURE.read_text())
    cases, reference = document['cases'], document['reference']
    if len(cases) != 22 or reference['caseCount'] != 22:
        raise ValueError('The original 22 zero-root/control cases must remain present')
    for name, certificate in reference['positivePolynomials'].items():
        expected = list(map(Q, certificate['coefficients']))
        value = [Q(0)] * len(expected)
        constant = Q(certificate['positiveConstant'])
        if constant <= 0:
            raise ValueError('A positivity certificate needs a strictly positive constant')
        value[0] = constant
        for square in certificate['squares']:
            weight = Q(square['weight'])
            if weight <= 0:
                raise ValueError('Every squared-polynomial weight must be positive')
            product = multiply(list(map(Q, square['coefficients'])), list(map(Q, square['coefficients'])))
            if len(product) > len(value):
                raise ValueError('The certificate polynomial degree differs')
            for i, coefficient in enumerate(product):
                value[i] += weight * coefficient
        if value != expected:
            raise ValueError('The independent exact sum-of-squares identity failed: ' + name)
    for case in cases:
        for name in case.get('positiveFactorCertificates', []):
            if name not in reference['positivePolynomials']:
                raise ValueError('Missing independent positivity certificate')
    return document


def coordinate_reference(source):
    negative = source.startswith('-fourthroot(')
    if source.startswith('fourthroot(') or negative:
        body = source[12:-1] if negative else source[11:-1]
        return Decimal(body).sqrt().sqrt() * (-1 if negative else 1)
    return reference_value(source)


def coordinates(actual, expected, limits, label):
    if not isinstance(actual, list) or len(actual) != len(expected):
        return [label + ' cardinality differs from its independent reference']
    issues = []
    for i, (number, source) in enumerate(zip(actual, expected)):
        if type(number) not in (int, float) or not math.isfinite(number):
            issues.append(label + ' contains a nonfinite/non-numeric coordinate')
            continue
        target = coordinate_reference(source)
        if source == 'plastic' or 'fourthroot(' in source:
            allowance = Decimal(limits['numericalCoordinateAbsoluteTolerance'])
        else:
            allowance = Decimal.from_float(math.ulp(float(target))) * limits['maximumULPs']
        if abs(Decimal.from_float(float(number)) - target) > allowance:
            issues.append(f'{label}[{i}] differs from the independent coordinate reference')
        if target and number == 0:
            issues.append(label + ' lost a nonzero coordinate')
    return issues


def exact_values(actual, expected, label):
    if not isinstance(actual, list) or not all(isinstance(value, str) for value in actual):
        return ['Missing exact-value strings: ' + label]
    if Counter(map(exact_key, actual)) != Counter(map(reference_key, expected)):
        return [label + ' has a different exact rational/surd identity or multiplicity']
    return []


def check(case, output, error):
    issues = []
    try:
        if error is not None or not isinstance(output, dict):
            raise ValueError('Unexpected solve error: ' + str(error))
        expected = case['expected']
        if case['request']['operation'] == 'explain.solve':
            steps = output.get('steps')
            if not isinstance(steps, list) or not steps:
                issues.append('Missing actual same-execution learning steps')
            else:
                for rule, field in [('native-sturm-no-real-roots', 'zeroRootProofSteps'),
                                    ('unresolved-polynomial-remainder', 'unresolvedSteps')]:
                    if sum(step.get('rule') == rule for step in steps) != expected[field]:
                        issues.append('The derivation lost or invented a factor proof: ' + rule)
            output = output['solution']
        if output.get('status') != expected['status']:
            issues.append('Solution status differs')
        if output.get('isComplete') is not expected['isComplete']:
            issues.append('The completeness claim differs')
        if output.get('exclusionsAreComplete') is not expected['exclusionsAreComplete']:
            issues.append('Original-domain completeness differs')
        issues += coordinates(output.get('roots'), expected['roots'], expected, 'roots')
        issues += exact_values(output.get('exactRoots'), expected['exactRoots'], 'exactRoots')
        issues += coordinates(output.get('excludedPoints'), expected['excludedPoints'], expected, 'excludedPoints')
        if expected['exclusionsAreComplete'] is not None:
            issues += exact_values(output.get('exactExcludedPoints'), expected['excludedPoints'], 'exactExcludedPoints')
        if not isinstance(output.get('method'), str) or not output['method']:
            issues.append('Missing actual solve method')
        if not isinstance(output.get('notes'), list):
            issues.append('Missing solve notes')
    except (ValueError, TypeError, KeyError, ArithmeticError) as failure:
        issues.append(str(failure))
    return issues


if __name__ == '__main__':
    verify_fixed_certificates()
    raise SystemExit(main(fixture_path=FIXTURE, check_case=check, entry_point=Path(__file__), scope=__doc__,
        default_output=ROOT / 'artifacts/sturm-zero-root-solve/ReferenceResults.json'))
