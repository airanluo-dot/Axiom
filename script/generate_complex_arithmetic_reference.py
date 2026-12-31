#!/usr/bin/env python3
"""Regenerate exact Fraction references of actual binary64 complex operands."""
from fractions import Fraction
from pathlib import Path
import json
import math

ROOT = Path(__file__).resolve().parents[1]
tiny = float.fromhex('0x0.0000000000001p-1022')
u = 2.0 ** -52
specifications = [
    ('multiply-ordinary', '*', (1, 1), (3, 4)),
    ('divide-ordinary', '/', (1, 1), (1, -1)),
    ('multiply-intermediate-overflow', '*', (1.7e308, 8.5e307), (1.1, 0.2)),
    ('multiply-negative-intermediate-overflow', '*', (-1.7e308, 8.5e307), (1.1, -0.2)),
    ('multiply-real-cancellation', '*', (1 + u, 1), (1 - u, 1)),
    ('multiply-imaginary-cancellation', '*', (1 + u, 1), (1, -(1 - u))),
    ('divide-imaginary-cancellation', '/', (1 + u, 1), (1, 1 - u)),
    ('divide-real-cancellation', '/', (1 + u, 1), (1, -(1 - u))),
    ('multiply-subnormal-accumulation', '*', (tiny, tiny), (0.5, 0.5)),
    ('multiply-nonzero-underflow', '*', (tiny, 0), (0.5, 0.5)),
    ('divide-least-subnormal-numerator', '/', (tiny, 0), (1e-308, 1e-308)),
    ('divide-identical-huge-values', '/', (1.7e308, 1.7e308), (1.7e308, 1.7e308)),
    ('divide-preserved-scaled-quotient', '/', (1e308, -0.5e308), (0.5, 0.5)),
    ('divide-wide-denominator-components', '/', (1, 1), (1e308, 1e-308)),
    ('divide-small-components', '/', (1e-320, 1e-320), (1e-308, 1e-308)),
    ('divide-subnormal-accumulation', '/', (3e-300, 3e-300), (1e24, 1e24)),
    ('divide-nonzero-underflow', '/', (1e-300, 1e-300), (1e100, 1e100)),
    ('divide-zero', '/', (0, 0), (1e308, 1e-308)),
    ('divide-zero-pole', '/', (1, 1), (0, 0)),
    ('multiply-true-overflow', '*', (1e308, 1e308), (2, 2)),
    ('multiply-zero', '*', (0, 0), (1e308, -1e308)),
    ('multiply-real-scalar-underflow', '*', (tiny, 0), (0.5, 0)),
    ('divide-real-scalar-underflow', '/', (1e-300, 1e-300), (1e100, 0)),
    ('real-scalar-divide-underflow', '/', (1e-300, 0), (1e100, 0)),
    ('multiply-real-scalar-overflow', '*', (1e308, 1e308), (2, 0)),
    ('power-imaginary-square', '^', (0, 1), (2, 0)),
    ('power-imaginary-fourth', '^', (0, 1), (4, 0)),
    ('power-negative-square', '^', (0, 1), (-2, 0)),
    ('power-seventeen', '^', (1, 1), (17, 0)),
    ('power-cancellation', '^', (1 + u, 1), (2, 0)),
    ('power-identity-huge', '^', (1.7e308, 8.5e307), (1, 0)),
    ('power-huge-reciprocal', '^', (1e308, 1e308), (-1, 0)),
    ('power-subnormal-output', '^', (1e-160, 1e-160), (2, 0)),
    ('power-entire-underflow', '^', (1e-200, 1e-200), (2, 0)),
    ('power-true-overflow', '^', (1e200, 1e200), (2, 0)),
    ('power-zero-zero', '^', (0, 0), (0, 0)),
]


def multiply(a, b):
    return a[0] * b[0] - a[1] * b[1], a[0] * b[1] + a[1] * b[0]


def divide(a, b):
    den = b[0] ** 2 + b[1] ** 2
    return (a[0] * b[0] + a[1] * b[1]) / den, (a[1] * b[0] - a[0] * b[1]) / den


cases = []
for identifier, operation, left, right in specifications:
    left, right = tuple(map(float, left)), tuple(map(float, right))
    source = lambda value: f'complex({repr(value[0])},{repr(value[1])})'
    case = {'id': identifier, 'operation': operation,
            'left': {'real': repr(left[0]), 'imaginary': repr(left[1])},
            'right': {'real': repr(right[0]), 'imaginary': repr(right[1])},
            'expression': source(left) + operation + source(right), 'ulpTolerance': 0}
    if identifier in ['multiply-real-scalar-underflow', 'divide-real-scalar-underflow', 'multiply-real-scalar-overflow']:
        case['expression'] = source(left) + operation + repr(right[0])
    if identifier == 'real-scalar-divide-underflow':
        case['expression'] = repr(left[0]) + operation + source(right)
    a, b = tuple(map(Fraction, left)), tuple(map(Fraction, right))
    if operation == '/' and b == (0, 0):
        case['expectedError'] = 'division_by_zero'
    elif operation == '^' and a == (0, 0) and b[0] <= 0:
        case['expectedError'] = 'domain_error'
    else:
        if operation == '*': result = multiply(a, b)
        elif operation == '/': result = divide(a, b)
        else:
            count = int(b[0])
            factor = divide((Fraction(1), Fraction(0)), a) if count < 0 else a
            result = (Fraction(1), Fraction(0))
            for _ in range(abs(count)): result = multiply(result, factor)
        try:
            rounded = tuple(map(float, result))
            if not all(math.isfinite(value) for value in rounded) or (rounded == (0, 0) and result != (0, 0)):
                case['expectedError'] = 'unsupported_operation'
            else:
                case['expected'] = {'real': repr(rounded[0]), 'imaginary': repr(rounded[1])}
                case['exactReference'] = {'real': str(result[0]), 'imaginary': str(result[1])}
        except OverflowError:
            case['expectedError'] = 'unsupported_operation'
    cases.append(case)
fixture = {'schemaVersion': 1, 'reference': {
    'library': 'Python standard-library fractions.Fraction',
    'method': 'Lift each input float exactly, evaluate complex rational identities, and use Python rational-to-float round-to-nearest-even.',
    'tolerance': 'All selected cases require the exact rounded binary64 components, including every nonzero subnormal.',
    'runtimeDependency': False}, 'cases': cases}
(ROOT / 'Docs/ValidationCases/ComplexArithmetic.json').write_text(json.dumps(fixture, indent=2) + '\n')
print(len(cases), 'independent complex arithmetic references')
