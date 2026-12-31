#!/usr/bin/env python3
"""Check inverse, solve, determinant and RREF against exact binary64 cofactor references."""
from fractions import Fraction as Q
from pathlib import Path
from test_native_polynomial_solve_reference import main
from version import ROOT

FIXTURE = ROOT/'Docs/ValidationCases/MatrixRange.json'


def product(a, b):
    return [[sum(Q(x)*Q(y) for x, y in zip(row, col, strict=True))
             for col in zip(*b, strict=True)] for row in a]


def check(case, output, error):
    expected = case['expected']
    if 'error' in expected:
        if output is not None or not isinstance(error, dict) or error.get('code') != expected['error']:
            return ['Expected an explicit range error for the unrepresentable exact coordinate']
        return []
    if error is not None:
        return ['Unexpected failure: '+str(error)]
    request = case['request']['arguments']
    a = request['values']
    identity = [[1, 0], [0, 1]]
    issues = []
    try:
        if request['op'] == 'inverse':
            b = output['values']
            if b != expected['matrix']:
                issues.append('A finite inverse entry differs from the exact cofactor')
            if product(a, b) != identity or product(b, a) != identity:
                issues.append('Original left or right identity failed')
        elif request['op'] == 'solve':
            if not isinstance(output, dict):
                return ['Expected a structured matrix solve result']
            if expected.get('kind') == 'none':
                if (output.get('kind') != 'none' or output.get('rank') != expected['rank']
                        or output.get('particular') is not None):
                    issues.append('Original inconsistent rows must be rejected before coordinate projection')
            else:
                x = output['particular']
                if output['kind'] != 'unique' or output['rank'] != len(a) or x != expected['answer']:
                    issues.append('Lost rank or a representable coordinate')
                if output['maximumResidual'] != 0 or product(a, [[v] for v in x]) != [[v] for v in request['rhs']]:
                    issues.append('The original equations must have exactly zero residual')
        elif request['op'] == 'determinant':
            if output != expected['determinant']:
                issues.append('Determinant differs from exact signed area')
        elif request['op'] == 'rref':
            if output['pivotColumns'] != expected['pivots'] or output['matrix']['values'] != expected['matrix']:
                issues.append('Wrong pivot list or reduced form')
        else:
            issues.append('Unknown reference check')
    except (KeyError, TypeError, ArithmeticError, ValueError) as e:
        issues.append(str(e))
    return issues


if __name__ == '__main__':
    raise SystemExit(main(fixture_path=FIXTURE, check_case=check, entry_point=Path(__file__),
        scope=__doc__, default_output=ROOT/'artifacts/matrix-range/ReferenceResults.json'))
