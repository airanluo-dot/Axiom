#!/usr/bin/env python3
"""Check exact interval membership and unique binary64 projections of irrational quadratic roots."""
from collections import Counter
from fractions import Fraction as Q
import json
import math

from pathlib import Path

from test_native_polynomial_solve_reference import exact_key, main, surd_key
from version import ROOT


FIXTURE = ROOT / 'Docs/ValidationCases/QuadraticProjection.json'


def reference(case):
    # An independent integer square root encloses the radical without
    # decimal subtraction, rounded input coefficients or a root approximation.
    args, expected = case['request']['arguments'], case['expected']
    lower = Q.from_float(float(args['lower']))
    upper = Q.from_float(float(args['upper']))
    scale = 10**1100
    roots = []
    for factor in expected['quadraticFactors']:
        a, b, c = map(Q, factor)
        shift, square = -b / (2*a), (b*b - 4*a*c) / (4*a*a)
        if square < 0:
            continue
        n = math.isqrt((square.numerator * scale * scale) // square.denominator)
        lo, hi = Q(n, scale), Q(n + 1, scale)
        if not lo * lo < square < hi * hi:
            raise ValueError('Fixture requires a strict irrational-root enclosure')
        for sign, left, right in [(-1, shift-hi, shift-lo), (1, shift+lo, shift+hi)]:
            if right <= lower or left >= upper:
                continue
            if left < lower or right > upper:
                raise ValueError('Unresolved exact interval reference')
            x, y = float(left), float(right)
            if x.hex() != y.hex() or not math.isfinite(x):
                raise ValueError('Independent enclosure did not certify a single finite projection')
            roots.append((x, surd_key(shift, sign, square)))
    if len(roots) != expected['count']:
        raise ValueError('Root count contradicts the independent enclosures')
    if any(point == 0 for point, _ in roots) != (expected.get('error') == 'resource_limit'):
        raise ValueError('Underflow classification contradicts the independent enclosures')
    return sorted(roots)


def check(case, output, error):
    expected = case['expected']
    targets = reference(case)
    if 'error' in expected:
        return [] if isinstance(error, dict) and error.get('code') == expected['error'] else ['Missing in-interval range error']
    if error is not None or not isinstance(output, dict):
        return ['Unexpected solver error: ' + str(error)]
    issues = []
    if case['request']['operation'] == 'explain.solve':
        if not output.get('steps') or not isinstance(output.get('solution'), dict):
            return ['Missing verified learning steps or shared solution']
        output = output['solution']
    field = expected['field']
    excluded = field == 'excludedPoints'
    exact_field = 'exactExcludedPoints' if excluded else 'exactRoots'
    status = 'identity' if excluded else 'finite' if targets else 'none'
    if output.get('status') != status or output.get('isComplete') is not True:
        issues.append('Incorrect status or solution completeness')
    if excluded and output.get('exclusionsAreComplete') is not True:
        issues.append('Incorrect exclusion completeness')
    if output.get('roots' if excluded else 'excludedPoints') != []:
        issues.append('Solutions and exclusions were mixed')
    actual = output.get(field)
    if not isinstance(actual, list) or len(actual) != len(targets):
        issues.append('Incorrect ' + field + ' cardinality')
    else:
        for i, (coordinate, (target, _)) in enumerate(zip(actual, targets)):
            if type(coordinate) not in (float, int) or coordinate != target:
                issues.append(f'{field}[{i}] differs from the certified projection {target.hex()}')
    identities = output.get(exact_field)
    if not isinstance(identities, list) or not all(isinstance(item, str) for item in identities):
        issues.append('Missing ' + exact_field)
    elif Counter(map(exact_key, identities)) != Counter(key for _, key in targets):
        issues.append('The rational shift, radical sign or exact squared offset differs')
    return issues


if __name__ == '__main__':
    for case in json.loads(FIXTURE.read_text())['cases']:
        reference(case)
    raise SystemExit(main(fixture_path=FIXTURE, check_case=check, entry_point=Path(__file__), scope=__doc__,
        default_output=ROOT / 'artifacts/quadratic-projection/ReferenceResults.json'))
