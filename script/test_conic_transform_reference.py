#!/usr/bin/env python3
"""Conic similarity ranges through actual CLI/MCP, with independent Fraction substitution."""
from fractions import Fraction
import json
import math
from pathlib import Path
import re
import sys

from test_exact_geometry_reference import check as check_error
from test_native_polynomial_solve_reference import main
from version import ROOT

FIXTURE = ROOT / 'Docs/ValidationCases/ConicTransformRange.json'
POWERS = [(2, 0), (1, 1), (0, 2), (1, 0), (0, 1), (0, 0)]


def rational(text):
    match = re.fullmatch(r'(-?)2\^(-?\d+)', text)
    if match:
        return (-1 if match[1] else 1) * Fraction(2) ** int(match[2])
    return Fraction(text)


def product(first, second):
    result = {}
    for (i, j), a in first.items():
        for (k, l), b in second.items():
            exponent = (i + k, j + l)
            result[exponent] = result.get(exponent, Fraction(0)) + a*b
    return result


def reference(expected):
    coefficients = list(map(rational, expected['sourceCoefficients']))
    (a, b), (c, d) = [list(map(rational, row)) for row in expected['matrix']]
    tx, ty = map(rational, expected['translation'])
    determinant = a*d-b*c
    if not determinant:
        raise ValueError('A reference similarity must be nonsingular')
    # Inverse substitution uses exact integer ratios. No floating-point
    # determinant, squared coordinate or polynomial coefficient is formed.
    u = {(1, 0): d/determinant, (0, 1): -b/determinant,
         (0, 0): (b*ty-d*tx)/determinant}
    v = {(1, 0): -c/determinant, (0, 1): a/determinant,
         (0, 0): (c*tx-a*ty)/determinant}
    terms = [product(u, u), product(u, v), product(v, v), u, v, {(0, 0): Fraction(1)}]
    result = {power: Fraction(0) for power in POWERS}
    for coefficient, term in zip(coefficients, terms):
        for power, value in term.items():
            result[power] += coefficient*value
    return [result[power] for power in POWERS]


def exceeds_range(coefficients):
    nonzero = [abs(value) for value in coefficients if value]
    # A common homogeneous scale cannot fit a larger ratio between any
    # two nonzero coefficients into finite, nonzero binary64 values.
    available = Fraction(sys.float_info.max) / Fraction(math.ulp(0.0))
    return max(nonzero) / min(nonzero) > available


def check(case, output, error):
    expected = case['expected']
    targets = reference(expected)
    if expected['kind'] == 'coefficient-range-error':
        if not exceeds_range(targets):
            return ['The independent coefficient range does not justify rejecting this result']
        error_case = {'expected': {**expected, 'kind': 'error'}}
        return check_error(error_case, output, error)
    if exceeds_range(targets):
        return ['The success fixture has an unrepresentable homogeneous coefficient ratio']
    if error is not None or not isinstance(output, dict):
        return ['Unexpected conic transformation failure: ' + str(error)]
    issues = []
    try:
        if output['exact'] is not False:
            issues.append('A native binary64 conic was relabeled as exact')
        value = output['value']
        if set(value) != {'geometry'}:
            raise ValueError('The transformed conic was replaced by another value')
        conic = value['geometry']['_0']
        if conic['kind'] != 'conic' or conic['points'] != []:
            raise ValueError('Expected the transformed implicit quadratic')
        parameters = conic['parameters']
        if len(parameters) != 6:
            raise ValueError('Expected six complete homogeneous coefficients')
        actual = []
        for parameter in parameters:
            if set(parameter) != {'real'}:
                raise ValueError('A binary64 coefficient changed scalar type')
            number = parameter['real']['_0']
            if type(number) not in (int, float) or not math.isfinite(number):
                raise ValueError('Nonfinite or malformed conic coefficient')
            actual.append(Fraction(float(number)))
        pivot = next(i for i, value in enumerate(targets) if value)
        if not actual[pivot]:
            issues.append('The original nonzero quadratic coefficient disappeared')
        for i, (observed, wanted) in enumerate(zip(actual, targets)):
            if bool(observed) != bool(wanted):
                issues.append('Coefficient ' + str(i) + ' lost its nonzero status')
            if observed*targets[pivot] != wanted*actual[pivot]:
                issues.append('Coefficient ' + str(i) + ' changed the exact homogeneous ratio')
        if not isinstance(output.get('text'), str):
            issues.append('Missing display text')
    except (KeyError, TypeError, ValueError, StopIteration) as failure:
        issues.append('Malformed conic result: ' + str(failure))
    return issues


def self_test():
    cases = {case['id']: case for case in json.loads(FIXTURE.read_text())['cases']}
    original = reference(cases['original-large-dilation']['expected'])
    assert original == [Fraction(2)**-1040, 0, Fraction(2)**-1042, 0, 0, -1]
    assert reference(cases['ordinary-combined-similarity-control']['expected']) == [
        Fraction(1, 16), 0, Fraction(1, 4), Fraction(-3, 8), -2, Fraction(57, 16)]
    assert reference(cases['translated-large-center-cancellation']['expected']) == [
        1, 0, Fraction(1, 4), 0, 0, -1]
    assert not exceeds_range(reference(cases['wide-representable-homogeneous-range']['expected']))
    assert exceeds_range(reference(cases['unrepresentable-coefficient-ratios']['expected']))
    assert not exceeds_range(reference(cases['full-power-range-dilation']['expected']))
    assert exceeds_range(reference(cases['beyond-full-power-range']['expected']))
    corrupted = {'exact': False, 'text': 'invalid', 'value': {'geometry': {'_0': {
        'kind': 'conic', 'points': [], 'parameters': [{'real': {'_0': value}} for value in [0, 0, 0, 0, 0, -1]]}}}}
    assert check(cases['original-large-dilation'], corrupted, None)
    result = {'schemaVersion': 1, 'passed': True, 'referenceControlCount': 8,
              'scope': 'Test-only exact Fraction identities and rejection of corrupted coefficients; no product execution.'}
    output = ROOT / 'artifacts/conic-transform/ReferenceControls.json'
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(result, indent=2) + '\n')
    print(json.dumps(result))


if __name__ == '__main__':
    if '--self-test' in sys.argv:
        self_test()
    else:
        raise SystemExit(main(fixture_path=FIXTURE,
            default_output=ROOT / 'artifacts/conic-transform/ReferenceResults.json',
            check_case=check, entry_point=Path(__file__), scope=__doc__))
