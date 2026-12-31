#!/usr/bin/env python3
"""Generate fixed normal-tail references; mpmath is test-only, never a runtime dependency."""
import json
import math
from pathlib import Path
import mpmath as mp

ROOT = Path(__file__).resolve().parent.parent
OUTPUT = ROOT / 'Docs/ValidationCases/NormalTailAccuracy.json'


def reference(value, signed_zero=None):
    rounded = float(value) if signed_zero is None else signed_zero
    return {'decimal': mp.nstr(value, 110), 'binary64Hex': rounded.hex()}


def probability(x, mean=0.0, sd=1.0, upper=False, multiplier=1):
    z = (mp.mpf(x) - mp.mpf(mean)) / mp.mpf(sd)
    if not upper: z = -z
    return reference(mp.erfc(z / mp.sqrt(2)) * multiplier / 2)


def quantile(p, mean=0.0, sd=1.0):
    if p == 0.5: return reference(mp.mpf(mean), signed_zero=mean if mean == 0 else None)
    q = mp.sqrt(2) * mp.erfinv(2 * mp.mpf(p) - 1)
    return reference(mp.mpf(mean) + mp.mpf(sd) * q)


def main():
    mp.mp.dps = 400
    probabilities, quantiles, cases = [], [], []
    for x in [-10.0, -38.0, -38.4, -38.46, -38.48, -38.49, -38.5, -39.0, -0.0, 0.0, 10.0]:
        name = 'cdf-' + x.hex()
        expected = probability(x)
        probabilities.append({'id': name, 'x': x, 'mean': 0.0, 'sd': 1.0, 'upperTail': False, 'multiplier': 1, **expected})
        cases.append({'id': name, 'request': {'operation': 'distribution', 'arguments': {'name': 'normal', 'op': 'cdf', 'x': x}},
                      'relativeTolerance': 5e-14 if abs(x) <= 10 else 0, **expected})
        # The right-tail API is public in AxiomNumerics, although the generic
        # structured distribution operation currently exposes intervals, not sf.
        probabilities.append({'id': name + '-survival-symmetry', 'x': -x, 'mean': 0.0, 'sd': 1.0,
                              'upperTail': True, 'multiplier': 1, **expected})
    for x, mean, sd in [(-1e308, 1e308, 1e308), (1e308, -1e308, 1e308),
                        (-7.696e-307, 0.0, 2e-308), (23.04, 100.0, 2.0)]:
        probabilities.append({'id': 'scaled-cdf-' + str(len(probabilities)), 'x': x, 'mean': mean, 'sd': sd,
                              'upperTail': False, 'multiplier': 1, **probability(x, mean, sd)})
    for x, alternative in [(10.0, 'greater'), (-10.0, 'less'), (10.0, 'twoSided'),
                            (38.46, 'greater'), (38.48, 'greater'), (38.48, 'twoSided'),
                            (38.49, 'twoSided'), (38.5, 'twoSided'), (39.0, 'twoSided')]:
        multiplier = 2 if alternative == 'twoSided' else 1
        expected = probability(-abs(x), multiplier=multiplier)
        name = 'z-' + x.hex() + '-' + alternative
        cases.append({'id': name, 'request': {'operation': 'statistics', 'arguments':
                      {'op': 'ztest', 'data': [x], 'sigma': 1, 'null': 0, 'alternative': alternative}},
                      'relativeTolerance': 5e-14 if abs(x) <= 10 else 0, **expected})
        probabilities.append({'id': name, 'x': -abs(x), 'mean': 0.0, 'sd': 1.0,
                              'upperTail': False, 'multiplier': multiplier, **expected})
    specs = [(p, 0.0, 1.0) for p in [math.ulp(0.0), 1e-320, 1e-300, 1e-30,
             math.nextafter(0.5, 0), math.nextafter(0.5, 1), 0.025, 0.375, 0.5, 0.625, 0.975, math.nextafter(1.0, 0)]]
    specs += [(0.5, -0.0, 2.0), (0.025, 1e308, 1e308), (0.975, -1e308, 1e308),
              (0.15865525393145707, 1.0, 1.0), (0.02275013194817921, 1e308, 5e307),
              (0.975, 0.0, 1e-300), (0.025, 0.0, math.ulp(0.0)),
              (math.nextafter(0.5, 0), 0.0, math.ulp(0.0)),
              (math.nextafter(0.5, 1), -0.0, math.ulp(0.0)),
              (0.025, 0.0, 1e308), (0.975, 0.0, 1e308)]
    for index, (p, mean, sd) in enumerate(specs):
        expected = quantile(p, mean, sd)
        name = 'quantile-' + str(index)
        quantiles.append({'id': name, 'p': p, 'mean': mean, 'sd': sd, **expected})
        cases.append({'id': name, 'request': {'operation': 'distribution', 'arguments':
                      {'name': 'normal', 'op': 'quantile', 'p': p, 'mean': mean, 'sd': sd}},
                      'relativeTolerance': 0, 'expectedError': 'operation_error' if math.isinf(float.fromhex(expected['binary64Hex'])) else None,
                      **expected})
    for p in [0, 1]:
        cases.append({'id': 'unbounded-endpoint-' + str(p), 'request': {'operation': 'distribution', 'arguments':
                      {'name': 'normal', 'op': 'quantile', 'p': p}}, 'expectedError': 'operation_error'})
    for expression, expected in [
        ('normaldist().cdf(-38.48)', probability(-38.48)),
        ('normaldist().inversecdf(5e-324)', quantile(5e-324)),
        ('normaldist().inversecdf(0.9999999999999999)', quantile(0.9999999999999999)),
        ('normaldist(1e308,1e308).inversecdf(0.025)', quantile(.025, 1e308, 1e308)),
        ('ztest([38.49],1).null(0).p', probability(-38.49, multiplier=2))]:
        cases.append({'id': 'expression-' + str(len(cases)), 'request': {'operation': 'evaluate', 'arguments': {'expression': expression}},
                      'relativeTolerance': 0, **expected})
    # Independently bound a huge finite standardized argument by a moderate
    # tail which already rounds to zero. Do not construct a gigantic exponent
    # in the test oracle or force an application output to zero.
    zero_bound = probability(-50.0)
    assert float.fromhex(zero_bound['binary64Hex']) == 0
    probabilities += [
        {'id': 'finite-huge-standardized-left', 'x': -1.0, 'mean': 1.0, 'sd': math.ulp(0.0),
         'upperTail': False, 'multiplier': 1, 'decimal': '0', 'binary64Hex': 0.0.hex(),
         'referenceBound': '0 < CDF < CDF(-50); monotonicity and exact positive scale', 'bound': zero_bound},
        {'id': 'finite-huge-standardized-right', 'x': 1.0, 'mean': -1.0, 'sd': math.ulp(0.0),
         'upperTail': True, 'multiplier': 2, 'decimal': '0', 'binary64Hex': 0.0.hex(),
         'referenceBound': '0 < 2*survival < 2*CDF(-50); both bound projections are zero', 'bound': zero_bound}]
    result = {'schemaVersion': 1, 'reference': {'library': 'mpmath', 'version': mp.__version__, 'decimalDigits': mp.mp.dps,
              'inputMeaning': 'Exact binary64 values of each JSON numeric input; no decimal reinterpretation',
              'functions': ['erfc', 'sqrt', 'erfinv'],
              'scope': 'Fixed normal probabilities, inverse CDF, affine projection and z-test tails only; not complete statistics acceptance.'},
              'nativeProbabilityCases': probabilities, 'nativeQuantileCases': quantiles, 'cases': cases}
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_text(json.dumps(result, indent=2, allow_nan=False) + '\n')
    print(json.dumps({'nativeProbabilities': len(probabilities), 'nativeQuantiles': len(quantiles), 'interfaceCases': len(cases)}))


if __name__ == '__main__':
    main()
