#!/usr/bin/env python3
"""Check every exact support coordinate, weight and query as a rational on the actual two protocols."""
from fractions import Fraction as Q
from pathlib import Path
from test_native_polynomial_solve_reference import main
from version import ROOT


def fraction(item):
    if not isinstance(item,dict) or set(item)!={'exact'}:
        raise ValueError('Lost the rational value or its exact type')
    q=item['exact']['_0']
    n,d=int(q['numerator']),int(q['denominator'])
    reduced=Q(n,d)
    if reduced.numerator!=n or reduced.denominator!=d:
        raise ValueError('Noncanonical fraction')
    return reduced


def check(case,output,error):
    expected=case['expected']
    if 'error' in expected:
        if output is not None or not isinstance(error,dict) or error.get('code')!=expected['error']:
            return ['Expected the original domain error']
        return []
    if error is not None:
        return ['Unexpected operation error '+str(error)]
    try:
        if output['exact'] is not True:
            return ['Missing top-level exactness']
        if 'list' in expected:
            actual=list(map(fraction,output['value']['list']['_0']))
            if actual!=list(map(Q,expected['list'])):
                return ['Incorrect ordered quantiles or samples']
        elif fraction(output['value'])!=Q(expected['fraction']):
            return ['Inexact mass, coordinate, or moment']
    except (ValueError,KeyError,ArithmeticError,TypeError) as failure:
        return [str(failure)]
    return []


if __name__=='__main__':
    raise SystemExit(main(fixture_path=ROOT/'Docs/ValidationCases/ExactDiscreteDistributions.json',
        check_case=check,entry_point=Path(__file__),scope=__doc__,
        default_output=ROOT/'artifacts/discrete-exact/ReferenceResults.json'))
