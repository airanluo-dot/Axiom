#!/usr/bin/env python3
"""Exact-input segment interpolation, drag projection and line residual references."""
from decimal import Decimal, localcontext
from fractions import Fraction
import math
from pathlib import Path

from test_exact_geometry_reference import check as check_error
from test_arc_intersections_reference import check as check_evaluation
from test_native_polynomial_solve_reference import main
from version import ROOT


def exact(value):
    if type(value) not in (int, float) or not math.isfinite(value):
        raise ValueError('Expected a finite binary64 coordinate')
    return Fraction(float(value))


def point(value):
    if set(value) != {'x', 'y'}:
        raise ValueError('Malformed point')
    return tuple(exact(value[key]) for key in ('x', 'y'))


def points(document):
    return {node['id']: point(node['construction']['freePoint']['_0'])
            for node in document['nodes'] if 'freePoint' in node['construction']}


def within_ulps(actual, expected, label):
    value = exact(actual)
    projected = float(expected)
    if not math.isfinite(projected) or (expected and not projected):
        return [label + ' cannot be represented in binary64 and must fail explicitly']
    issues = []
    if expected and not actual:
        issues.append(label + ' erased a nonzero value')
    if abs(value - expected) > 2 * Fraction(math.ulp(projected)):
        issues.append(label + ' differs from the exact-input reference')
    return issues


def line_coefficients(document, source_id):
    coordinates = points(document)
    nodes = {node['id']: node for node in document['nodes']}
    source = nodes[source_id]['construction']['line']
    x, y = coordinates[source['through']]
    u, v = coordinates[source['and']]
    a, b = y-v, u-x
    c = -(a*x + b*y)
    if a < 0 or (not a and b < 0):
        a, b, c = -a, -b, -c
    with localcontext() as context:
        context.prec = 256
        def decimal(value):
            return Decimal(value.numerator) / Decimal(value.denominator)
        norm = decimal(a*a + b*b).sqrt()
        # The native adapter stores normalized binary64 coefficients.
        # Form its linear expression with exact integer ratios, then project
        # only the final sum. The product's evaluator is never a reference.
        coefficients = [Fraction(float(decimal(value) / norm)) for value in (a, b, c)]
    return coefficients


def line_residual(document):
    constraint = document['constraints'][0]['pointOnLine']
    coefficients = line_coefficients(document, constraint['line'])
    px, py = points(document)[constraint['point']]
    return coefficients[0]*px + coefficients[1]*py + coefficients[2]


def check(case, output, error):
    if case['expected']['kind'] == 'evaluation':
        return check_evaluation(case, output, error)
    if case['expected']['kind'] == 'error':
        return check_error(case, output, error)
    if error is not None or not isinstance(output, dict):
        return ['Unexpected geometry operation failure: ' + str(error)]
    issues = []
    try:
        arguments = case['request']['arguments']
        original = arguments['geometry']
        nodes = {node['id']: node for node in original['nodes']}
        coordinates = points(original)
        kind = case['expected']['kind']
        if kind == 'interpolation':
            source = nodes[case['expected']['id']]['construction']['pointOnSegment']
            segment = nodes[source['segment']]['construction']['segment']
            first, last = coordinates[segment['from']], coordinates[segment['to']]
            parameter = exact(source['parameter'])
            expected = [a + (b-a)*parameter for a, b in zip(first, last)]
            actual = output[case['expected']['id']]['point']['_0']
            if set(actual) != {'x', 'y'}:
                raise ValueError('Malformed glider result')
            for key, value in zip(('x', 'y'), expected):
                issues += within_ulps(actual[key], value, 'glider.' + key)
        elif kind == 'projection':
            source = nodes[arguments['id']]['construction']['pointOnSegment']
            segment = nodes[source['segment']]['construction']['segment']
            first, last = coordinates[segment['from']], coordinates[segment['to']]
            delta = [b-a for a, b in zip(first, last)]
            target = (exact(arguments['x']), exact(arguments['y']))
            denominator = sum((value*value for value in delta), Fraction(0))
            numerator = sum(((value-a)*d for value, a, d in zip(target, first, delta)), Fraction(0))
            expected = min(Fraction(1), max(Fraction(0), numerator/denominator))
            actual_nodes = {node['id']: node for node in output['nodes']}
            if set(actual_nodes) != set(nodes) or output['constraints'] != original['constraints']:
                raise ValueError('Dragging changed the construction graph')
            for name, node in nodes.items():
                if name != arguments['id'] and actual_nodes[name] != node:
                    issues.append('Dragging replaced a source construction')
            actual = actual_nodes[arguments['id']]
            if actual['id'] != nodes[arguments['id']]['id'] or actual['label'] != nodes[arguments['id']]['label']:
                issues.append('Dragging changed the glider identity')
            construction = actual['construction']
            if set(construction) != {'pointOnSegment'} or construction['pointOnSegment']['segment'] != source['segment']:
                raise ValueError('Dragging replaced the dependent point with another construction')
            issues += within_ulps(construction['pointOnSegment']['parameter'], expected, 'glider parameter')
        elif kind == 'line-construction':
            reference = line_coefficients(original, case['expected']['id'])
            actual = output[case['expected']['id']]['line']['_0']
            if set(actual) != {'a', 'b', 'c'}:
                raise ValueError('Malformed line coefficients')
            for key, value in zip(('a', 'b', 'c'), reference):
                issues += within_ulps(actual[key], value, 'line.' + key)
        elif kind == 'line-residual':
            if output['document'] != original or output['iterations'] != 0:
                issues.append('Expression-driven frozen coordinates were changed')
            residual = line_residual(original)
            if len(output['residuals']) != 1:
                raise ValueError('Wrong point-on-line residual cardinality')
            issues += within_ulps(output['residuals'][0], residual, 'line residual')
            expected_satisfied = abs(residual) <= exact(arguments['tolerance'])
            if type(output['converged']) is not bool or output['converged'] != expected_satisfied:
                issues.append('Convergence differs from the exact-input line residual')
        else:
            raise ValueError('Unknown bounded linear-geometry reference')
    except (KeyError, TypeError, ValueError, ArithmeticError) as failure:
        issues.append('Invalid geometry result: ' + str(failure))
    return issues


if __name__ == '__main__':
    raise SystemExit(main(
        fixture_path=ROOT / 'Docs/ValidationCases/GeometryLinearProjectionRange.json',
        default_output=ROOT / 'artifacts/geometry-measurement/LinearReferenceResults.json',
        check_case=check, entry_point=Path(__file__), scope=__doc__))
