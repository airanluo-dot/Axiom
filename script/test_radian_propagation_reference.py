#!/usr/bin/env python3
"""Keep actual returned values, selected branches, list entries and raw numeric inputs distinct."""
import math
from pathlib import Path
from test_native_polynomial_solve_reference import main
from version import ROOT


def check(case, result, error):
    target = case['expected']
    if 'error' in target:
        if isinstance(error,dict) and error.get('code') == target['error'] and result is None:
            return []
        return ['Expected the exact pole domain error']
    if error is not None:
        return ['Unexpected error '+str(error)]
    try:
        def number(value):
            x = value['real']['_0']
            if type(x) not in (int,float) or not math.isfinite(x):
                raise ValueError('Expected a finite real')
            return float(x)
        value = result['value']
        if 'values' in target:
            def items(node):
                if 'list' in node:
                    return [items(v) for v in node['list']['_0']]
                return number(node)
            if items(value) != target['values']:
                return ['List member, shape or selected branch differs']
        else:
            x, y = number(value), float.fromhex(target['bits'])
            if (x == 0) != (y == 0) or abs(x-y)>target.get('ulps',0)*math.ulp(y):
                return ['Wrong real value or zero status']
        if result['exact'] is not False:
            return ['Unexpected exactness flag']
    except (KeyError, TypeError, ValueError, ArithmeticError) as exc:
        return [str(exc)]
    return []


if __name__=='__main__':
    raise SystemExit(main(fixture_path=ROOT/'Docs/ValidationCases/RadianPropagation.json',
        check_case=check, entry_point=Path(__file__), scope=__doc__,
        default_output=ROOT/'artifacts/radian-propagation/ReferenceResults.json'))
