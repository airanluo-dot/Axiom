#!/usr/bin/env python3
"""Verify finite matrix integrals, independent closed forms and lexical bindings through the actual helpers."""
from fractions import Fraction as Q
import json
import math
from pathlib import Path

from test_native_polynomial_solve_reference import main
from version import ROOT

FIXTURE = ROOT / 'Docs/ValidationCases/MatrixQuadrature.json'


def require(condition, message):
    if not condition:
        raise ValueError(message)


def real(value):
    require(type(value) in (int, float) and math.isfinite(value), 'Expected a finite binary64 coordinate')
    return float(value)


def scalar(value, reference, expected):
    value = real(value)
    if expected.get('requireLeastSubnormal'):
        require(value.hex() == float(reference).hex(), 'Signed least-subnormal coordinate changed')
        return
    target = Q(reference)
    require(not target or value != 0, 'A required nonzero integral component became zero')
    require(abs(Q(value) - target) <= Q(expected['absoluteTolerance']), f'{value!r} differs from {reference}')


def check(case, output, error):
    target = case['expected']
    args = case['request']['arguments']
    op = case['request']['operation']
    kind = target['kind']
    try:
        if kind == 'error':
            require(isinstance(error, dict) and error.get('code') == target['code'] and error.get('message'),
                    'Expected explicit ' + target['code'])
            return []
        require(error is None and isinstance(output, dict), 'Unexpected integral error: ' + str(error))
        if kind == 'scalar':
            if op == 'evaluate':
                require(output['exact'] is False, 'Numerical integral was marked exact')
                scalar(output['value']['real']['_0'], target['value'], target)
            else:
                require(output['converged'] is True and 0 <= real(output['estimatedError']) <= 1e-9,
                        'Scalar convergence or error metadata changed')
                if op == 'integrate':
                    require(set(output) == {'value', 'estimatedError', 'evaluations', 'method', 'converged'},
                            'Existing finite scalar wire format changed')
                    require(output['evaluations'] == (0 if args['lower'] == args['upper'] else 165),
                            'Scalar polynomial evaluation count changed')
                scalar(output['value'], target['value'], target)
            return []
        if op == 'integrate':
            require(output['kind'] == 'matrix' and output['isProven'] is False and output['arithmetic'] == 'binary64',
                    'Missing matrix type, arithmetic or finite-evidence limitation')
            require(output['expression'] == args['expression'] and output['variable'] == args.get('variable', 'x'),
                    'The original integrand or integration variable changed')
            require(output['lower'] == args['lower'] and output['upper'] == args['upper'] and
                    output['tolerance'] == args.get('tolerance', 1e-9), 'Request bounds or tolerance changed')
            count, rows, columns = output['evaluations'], output['rows'], output['columns']
            require(all(type(x) is int for x in [count, rows, columns]) and rows > 0 and columns > 0,
                    'Invalid evaluation count or matrix dimensions')
            require(output['maximumEvaluations'] == args.get('maximumEvaluations', 500000) and
                    0 <= count <= output['maximumEvaluations'], 'Shared evaluation budget not respected')
            require(output['entryEvaluations'] == count * rows * columns <= output['maximumEntryEvaluations'],
                    'Entry counts differ from the shared complete-matrix samples')
            require(output['method'] and output['diagnostics'], 'Missing method or numerical limitations')
            if kind == 'matrixStop':
                require(output['converged'] is False and output['status'] == target['status'],
                        'Expected the original bounded stop condition')
                require(not any(key in output for key in ('value', 'estimatedError', 'maximumEstimatedError')),
                        'A partial result was published after nonconvergence')
                require(count == target.get('evaluations', count) and count > 0, 'Incorrect stopped sample count')
                return []
            require(output['converged'] is True and output['status'] == 'converged', 'Matrix did not converge')
            require((rows, columns) == (len(target['values']), len(target['values'][0])), 'Matrix dimensions changed')
            if args['lower'] == args['upper']:
                require(count == 0, 'Zero-length integral ran the integrand')
            elif case['id'] in ('scaled-structured', 'workspace-structured', 'rectangular-transpose-structured'):
                require(count == 165, 'Linear entries do not share the same 16- and 17-panel sample budget')
            else:
                require(count >= 165, 'Two independent initial grids were not sampled')
            estimates = output['estimatedError']
            require(len(estimates) == rows and all(len(row) == columns for row in estimates),
                    'A cell lacks its own error estimate')
            errors = [real(e) for row in estimates for e in row]
            require(all(0 <= e <= output['tolerance'] for e in errors)
                    and real(output['maximumEstimatedError']) == max(errors), 'Invalid cell or maximum error estimate')
        else:
            require(output['exact'] is False, 'A numerical matrix integral was marked exact')
        cells = output['value']['matrix']['_0']['values']
        require(len(cells) == len(target['values']), 'Wrong number of matrix rows')
        for row, refs in zip(cells, target['values']):
            require(len(row) == len(refs), 'Wrong number of matrix columns')
            for entry, ref in zip(row, refs):
                scalar(entry['real']['_0'], ref, target)
    except (ValueError, TypeError, KeyError, ArithmeticError, IndexError) as failure:
        return [str(failure)]
    return []


if __name__ == '__main__':
    fixture = json.loads(FIXTURE.read_text())
    if fixture['schemaVersion'] != 1 or not all(c['expected']['reference'] and
        c['request']['operation'] in ('evaluate', 'integrate', 'integrate.improper') for c in fixture['cases']):
        raise ValueError('Invalid matrix quadrature references')
    raise SystemExit(main(fixture_path=FIXTURE, check_case=check, entry_point=Path(__file__), scope=__doc__,
                          default_output=ROOT / 'artifacts/matrix-quadrature/ReferenceResults.json'))
