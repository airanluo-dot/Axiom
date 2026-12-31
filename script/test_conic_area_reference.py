#!/usr/bin/env python3
"""General-conic ellipse areas through actual CLI/MCP with independent exact references."""
from decimal import Decimal, localcontext
from fractions import Fraction
from functools import lru_cache
from copy import deepcopy
import json
import math
from pathlib import Path
import sys

from test_conic_transform_reference import rational
from test_exact_geometry_reference import check as check_error, check_value, unpack_mcp
from test_native_polynomial_solve_reference import main
from test_polynomial_factor_reference import scalar_result
from version import ROOT

FIXTURE = ROOT / 'Docs/ValidationCases/ConicArea.json'


def square_reference(coefficients, coefficient_projection=None):
    """Use the homogeneous 3x3 determinant, not the product's center evaluation."""
    values = list(map(rational, coefficients))
    if coefficient_projection == 'stored-binary64':
        values = [Fraction.from_float(float(value)) for value in values]
    elif coefficient_projection is not None:
        raise ValueError('Unknown reference coefficient projection contract')
    a, b, c, d, e, f = values
    delta = 4*a*c-b*b
    if delta <= 0:
        return None
    # Four times det([[A,B/2,D/2],[B/2,C,E/2],[D/2,E/2,F]]).
    determinant4 = delta*f + b*d*e - a*e*e - c*d*d
    shifted = determinant4/delta
    if not shifted or (shifted > 0) == (a > 0):
        return None
    return 4*determinant4*determinant4/(delta*delta*delta)


@lru_cache(maxsize=4)
def independent_pi(precision):
    # Machin's identity with an alternating series; no product/native library.
    # Extra decimal guard digits bound the truncation well below our two
    # independently rounded reference precisions. Projection must agree at both.
    with localcontext() as context:
        context.prec = precision + 30
        def arctangent_reciprocal(n):
            x = Decimal(1)/n
            square = x*x
            term = x
            total = term
            index = 1
            threshold = Decimal(10) ** (-precision-20)
            while True:
                term *= -square
                part = term/(2*index+1)
                total += part
                if abs(part) < threshold:
                    return total
                index += 1
        value = 16*arctangent_reciprocal(5)-4*arctangent_reciprocal(239)
        context.prec = precision
        return +value


def projected_square(square):
    if square <= 0:
        raise ValueError('A positive exact squared area coefficient is required')
    results = []
    for precision in (220, 300):
        with localcontext() as context:
            context.prec = precision
            value = independent_pi(precision)*(Decimal(square.numerator)/Decimal(square.denominator)).sqrt()
            results.append(float(value))
    if results[0] != results[1]:
        raise ValueError('Independent decimal projections did not stabilize')
    if not math.isfinite(results[0]) or results[0] == 0:
        raise OverflowError('The nonzero final area is outside binary64 range')
    return results[0]


def check(case, output, error):
    expected = case['expected']
    kind = expected['kind']
    if kind == 'scalar-control':
        if error is not None or not isinstance(output, dict):
            return ['Existing scalar area failed: ' + str(error)]
        if output.get('exact') is not (expected['scalarType'] == 'exact'):
            return ['Existing scalar provenance changed']
        target = ({'exact': expected['value']} if expected['scalarType'] == 'exact'
                  else {'numeric': expected['value'], 'maxULPs': 0, 'scalarType': 'real'})
        return check_value(output.get('value'), target)
    if kind == 'projected-conic':
        if error is not None or not isinstance(output, dict) or output.get('exact') is not False:
            return ['The numerical conic image lost its approximate geometry contract']
        try:
            if set(output['value']) != {'geometry'}:
                raise ValueError('A typed geometric object is required')
            conic = output['value']['geometry']['_0']
            if conic['kind'] != 'conic' or conic['points'] != [] or len(conic['parameters']) != 6:
                raise ValueError('A general quadratic must have exactly six coefficients and no points')
            for actual, source in zip(conic['parameters'], expected['coefficients']):
                if set(actual) != {'real'} or set(actual['real']) != {'_0'}:
                    raise ValueError('The numerical coefficient is not a stored real')
                number = actual['real']['_0']
                target = float(rational(source))
                if type(number) not in (int, float) or not math.isfinite(number) or float(number).hex() != target.hex():
                    raise ValueError('The stored binary64 coefficient differs from independent rounding')
        except (KeyError, TypeError, ValueError) as failure:
            return [str(failure)]
        return []
    square = square_reference(expected['coefficients'], expected.get('coefficientProjection'))
    if kind == 'non-ellipse':
        if square is not None:
            return ['The independent determinant does not justify rejecting an ellipse']
        return check_error({'expected': {**expected, 'kind': 'error'}}, output, error)
    if square is None:
        return ['A claimed area fixture is not a bounded, real, nondegenerate ellipse']
    try:
        target = projected_square(square)
    except OverflowError:
        if kind != 'range-error':
            return ['A success reference has an unrepresentable final area']
        return check_error({'expected': {**expected, 'kind': 'error'}}, output, error)
    if kind == 'range-error':
        return ['The independent final projection does not justify a range error']
    if error is not None:
        return ['Unexpected ellipse-area failure: ' + str(error)]
    if expected.get('outputKind', 'typed') == 'number':
        if type(output) not in (int, float) or not math.isfinite(output) or float(output) != target:
            return ['The measured area differs from the independent final binary64 projection']
        return []
    if not isinstance(output, dict) or output.get('exact') is not False:
        return ['A pi-based area must retain approximate result provenance']
    if not isinstance(output.get('text'), str):
        return ['The actual area result text is missing']
    return check_value(output.get('value'), {'numeric': repr(target), 'maxULPs': 0, 'scalarType': 'real'})


def self_test():
    cases = {case['id']: case for case in json.loads(FIXTURE.read_text())['cases']}
    checks = []
    def verify(label, condition):
        if not condition:
            raise AssertionError(label)
        checks.append(label)
    verify('axis ellipse determinant', square_reference(cases['general-axis-aligned']['expected']['coefficients']) == 4)
    verify('translated cross-term determinant', square_reference(cases['translated-cross-term']['expected']['coefficients']) == 16)
    verify('irrational determinant', square_reference(cases['irrational-determinant']['expected']['coefficients']) == Fraction(4, 3))
    for name in ('large-common-scale', 'tiny-common-scale', 'negative-equation-scale'):
        verify(name, square_reference(cases[name]['expected']['coefficients']) == Fraction(4, 3))
    for name in ('anisotropic-unprojectable-axes', 'near-rank-one-exact-determinant'):
        verify(name, square_reference(cases[name]['expected']['coefficients']) == 1)
    verify('exact huge translation cancellation', square_reference(cases['translated-large-cancellation']['expected']['coefficients']) == 4)
    verify('Machin known decimal prefix', str(independent_pi(220)).startswith('3.14159265358979323846264338327950288419716939937510'))
    verify('subnormal after complete expression', projected_square(Fraction(2)**-2148) == 3*math.ulp(0.0))
    verify('intermediate sqrt zero is rescued by pi', projected_square(Fraction(2)**-2152) == math.ulp(0.0))
    verify('near maximum final area stays finite', math.isfinite(projected_square(Fraction(2)**2044)))
    for name in ('nonzero-area-underflow', 'final-area-overflow'):
        square = square_reference(cases[name]['expected']['coefficients'])
        try:
            projected_square(square)
        except OverflowError:
            checks.append(name)
        else:
            raise AssertionError('Reference failed to require range error: ' + name)
    for name in ('empty-real-locus', 'point-degeneracy', 'hyperbola-is-unbounded',
                 'parabola-is-unbounded', 'parallel-lines', 'double-line'):
        verify(name, square_reference(cases[name]['expected']['coefficients']) is None)
    sample = cases['general-axis-aligned']
    good = {'exact': False, 'text': 'independent control',
            'value': {'real': {'_0': projected_square(Fraction(4))}}}
    verify('valid independent reply control', not check(sample, good, None))
    for label, value in [('false zero', 0.0), ('wrong sign', -good['value']['real']['_0']),
                         ('one ULP error', math.nextafter(good['value']['real']['_0'], math.inf))]:
        bad = {**good, 'value': {'real': {'_0': value}}}
        verify('reject '+label, bool(check(sample, bad, None)))
    verify('reject exact relabel', bool(check(sample, {**good, 'exact': True}, None)))
    verify('reject unexpected domain error', bool(check(sample, None, {'code': 'domain_error', 'message': 'unsupported'})))
    # Ordinary numerical conic images have a declared binary64 coefficient
    # boundary. Check its exact bits before measuring that different polynomial.
    stored_a = Fraction.from_float(float(Fraction(1, 36)))
    stored_c = Fraction.from_float(float(Fraction(1, 9)))
    verify('stored A binary64 ratio', stored_a == Fraction(2001599834386887, 72057594037927936))
    verify('stored C binary64 ratio', stored_c == Fraction(2001599834386887, 18014398509481984))
    stored_pi_coefficient = Fraction(36028797018963968, 2001599834386887)
    stored_square = square_reference(cases['negative-dilation']['expected']['coefficients'], 'stored-binary64')
    verify('stored polynomial area identity', stored_square == stored_pi_coefficient**2)
    verify('stored polynomial differs from the ideal input',
           stored_square != 18**2 and projected_square(stored_square) != projected_square(Fraction(18**2)))
    conic_reply = {'exact': False, 'value': {'geometry': {'_0': {'kind': 'conic', 'points': [],
                   'parameters': [{'real': {'_0': float(rational(s))}} for s in ['1/36','0','1/9','0','0','-1']]}}}}
    verify('independent stored coefficient reply', not check(cases['explicitly-rounded-conic-coefficients'], conic_reply, None))
    malformed_conic = deepcopy(conic_reply)
    malformed_conic['value']['geometry']['_0']['parameters'][0]['real']['_0'] = math.nextafter(float(Fraction(1,36)), math.inf)
    verify('reject a changed stored coefficient', bool(check(cases['explicitly-rounded-conic-coefficients'], malformed_conic, None)))
    exact_image = cases['negative-dilation-returned-coefficients']
    verify('reject separately rounded coefficients for an exactly scalable image', bool(check(exact_image, conic_reply, None)))
    verify('exact dilation area', square_reference(exact_image['expected']['coefficients']) == 18**2)
    scalar_reply = {'jsonrpc': '2.0', 'id': 'stored-document-measure', 'result': {'isError': False,
        'structuredContent': {'result': projected_square(Fraction(4))},
        'content': [{'type': 'text', 'text': repr(projected_square(Fraction(4)))}]}}
    verify('typed, unspecified and malformed declarations stay strict', all(
        not scalar_result(item) for item in
        ({}, {'expected': {'outputKind': 'typed'}}, {'expected': None}, {'numericScalar': 1},
         {'expected': {'outputKind': 'number'}})))
    scalar_case = cases['stored-document-measure']
    verify('numeric measure fixture explicitly declares its MCP scalar wrapper',
           scalar_result(scalar_case))
    decoded, error, issues = unpack_mcp(scalar_reply,
                                      numeric_scalar=scalar_result(scalar_case))
    verify('declared numeric scalar MCP wrapper',
           not issues and error is None and not check(cases['stored-document-measure'], decoded, error))
    for label, replacement in [('extra field', {'result': 2.0, 'extra': 1}),
                               ('missing result', {}), ('boolean scalar', {'result': True}),
                               ('bare number', 2.0)]:
        bad = deepcopy(scalar_reply)
        bad['result']['structuredContent'] = replacement
        verify('reject scalar wrapper '+label, bool(unpack_mcp(bad, numeric_scalar=True)[2]))
    disagreement = deepcopy(scalar_reply)
    disagreement['result']['content'][0]['text'] = '0'
    verify('reject scalar text disagreement', bool(unpack_mcp(disagreement, numeric_scalar=True)[2]))
    verify('undeclared scalar wrapper stays rejected', bool(unpack_mcp(scalar_reply, numeric_scalar=False)[2]))
    missing_declaration = deepcopy(scalar_case)
    missing_declaration.pop('numericScalar')
    verify('removing the fixture declaration still rejects the numeric wrapper',
           bool(unpack_mcp(scalar_reply, numeric_scalar=scalar_result(missing_declaration))[2]))
    result = {'schemaVersion': 1, 'passed': True, 'referenceControlCount': len(checks),
              'checks': checks, 'scope': 'Independent Fraction determinant and Machin/Decimal references; no product execution.'}
    output = ROOT / 'artifacts/conic-area/ReferenceControls.json'
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(result, indent=2)+'\n')
    print(json.dumps(result))


if __name__ == '__main__':
    if '--self-test' in sys.argv:
        self_test()
    else:
        raise SystemExit(main(fixture_path=FIXTURE,
            default_output=ROOT / 'artifacts/conic-area/ReferenceResults.json',
            check_case=check, entry_point=Path(__file__), scope=__doc__))
