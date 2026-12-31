#!/usr/bin/env python3
"""Developer-only independent binary64 complex references; never runs in Axiom."""
from pathlib import Path
import json
import math
import mpmath as mp

ROOT = Path(__file__).resolve().parents[1]
assert mp.__version__ == '1.3.0'
FUNCTIONS = ['sin', 'cos', 'tan', 'sec', 'csc', 'cot', 'asin', 'acos', 'atan',
             'asec', 'acsc', 'acot', 'exp', 'ln', 'sqrt', 'log10', 'log2']
cases = []


def add(identifier, name, x, y, category='ordinary', side=None, error=None):
    text = lambda a: '-real(i)' if str(a).startswith('-0') and float(a) == 0 else str(a)
    case = {'id': identifier, 'category': category, 'function': name,
            'input': {'real': str(x), 'imaginary': str(y)}, 'ulpTolerance': 8,
            'expression': f'{name}(complex({text(x)},{text(y)}))'}
    if side:
        case['sideLimit'] = side
    if error:
        case['expectedError'] = error
    cases.append(case)


for name in FUNCTIONS:
    add(name + '-one-plus-i', name, 1, 1)
    add(name + '-negative-both', name, -1, -1)
for name in ['asin', 'acos', 'asec', 'acsc']:
    magnitude = 2 if name in ['asin', 'acos'] else 0.5
    for x in [magnitude, -magnitude]:
        for side, y in [('imaginary-positive', 0), ('imaginary-negative', '-0.0')]:
            add(f'{name}-cut-{x}-{side}', name, x, y, 'branch', side)
for name in ['atan', 'acot']:
    for y in [2, -2]:
        for side, x in [('real-positive', 0), ('real-negative', '-0.0')]:
            add(f'{name}-cut-{y}-{side}', name, x, y, 'branch', side)
for name in ['ln', 'log10', 'log2', 'sqrt']:
    for side, y in [('imaginary-positive', 0), ('imaginary-negative', '-0.0')]:
        add(f'{name}-negative-axis-{side}', name, -4, y, 'branch', side)
for name in ['sin', 'cos']:
    add(name + '-finite-above-hyperbolic-overflow', name, 1, 710.5, 'range')
for name in ['tan', 'cot']:
    for x, y in [(1, 350), (-1, -350), (1, 1000), ('1e308', 350)]:
        add(f'{name}-scaled-{x}-{y}', name, x, y, 'range')
for name in ['sec', 'csc']:
    for x, y in [(1, 710), (1, 745), (-1, -710)]:
        add(f'{name}-scaled-{x}-{y}', name, x, y, 'range')
for name in ['asin', 'acos', 'atan', 'acot', 'ln', 'log10', 'log2', 'sqrt']:
    add(name + '-large-finite', name, '1e308', '1e308', 'range')
for name in ['sin', 'tan', 'asin', 'atan', 'sqrt']:
    add(name + '-subnormal-input', name, '1e-320', '1e-320', 'range')
for name in ['asec', 'acsc', 'acot']:
    add(name + '-subnormal-reciprocal', name, '1e-320', '1e-320', 'range')
    add(name + '-negative-subnormal-reciprocal', name, '-1e-320', '1e-320', 'range')
    add(name + '-large-input', name, '1e308', '1e308', 'range')
for name in ['ln', 'log10', 'log2']:
    add(name + '-near-unit-magnitude', name, 0.6, 0.8, 'range')
    add(name + '-tiny-finite-real-part', name, 1, '1e-150', 'range')
add('exp-finite-components-above-real-overflow', 'exp', 710, 0.8, 'range')
add('exp-subnormal-output', 'exp', -744, 1, 'range')
for name in ['sin', 'tan', 'asin', 'atan', 'sqrt']:
    add(name + '-zero', name, 0, 0, 'identity')
for name in ['cos', 'exp', 'acot']:
    add(name + '-zero', name, 0, 0, 'identity')
for name in ['ln', 'log10', 'log2']:
    add(name + '-one', name, 1, 0, 'identity')
for name in ['csc', 'cot', 'asec', 'acsc']:
    add(name + '-zero-pole', name, 0, 0, 'diagnostic', error='division_by_zero')
for name in ['ln', 'log10', 'log2']:
    add(name + '-zero-pole', name, 0, 0, 'diagnostic', error='domain_error')
for name in ['atan', 'acot']:
    for y in [1, -1]:
        add(f'{name}-pole-{y}', name, 0, y, 'diagnostic', error='domain_error')
for name in ['sin', 'cos']:
    add(name + '-outside-range', name, 1, 1000, 'diagnostic', error='unsupported_operation')
for name in ['sec', 'csc']:
    add(name + '-underflow', name, 1, 1000, 'diagnostic', error='unsupported_operation')
for x in [1000, -1000]:
    add('exp-outside-range-' + str(x), 'exp', x, 1, 'diagnostic', error='unsupported_operation')


def reference(name, z):
    if name == 'acot':
        # Axiom's real acot already uses atan2(1,x), with range (0,pi).
        return mp.pi / 2 - mp.atan(z)
    if name == 'ln':
        return mp.log(z)
    if name == 'log2':
        return mp.log(z) / mp.log(2)
    return getattr(mp, name)(z)


for case in cases:
    x, y = (float(case['input'][key]) for key in ['real', 'imaginary'])
    case['input']['realHex'], case['input']['imaginaryHex'] = x.hex(), y.hex()
    if 'expectedError' in case:
        case['mathematicalBasis'] = 'A stated pole or an entirely unrepresentable nonzero result is an explicit binary64 domain/range error.'
        continue
    rounded = []
    for digits in [500, 650]:
        with mp.workdps(digits):
            a, b, epsilon = mp.mpf(x), mp.mpf(y), mp.mpf('1e-450')
            side = case.get('sideLimit')
            if side == 'real-positive': a = epsilon
            if side == 'real-negative': a = -epsilon
            if side == 'imaginary-positive': b = epsilon
            if side == 'imaginary-negative': b = -epsilon
            result = reference(case['function'], mp.mpc(a, b))
            rounded.append((float(result.real), float(result.imag)))
            if digits == 650:
                case['referenceDecimal'] = {'real': mp.nstr(result.real, 55), 'imaginary': mp.nstr(result.imag, 55)}
    assert rounded[0] == rounded[1], case
    assert all(math.isfinite(value) for value in rounded[-1]), case
    case['expected'] = dict(zip(['real', 'imaginary'], map(repr, rounded[-1])))
    case['mathematicalBasis'] = 'Independent mpmath 1.3.0 evaluation of the exact stored binary64 input; 500/650 decimal digit results agree after binary64 rounding.'
    if case['function'] == 'acot':
        case['mathematicalBasis'] += ' The branch is pi/2-atan(z), extending the existing real (0,pi) range.'
    if case.get('sideLimit'):
        case['mathematicalBasis'] += ' The stated signed-zero side is the 1e-450 one-sided limit.'
fixture = {'schemaVersion': 1, 'arithmetic': 'complex-binary64', 'reference': {
    'library': 'mpmath', 'version': mp.__version__, 'precisionDecimalDigits': [500, 650],
    'inputInterpretation': 'Round decimal inputs to binary64 first, then lift exactly, including stated branch sides.',
    'zeroPolicy': 'Expected nonzero components must stay nonzero; the ULP tolerance has no absolute floor.',
    'runtimeDependency': False}, 'cases': cases}
(ROOT / 'Docs/ValidationCases/ComplexElementary.json').write_text(json.dumps(fixture, indent=2) + '\n')
print(len(cases), 'independent elementary cases')
