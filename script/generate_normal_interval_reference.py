#!/usr/bin/env python3
"""Regenerate the fixed normal interval cases. Only this development tool uses mpmath."""
import json
import math
from pathlib import Path
import sys

import mpmath as mp

ROOT = Path(__file__).resolve().parent.parent
OUTPUT = ROOT / 'Docs/ValidationCases/NormalIntervalAccuracy.json'


def projected(value):
    # Avoid double rounding near underflow. Round directly to the nearest
    # multiple of the binary64 subnormal spacing, ties to even.
    if value < sys.float_info.min:
        unit = math.ulp(0.0)
        return float(mp.nint(value / unit)) * unit
    return float(mp.nstr(value, 110))


def reference(lower, upper, mean=0.0, sd=1.0):
    # Use the exact binary64 operands, not decimal interpretations of their
    # printed strings. Central intervals use erf to retain their small width.
    scale = mp.mpf(sd) * mp.sqrt(2)
    a, b = [(mp.mpf(x) - mp.mpf(mean)) / scale for x in (lower, upper)]
    if max(abs(a), abs(b)) < 1 or a <= 0 <= b:
        mass = (mp.erf(b) - mp.erf(a)) / 2
    elif a > 0:
        mass = (mp.erfc(a) - mp.erfc(b)) / 2
    else:
        mass = (mp.erfc(-b) - mp.erfc(-a)) / 2
    if not 0 <= mass <= 1 or (lower != upper and mass == 0):
        raise ValueError('The independent reference did not resolve the interval')
    return {'decimal': mp.nstr(mass, 110), 'binary64Hex': projected(mass).hex()}


def main():
    mp.mp.dps = 400
    tiny = math.ulp(0.0)
    inputs = [
        ('right-lost-mass', 38.46, 38.48),
        ('left-lost-mass', -38.48, -38.46),
        ('right-spurious-mass', 38.48, 38.49),
        ('left-spurious-mass', -38.49, -38.48),
        ('right-just-over-half-unit', 38.4, 38.401),
        ('two-subnormal-units', 38.45, 38.49),
        ('subnormal-tail-difference', 37.874, 37.875),
        ('wide-underflow', 39.0, 40.0),
        ('shifted-tail', 176.92, 176.96, 100.0, 2.0),
        ('short-subnormal-width', 0.0, 4*tiny, 0.0, 3.0),
        ('minimum-width', 0.0, tiny),
        ('cross-origin-subnormal', -tiny, tiny),
        ('small-normal-width', 0.0, 1e-300),
        ('adjacent-small-tail', 37.0, math.nextafter(37.0, math.inf)),
        ('adjacent-eight', 8.0, math.nextafter(8.0, math.inf)),
        ('adjacent-one', math.nextafter(1.0, 0.0), 1.0),
        ('adjacent-nonzero-mean', math.nextafter(1.0, 0.0), 1.0, 1.0, 1e-16),
        ('tiny-location-scale', -tiny, tiny, 0.0, tiny),
        ('overflowing-difference', -1e308, 1e308, 1e308, 1e308),
        ('adjacent-large-location', 1e308, math.nextafter(1e308, math.inf), 1e308, 1e300),
        ('ordinary-central', -1.0, 1.0),
        ('ordinary-left', -9.0, -8.0),
        ('ordinary-right', 8.0, 9.0),
        ('ordinary-shifted', 116.0, 118.0, 100.0, 2.0),
        ('equal-bounds', 2.0, 2.0),
        ('equal-signed-zero', -0.0, 0.0),
    ]
    cases = []
    for name, *values in inputs:
        lower, upper, mean, sd = values if len(values) == 4 else [*values, 0.0, 1.0]
        args = {'name': 'normal', 'op': 'probability', 'lower': lower, 'upper': upper, 'mean': mean, 'sd': sd}
        target = reference(lower, upper, mean, sd)
        with mp.workdps(550):
            if reference(lower, upper, mean, sd)['binary64Hex'] != target['binary64Hex']:
                raise ValueError('Reference precision disagreement in ' + name)
        cases.append({'id': name, 'request': {'operation': 'distribution', 'arguments': args},
                      'relativeTolerance': 0, **target})

    for name, expression, lower, upper in [
        ('right', 'normaldist().cdf(38.46,38.48)', 38.46, 38.48),
        ('left', 'normaldist().cdf(-38.48,-38.46)', -38.48, -38.46),
        ('underflow', 'normaldist().cdf(38.48,38.49)', 38.48, 38.49),
        ('adjacent', 'normaldist().cdf(0.9999999999999999,1)', math.nextafter(1.0, 0.0), 1.0),
        ('equal', 'normaldist().cdf(1/3,2/6)', 1/3, 1/3),
    ]:
        cases.append({'id': 'formula-' + name, 'request': {'operation': 'evaluate', 'arguments': {'expression': expression}},
                      'relativeTolerance': 0, **reference(lower, upper)})
    for name, lower, upper, sd in [('reversed', 2.0, 1.0, 1.0), ('invalid-scale', 1.0, 1.0, 0.0)]:
        cases.append({'id': name, 'request': {'operation': 'distribution', 'arguments':
                      {'name': 'normal', 'op': 'probability', 'lower': lower, 'upper': upper, 'sd': sd}},
                      'expectedError': 'operation_error'})
    for name, expression, error in [
        ('reversed', 'normaldist().cdf(1+1e-30,1)', 'domain_error'),
        ('collapsed', 'normaldist().cdf(1,1+1e-30)', 'unsupported_operation'),
    ]:
        cases.append({'id': 'formula-' + name, 'request': {'operation': 'evaluate', 'arguments': {'expression': expression}},
                      'expectedError': error})
    result = {'schemaVersion': 1, 'reference': {'library': 'mpmath', 'version': mp.__version__,
              'decimalDigits': mp.mp.dps, 'projectionCheckDigits': 550,
              'inputs': 'Exact binary64 values, including correctly rounded formula bounds. Equal and reversed original formula bounds are distinguished before projection.',
              'functions': ['erf', 'erfc', 'sqrt'], 'rounding': 'Nearest binary64 with a single subnormal rounding.'},
              'cases': cases}
    OUTPUT.write_text(json.dumps(result, indent=2, allow_nan=False) + '\n')
    print('Wrote', len(cases), 'normal interval reference cases')


if __name__ == '__main__':
    main()
