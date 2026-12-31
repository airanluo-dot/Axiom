#!/usr/bin/env python3
"""Independently check geometric norm differences before binary64 projection."""
from decimal import Decimal, localcontext
from fractions import Fraction
import math
from pathlib import Path

from test_exact_geometry_reference import check as check_error
from test_native_polynomial_solve_reference import main
from version import ROOT


def binary64(value):
    if type(value) not in (int, float) or not math.isfinite(value):
        raise ValueError('A coordinate or constraint parameter is not finite binary64')
    return Decimal.from_float(float(value))


def distance_difference(first, second, *, radius=None, other=None):
    """Exact Fraction numerator; Decimal only evaluates the positive denominator."""
    def exact(value):
        binary64(value)
        return Fraction(float(value))
    def square(a, b):
        return sum(((exact(x) - exact(y)) ** 2 for x, y in zip(a, b)), Fraction(0))
    left = square(first, second)
    right = exact(radius) ** 2 if radius is not None else square(*other)
    difference = left - right
    if not difference:
        return Decimal(0)
    with localcontext() as context:
        context.prec = 256
        def decimal(value):
            return Decimal(value.numerator) / Decimal(value.denominator)
        # The numerator is exact even when the squared lengths agree at
        # hundreds of leading digits. Only positive roots are added here.
        return decimal(difference) / (decimal(left).sqrt() + decimal(right).sqrt())


def verify_reference_arithmetic():
    tiny = math.ulp(0.0)
    below_binary64 = distance_difference((0, 0), (1, tiny), radius=1)
    if not 0 < below_binary64 < binary64(tiny) or float(below_binary64) != 0:
        raise ValueError('The independent reference lost the exact sub-binary64 square difference')
    reversed_value = distance_difference((0, 0), (1, 0), other=((0, 0), (1, tiny)))
    if reversed_value >= 0:
        raise ValueError('The independent reference lost the difference sign')
    if distance_difference((0, 0), (3, 4), radius=5) != 0:
        raise ValueError('The independent reference changed a true Pythagorean zero')
    largest = float.fromhex('0x1.fffffffffffffp1023')
    if distance_difference((-largest, 0), (largest, 0), other=((0, -largest), (0, largest))) != 0:
        raise ValueError('The independent reference lost equality of individually overflowing lengths')

def point_coordinates(value):
    if set(value) != {'x', 'y'}:
        raise ValueError('Malformed point')
    result = (value['x'], value['y'])
    for item in result:
        binary64(item)
    return result


def reference_residuals(nodes, constraints):
    constructions = {node['id']: node['construction'] for node in nodes}
    if len(constructions) != len(nodes):
        raise ValueError('Duplicate point identifiers')
    points = {name: point_coordinates(value['freePoint']['_0'])
              for name, value in constructions.items() if 'freePoint' in value}
    result = []
    for constraint in constraints:
        if len(constraint) != 1:
            raise ValueError('Malformed geometric constraint')
        kind, parameters = next(iter(constraint.items()))
        if kind == 'distance':
            result.append(distance_difference(points[parameters['first']], points[parameters['second']], radius=parameters['value']))
        elif kind == 'pointOnCircle':
            circle = constructions[parameters['circle']]['circleRadius']
            result.append(distance_difference(points[parameters['point']], points[circle['center']], radius=circle['radius']))
        elif kind == 'equalLength':
            result.append(distance_difference(points[parameters['firstStart']], points[parameters['firstEnd']],
                other=(points[parameters['secondStart']], points[parameters['secondEnd']])))
        else:
            raise ValueError('Unexpected constraint in the bounded norm-difference reference')
    return result


def check(case, output, error):
    if case['expected']['kind'] == 'error':
        return check_error(case, output, error)
    if error is not None or not isinstance(output, dict):
        return ['Unexpected constraint operation failure: ' + str(error)]
    issues = []
    try:
        arguments = case['request']['arguments']
        initial = arguments['geometry']
        document = output['document']
        if document['constraints'] != initial['constraints']:
            issues.append('The original constraints were changed')
        before = {node['id']: node for node in initial['nodes']}
        after = {node['id']: node for node in document['nodes']}
        if set(before) != set(after) or len(after) != len(document['nodes']):
            raise ValueError('The original construction identities were changed')
        for name, original in before.items():
            current = after[name]
            if original['label'] != current['label']:
                issues.append('A construction label was changed')
            if 'freePoint' not in original['construction'] and original != current:
                issues.append('A non-free construction was changed')
            if 'freePoint' in original['construction'] and set(current['construction']) != {'freePoint'}:
                issues.append('A free point changed construction type')
        references = reference_residuals(document['nodes'], initial['constraints'])
        observed = output['residuals']
        if len(observed) != len(references):
            raise ValueError('The residual vector has the wrong length')
        with localcontext() as context:
            context.prec = 256
            for actual, expected in zip(observed, references):
                value = binary64(actual)
                allowed = 2 * Decimal.from_float(math.ulp(float(expected)))
                if expected != 0 and actual == 0:
                    issues.append('A nonzero independently computed residual became zero')
                if abs(value - expected) > allowed:
                    issues.append('The residual differs from the independently recomputed returned document')
            satisfied = all(abs(value) <= binary64(arguments['tolerance']) for value in references)
        if type(output['converged']) is not bool or output['converged'] != satisfied:
            issues.append('Convergence disagrees with the actual coordinates and original tolerance')
        iterations = output['iterations']
        if type(iterations) is not int or not 0 <= iterations <= arguments['iterations']:
            issues.append('The solver changed its iteration budget')
        if not satisfied and iterations == 0:
            issues.append('An unsatisfied constraint was not evaluated by the solver')
        if case['expected'].get('stationary') and (document != initial or iterations != 0):
            issues.append('An exactly satisfied construction should remain unchanged')
    except (KeyError, TypeError, ValueError, ArithmeticError) as failure:
        issues.append('Invalid constraint result: ' + str(failure))
    return issues


if __name__ == '__main__':
    verify_reference_arithmetic()
    print('Independent exact-numerator reference controls: 4 passed')
    raise SystemExit(main(
        fixture_path=ROOT / 'Docs/ValidationCases/GeometryConstraintResiduals.json',
        default_output=ROOT / 'artifacts/geometry-measurement/ResidualReferenceResults.json',
        check_case=check, entry_point=Path(__file__), scope=__doc__))
