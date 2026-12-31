#!/usr/bin/env python3
"""Developer-only closed-form references for actual binary64 2×2 inputs."""
from decimal import Decimal, localcontext
from fractions import Fraction
import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CASES = [
    ('diagonal-small-root', [[1, 0], [0, 1e-20]]),
    ('diagonal-extreme-range', [[1e300, 0], [0, 1e-100]]),
    ('upper-triangular-small-root', [[1, 1], [0, 1e-20]]),
    ('lower-triangular-small-root', [[1e-20, 0], [1, 1]]),
    ('dense-small-determinant', [[1, 1], [1e-20, 2e-20]]),
    ('near-repeated-row', [[1, 1], [1, math.nextafter(1.0, 2.0)]]),
    ('real-irrational-pair', [[1, 2], [3, 4]]),
    ('complex-conjugate', [[0, -1], [1, 0]]),
    ('shifted-complex-conjugate', [[1, -1], [1, 1]]),
    ('tiny-complex-conjugate', [[1e-300, -1e-300], [1e-300, 1e-300]]),
    ('large-complex-conjugate', [[1e308, -1e308], [1e308, 1e308]]),
    ('large-real-irrational-pair', [[1e308, 1e307], [1e307, -1e308]]),
    ('minimum-subnormal-pair', [[0, math.ulp(0.0)], [math.ulp(0.0), 0]]),
    ('defective-repeated-root', [[1, 1], [0, 1]]),
    ('zero-matrix', [[0, 0], [0, 0]]),
    ('repeated-diagonal-root', [[3, 0], [0, 3]]),
    ('rank-one-exact-zero', [[1, 2], [2, 4]]),
    ('near-defective-real', [[1, 1], [1e-300, 1]]),
]


def references(values, precision):
    a, b = map(Fraction.from_float, map(float, values[0]))
    c, d = map(Fraction.from_float, map(float, values[1]))
    center = (a + d) / 2
    discriminant = ((a - d) / 2) ** 2 + b * c
    with localcontext() as context:
        context.prec = precision
        def decimal(value): return Decimal(value.numerator) / Decimal(value.denominator)
        real, radical = decimal(center), decimal(abs(discriminant)).sqrt()
        roots = [(real + radical, Decimal(0)), (real - radical, Decimal(0))] if discriminant >= 0 else [(real, radical), (real, -radical)]
        return [{'real': repr(float(real)), 'imaginary': repr(float(imaginary))} for real, imaginary in roots]


def main():
    cases = []
    for identifier, values in CASES:
        expected = references(values, 2500)
        assert expected == references(values, 5000), identifier
        cases.append({'id':identifier, 'request':{'operation':'matrix','arguments':{'op':'eigen','values':values}},
                      'expectedEigenvalues':expected,
                      'reference':'Exact Fraction characteristic coefficients of the supplied binary64 matrix; closed quadratic formula evaluated independently at Decimal2500 and Decimal5000 before final binary64 rounding.'})
    for identifier, values in [
        ('true-eigenvalue-overflow', [[float.fromhex('0x1.fffffffffffffp1023')]*2]*2),
        ('unrepresentable-normalized-component', [[1e300,1e-100],[0,1e-100]])]:
        cases.append({'id':identifier,'request':{'operation':'matrix','arguments':{'op':'eigen','values':values}},
                      'expectedError':'operation_error', 'expectedMessageContains':'binary64 range',
                      'reference':'The exact eigenvalue or required nonzero normalized eigenvector component is outside finite nonzero binary64 representation; do not silently manufacture zero.'})
    fixture={'schemaVersion':1,'reference':'Python standard-library Fraction and Decimal; no Axiom output is used to generate expectations.',
             'comparison':{'eigenvalueMaximumULPs':0,'maximumVectorNormError':2e-15,'maximumRelativeResidual':2e-12,'residualMetadataMaximumULPs':4},'cases':cases}
    destination=ROOT/'Docs/ValidationCases/SmallEigen.json'
    destination.write_text(json.dumps(fixture,indent=2)+'\n')
    print(str(destination))


if __name__=='__main__': main()
