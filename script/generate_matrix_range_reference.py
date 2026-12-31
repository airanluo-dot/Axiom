#!/usr/bin/env python3
"""Derive extreme-unit 2x2 cases from cofactors using exact input bits."""
from fractions import Fraction as Q
from pathlib import Path
import json
import math

cases = []


def add(label, op, a, expected, **options):
    request = {'operation': 'matrix', 'arguments': {'op': op, 'values': a, **options}}
    cases.append({'id': label+'-'+op, 'request': request, 'numericScalar': op == 'determinant', 'expected': expected})


def pair(label, a, rhs):
    (x, y), (u, v) = [[Q(c) for c in r] for r in a]
    determinant = x*v - y*u
    inverse = [[v/determinant, -y/determinant], [-u/determinant, x/determinant]]
    solution = [sum(k*h for k, h in zip(row, rhs)) for row in inverse]
    # All these tests have exactly representable answers. Check before
    # recording, so no tolerance or projection can turn a mismatch into zero.
    assert all(Q(float(c)) == c for c in [determinant, *solution, *inverse[0], *inverse[1]])
    add(label, 'inverse', a, {'matrix': [list(map(float, r)) for r in inverse]})
    add(label, 'solve', a, {'answer': list(map(float, solution))}, rhs=rhs)
    add(label, 'determinant', a, {'determinant': float(determinant)})
    add(label, 'rref', a, {'matrix': [[1, 0], [0, 1]], 'pivots': [0, 1]})


for i, (a, b, c) in enumerate([(-1022, 1023, -1022), (-1022, 1022, -1022),
                                (-973, 1010, -975), (-800, 800, -808),
                                (-610, 525, -610), (-990, 1023, -940),
                                (-525, 550, -550), (-512, 513, -512),
                                (-255, 400, -275), (-1021, 1023, -1022)]):
    t = math.ldexp(-1. if i % 3 == 1 else 1., a)
    h = math.ldexp(-1. if i % 3 == 2 else 1., b)
    u = math.ldexp(-1. if i % 2 else 1., c)
    pair(str(i), [[t, h], [u, 0]], [0, 1])
    pair(str(i)+'-swap', [[u, 0], [t, h]], [-1, 0])
    pair(str(i)+'-transpose', [[t, u], [h, 0]], [0, 1])


# At a range boundary an ordinary conversion may round to signed zero or
# overflow. Keep the exact powers through the independent reference check.
t, h = math.ldexp(1.0, -1022), math.ldexp(1.0, 1023)
a = [[t, h], [t, 0]]
for label, r, explanation in [
    ('restored-least-nonzero-solution', math.ldexp(1.0, -51), 'From the original two equations, x=2^971 and y=-2^-1074. Fraction products over these exact binary64 values recover the RHS with zero residual.'),
    ('restored-below-least-nonzero-solution', math.ldexp(1.0, -52), 'The exact second coordinate is -2^-1075, below the least nonzero binary64. A successful zero would lose a nonzero result.'),
    ('restored-above-greatest-finite-solution', 4, 'The exact first coordinate is 2^1024. Return an explicit range error rather than a successful infinity.'),
]:
    target = [Q(r)/Q(t), -Q(r)/Q(h)]
    least, greatest = Q(1, 2**1074), Q(2**1024 - 2**971)
    if all(least <= abs(y) <= greatest for y in target):
        assert all(Q(float(y)) == y for y in target)
        result = {'answer': list(map(float, target))}
    else:
        result = {'error': 'unsupported_operation'}
    cases.append({'id': label, 'request': {'operation': 'matrix', 'arguments': {
        'op': 'solve', 'values': a, 'rhs': [0, r]}}, 'numericScalar': False,
        'expected': result, 'reference': explanation})
cases.append({'id': 'inconsistency-before-coordinate-projection', 'request': {
    'operation': 'matrix', 'arguments': {'op': 'solve', 'values': a+[a[1]], 'rhs': [0, h, 1]}},
    'numericScalar': False, 'expected': {'kind': 'none', 'rank': 2}, 'reference': 'The second and third coefficient rows coincide, but their right sides are 2^1023 and 1. The inconsistency must be decided before any partial solution is projected to binary64.'})

if __name__ == '__main__':
    (Path(__file__).resolve().parents[1]/'Docs/ValidationCases/MatrixRange.json').write_text(
        json.dumps({'schemaVersion': 1, 'reference': 'Exact cofactors and both ordered identity products. Solutions checked in the original equations.', 'cases': cases}, indent=2, allow_nan=False)+'\n')
