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

if __name__ == '__main__':
    (Path(__file__).resolve().parents[1]/'Docs/ValidationCases/MatrixRange.json').write_text(
        json.dumps({'schemaVersion': 1, 'reference': 'Exact cofactors and both ordered identity products. Solutions checked in the original equations.', 'cases': cases}, indent=2, allow_nan=False)+'\n')
