#!/usr/bin/env python3
"""Keep numeric radian inputs distinct from symbolic rational multiples of pi."""
from fractions import Fraction as Q
import math
from pathlib import Path
from test_native_polynomial_solve_reference import main
from version import ROOT

FIXTURE = ROOT/'Docs/ValidationCases/Radians.json'


def check(case, output, error):
    expected = case['expected']
    if 'error' in expected:
        if isinstance(error, dict) and error.get('code') == expected['error']:
            return []
        return ['Expected '+expected['error']+' for the actual pole']
    try:
        if error:
            return ['Unexpected error: '+str(error)]
        actual = output['value']['real']['_0']
        target = float.fromhex(expected['realHex'])
        if type(actual) not in (float, int) or not math.isfinite(actual) or output['exact'] is not False:
            return ['Expected a finite binary64 value']
        if (target == 0) != (actual == 0):
            return ['Zero status differs from the independent result']
        if abs(Q(actual)-Q(target)) > expected['maximumULPs'] * Q(math.ulp(target)):
            return ['Stored input diverges from the multiple-precision reference']
        if target != 0 and output['text'] in ('0','-0'):
            return ['Display lost a nonzero component']
    except (ValueError, KeyError, TypeError, ArithmeticError) as failure:
        return [str(failure)]
    return []


if __name__ == '__main__':
    raise SystemExit(main(fixture_path=FIXTURE, check_case=check, entry_point=Path(__file__),
        scope=__doc__, default_output=ROOT/'artifacts/radians/ReferenceResults.json'))
