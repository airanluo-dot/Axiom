#!/usr/bin/env python3
"""Ellipse perimeter through actual CLI/MCP with independent exact and AGM references."""
from decimal import Decimal, localcontext
from fractions import Fraction
import json
import math
from pathlib import Path
import sys

from test_conic_area_reference import independent_pi, check as area_check
from test_conic_transform_reference import rational
from test_exact_geometry_reference import check as check_error, check_value
from test_native_polynomial_solve_reference import main
from version import ROOT

FIXTURE = ROOT / 'Docs/ValidationCases/ConicPerimeter.json'


def axis_invariants(expected):
    """Exact centered quadratic and inverse trace; no rounded axes or library output."""
    if 'axes' in expected:
        a, b = map(rational, expected['axes'])
        if a <= 0 or b <= 0:
            return None
        return a*a+b*b, a*a*b*b
    q = list(map(rational, expected['coefficients']))
    if expected.get('coefficientProjection') == 'stored-binary64':
        q = [Fraction.from_float(float(value)) for value in q]
    elif expected.get('coefficientProjection') is not None:
        raise ValueError('Unknown coefficient projection contract')
    a, b, c, d, e, f = q
    delta = 4*a*c-b*b
    if delta <= 0:
        return None
    x = (b*e-2*c*d)/delta
    y = (b*d-2*a*e)/delta
    k = -f-(d*x+e*y)/2
    if not k or (k > 0) != (a > 0):
        return None
    # Inverse of the positive normalized quadratic has eigenvalues a_axis²,b_axis².
    aa, bb, cc = a/k, b/(2*k), c/k
    determinant = aa*cc-bb*bb
    return (aa+cc)/determinant, 1/determinant


def agm_perimeter(total, product, precision):
    """DLMF 19.8 AGM identity, independent of product Carlson RG evaluation."""
    if total <= 0 or product <= 0:
        raise ValueError('Strictly positive squared semiaxes are required')
    discriminant = total*total-4*product
    if discriminant < 0:
        raise ValueError('Squared semiaxes are not real')
    with localcontext() as context:
        context.prec = precision + 30
        def decimal(value):
            return Decimal(value.numerator)/Decimal(value.denominator)
        major2 = (decimal(total)+decimal(discriminant).sqrt())/2
        minor2 = decimal(product)/major2
        ratio = minor2/major2
        a, b = Decimal(1), ratio.sqrt()
        remaining = (1+ratio)/2
        weight = Decimal(1)
        tolerance = Decimal(10)**(-precision-10)
        for _ in range(256):
            difference = (a-b)/2
            remaining -= weight*difference*difference
            mean = (a+b)/2
            geometric = (a*b).sqrt()
            a, b = mean, geometric
            weight *= 2
            if abs(a-b) <= tolerance*a:
                # 4*a_axis*E(k) = 2*pi*a_axis*remaining/AGM(1,b_axis/a_axis).
                result = 2*independent_pi(precision+20)*major2.sqrt()*remaining/a
                context.prec = precision
                return +result
        raise ArithmeticError('Independent AGM did not converge within its fixed bound')


def projected_perimeter(total, product):
    answers = [float(agm_perimeter(total, product, precision)) for precision in (220, 300)]
    if answers[0] != answers[1]:
        raise ValueError('Independent perimeter projections did not stabilize')
    if not math.isfinite(answers[0]) or answers[0] == 0:
        raise OverflowError('The nonzero final perimeter is outside binary64 range')
    return answers[0]


def check(case, output, error):
    expected = case['expected']
    kind = expected['kind']
    if kind in ('scalar-control', 'projected-conic'):
        return area_check(case, output, error)
    invariants = axis_invariants(expected)
    if kind == 'non-ellipse':
        if invariants is not None:
            return ['Independent exact quadratic does not justify rejection']
        return check_error({'expected': {**expected, 'kind': 'error'}}, output, error)
    if invariants is None:
        return ['A perimeter success fixture is not a bounded nondegenerate ellipse']
    try:
        target = projected_perimeter(*invariants)
    except OverflowError:
        if kind != 'range-error':
            return ['The final independent perimeter is outside binary64']
        return check_error({'expected': {**expected, 'kind': 'error'}}, output, error)
    if kind == 'range-error':
        return ['A range error is not justified by the independent final result']
    if error is not None:
        return ['Unexpected ellipse-perimeter failure: '+str(error)]
    if expected.get('outputKind', 'typed') == 'number':
        if type(output) not in (int, float) or not math.isfinite(output) or float(output) != target:
            return ['The scalar perimeter differs from independent final binary64 projection']
        return []
    if not isinstance(output, dict) or output.get('exact') is not False or not isinstance(output.get('text'), str):
        return ['An elliptic integral must retain approximate result provenance and actual text']
    return check_value(output.get('value'), {'numeric': repr(target), 'maxULPs': 0, 'scalarType': 'real'})


def series_perimeter(a, b, precision):
    """Independent complete-E binomial series, used only for moderate ratios."""
    with localcontext() as context:
        context.prec = precision+20
        a, b = Decimal(a), Decimal(b)
        m = 1-(b/a)**2
        if not 0 <= m <= Decimal('0.75'):
            raise ValueError('The reference series control is limited to m <= 3/4')
        term = result = Decimal(1)
        threshold = Decimal(10)**(-precision-10)
        for n in range(1, 10000):
            term *= (Decimal(n)-Decimal('1.5'))*(Decimal(n)-Decimal('0.5'))*m/(n*n)
            result += term
            if abs(term) < threshold:
                return 2*independent_pi(precision+10)*a*result
        raise ArithmeticError('Independent E series failed its fixed convergence bound')


def self_test():
    cases = {item['id']: item for item in json.loads(FIXTURE.read_text())['cases']}
    checks = []
    def verify(label, condition):
        if not condition:
            raise AssertionError(label)
        checks.append(label)
    expected = (Fraction(5), Fraction(4))
    for name in ('direct-ellipse', 'swapped-semiaxes', 'identity-rotation',
                 'translated-exact-cross-term', 'negative-equation-scale',
                 'large-common-scale', 'tiny-common-scale', 'large-translated-cancellation'):
        verify('exact axis invariants '+name, axis_invariants(cases[name]['expected']) == expected)
    verify('independent noncircular decimal prefix',
           str(agm_perimeter(*expected, 220)).startswith('9.688448220547676198428503196391829'))
    for a, b in [(2,1), (3,2), (1,1)]:
        value = agm_perimeter(Fraction(a*a+b*b), Fraction(a*a*b*b), 220)
        verify('AGM agrees with independent E series '+str((a,b)),
               abs(value-series_perimeter(a,b,220)) < Decimal('1e-200'))
    verify('circle analytic projection',
           projected_perimeter(Fraction(18), Fraction(81)) == float(6*independent_pi(300)))
    verify('nonzero thin axis is not a degenerate ellipse',
           projected_perimeter(1+Fraction(2)**-2148, Fraction(2)**-2148) == 4.0)
    verify('whole expression rescues subnormal semiaxes',
           projected_perimeter(Fraction(2)**-2151, Fraction(2)**-4304) == 2*math.ulp(0.0))
    verify('finite output despite squared-axis overflow',
           projected_perimeter(Fraction(2)**2042+1, Fraction(2)**2042) == float(Fraction(2)**1023))
    for name in ('nonzero-perimeter-underflow','final-perimeter-overflow'):
        try:
            projected_perimeter(*axis_invariants(cases[name]['expected']))
        except OverflowError:
            checks.append(name)
        else:
            raise AssertionError('Expected final projection range failure '+name)
    for name in ('empty-real-locus','point-degeneracy','hyperbola-is-unbounded',
                 'parabola-is-unbounded','parallel-lines'):
        verify('domain '+name, axis_invariants(cases[name]['expected']) is None)
    sample = cases['direct-ellipse']
    target = projected_perimeter(*expected)
    good = {'exact': False, 'text': repr(target), 'value': {'real': {'_0': target}}}
    verify('valid actual-shape control', not check(sample, good, None))
    for label, value in [('zero',0.0),('sign',-target),('one ULP',math.nextafter(target, math.inf))]:
        verify('reject '+label, bool(check(sample,{**good,'value':{'real':{'_0':value}}},None)))
    verify('reject exact relabel', bool(check(sample,{**good,'exact':True},None)))
    verify('reject unsupported', bool(check(sample,None,{'code':'domain_error','message':'unsupported'})))
    result = {'schemaVersion':1,'passed':True,'referenceControlCount':len(checks),'checks':checks,
              'scope':'Independent Fraction/Decimal AGM and complete-E series controls. No product execution.'}
    path = ROOT/'artifacts/conic-perimeter/ReferenceControls.json'
    path.parent.mkdir(parents=True,exist_ok=True)
    path.write_text(json.dumps(result,indent=2)+'\n')
    print(json.dumps(result))


if __name__ == '__main__':
    if '--self-test' in sys.argv:
        self_test()
    else:
        raise SystemExit(main(fixture_path=FIXTURE,
            default_output=ROOT/'artifacts/conic-perimeter/ReferenceResults.json',
            check_case=check, entry_point=Path(__file__), scope=__doc__))
