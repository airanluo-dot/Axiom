#!/usr/bin/env python3
"""Centered circle dilation through real CLI/MCP with an independent exact Fraction oracle."""
from fractions import Fraction
import json
import math
from pathlib import Path
import sys

from test_conic_transform_reference import rational, check as check_conic, reference as conic_reference
from test_exact_geometry_reference import check as check_error, check_value
from test_native_polynomial_solve_reference import main
from version import ROOT

FIXTURE = ROOT / 'Docs/ValidationCases/CenteredAffineRange.json'


def reference(expected):
    source = list(map(rational, expected['sourceCenter']))
    pivot = list(map(rational, expected['pivot']))
    scale = rational(expected['factor'])
    center = [origin + scale * (coordinate - origin)
              for coordinate, origin in zip(source, pivot)]
    radius = abs(scale) * rational(expected['sourceRadius'])
    return center, radius


def projected(number):
    try:
        value = float(number)
    except OverflowError as error:
        raise ValueError('The final coordinate or radius is above binary64 range') from error
    if not math.isfinite(value) or (number and value == 0):
        raise ValueError('The final nonzero coordinate or radius is outside binary64 range')
    return value


def target(number, scalar_type):
    if scalar_type == 'exact':
        return {'exact': str(number)}
    if scalar_type != 'real':
        raise ValueError('Unknown expected scalar type')
    return {'numeric': repr(projected(number)), 'maxULPs': 0, 'scalarType': 'real'}


def equal_binary64(actual, expected):
    return type(actual) in (int, float) and math.isfinite(actual) and float(actual) == projected(expected)


def check(case, output, error):
    expected = case['expected']
    if expected['kind'] == 'centered-conic':
        return check_conic(case, output, error)
    center, radius = reference(expected)
    outside = False
    try:
        for number in [*center, radius]:
            projected(number)
    except ValueError:
        outside = True
    if expected['kind'] == 'range-error':
        if not outside:
            return ['The independent final result does not justify a range error']
        return check_error({'expected': {**expected, 'kind': 'error'}}, output, error)
    if outside:
        return ['A success fixture has an unrepresentable final result']
    if error is not None or not isinstance(output, dict):
        return ['Unexpected centered transformation failure: ' + str(error)]
    issues = []
    try:
        if expected['kind'] == 'workspace-circle':
            if set(output) != {'p', 'c', 'd'}:
                raise ValueError('Stored geometry nodes were lost or added')
            source = output['p']['point']['_0']
            old = output['c']['circle']['_0']
            actual = output['d']['circle']['_0']
            for index, axis in enumerate(('x', 'y')):
                original = rational(expected['sourceCenter'][index])
                if not equal_binary64(source[axis], original):
                    issues.append('The stored source point changed')
                if not equal_binary64(old['center'][axis], original):
                    issues.append('The original circle center changed')
                if not equal_binary64(actual['center'][axis], center[index]):
                    issues.append('Final stored circle center ' + axis + ' differs')
            if not equal_binary64(old['radius'], rational(expected['sourceRadius'])):
                issues.append('The original circle radius changed')
            if not equal_binary64(actual['radius'], radius):
                issues.append('Final stored circle radius differs')
            return issues
        point_target = {'point': [target(number, scalar_type) for number, scalar_type
                                  in zip(center, expected['coordinateTypes'])]}
        if output.get('exact') is not expected['exact']:
            issues.append('Approximate/exact provenance changed')
        if not isinstance(output.get('text'), str):
            issues.append('Missing actual result text')
        if expected['kind'] == 'point':
            return issues + check_value(output['value'], point_target)
        if set(output['value']) != {'geometry'}:
            raise ValueError('The circle was replaced by another mathematical type')
        circle = output['value']['geometry']['_0']
        if circle['kind'] != 'circle' or len(circle['points']) != 1 or len(circle['parameters']) != 1:
            raise ValueError('The transformed circle has an invalid shape')
        issues += check_value({'point': {'_0': circle['points'][0]}}, point_target)
        issues += check_value(circle['parameters'][0], target(radius, expected['radiusType']))
    except (KeyError, TypeError, ValueError, IndexError) as failure:
        issues.append('Malformed centered transformation result: ' + str(failure))
    return issues


def self_test():
    cases = {case['id']: case for case in json.loads(FIXTURE.read_text())['cases']}
    large = reference(cases['original-large-centered-circle']['expected'])
    small = reference(cases['original-subnormal-centered-circle']['expected'])
    assert large == ([Fraction(2)**1023, Fraction(0)], Fraction(3))
    assert small == ([Fraction(2)**-1074, Fraction(0)], Fraction(1, 2))
    assert projected(large[0][0]) == math.ldexp(1.0, 1023)
    assert projected(small[0][0]) == math.ulp(0.0)
    for name in ('final-center-overflow', 'final-center-underflow',
                 'final-radius-overflow', 'final-radius-underflow'):
        center, radius = reference(cases[name]['expected'])
        try:
            [projected(number) for number in [*center, radius]]
        except ValueError:
            pass
        else:
            raise AssertionError('A required final range error was not independently justified')
    corrupted = {'exact': False, 'text': 'corrupted', 'value': {'geometry': {'_0': {
        'kind': 'circle', 'points': [{'coordinates': [{'real': {'_0': 0}}, {'real': {'_0': 0}}]}],
        'parameters': [{'exact': {'_0': {'numerator': '1', 'denominator': '2'}}}]
    }}}}
    assert check(cases['original-subnormal-centered-circle'], corrupted, None)
    assert conic_reference(cases['conic-large-intermediate-translation']['expected']) == [
        0, Fraction(1, 9), 0, 0, Fraction(2)**1024 / 9, 0]
    assert conic_reference(cases['conic-subnormal-intermediate-translation']['expected']) == [
        0, 4, 0, 0, -Fraction(2)**-1073, 0]
    result = {'schemaVersion': 1, 'passed': True, 'referenceControlCount': 11,
              'scope': 'Independent Fraction identities, four final range boundaries and rejection of a zeroed center; no product execution.'}
    output = ROOT / 'artifacts/centered-affine/ReferenceControls.json'
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(result, indent=2) + '\n')
    print(json.dumps(result))


if __name__ == '__main__':
    if '--self-test' in sys.argv:
        self_test()
    else:
        raise SystemExit(main(fixture_path=FIXTURE,
            default_output=ROOT / 'artifacts/centered-affine/ReferenceResults.json',
            check_case=check, entry_point=Path(__file__), scope=__doc__))
