#!/usr/bin/env python3
"""General nondegenerate conic references with exact independent incidence identities."""
from copy import deepcopy
from decimal import Decimal, localcontext
from fractions import Fraction as Q
from functools import lru_cache
import json
import math
from pathlib import Path
import sys

from test_complex_matrix_inverse_reference import cell
from test_native_polynomial_solve_reference import main
from version import ROOT

FIXTURE = ROOT / 'Docs/ValidationCases/GeneralConicIntersections.json'
CASE_COUNT = 20


def require(condition, message):
    if not condition:
        raise ValueError(message)


def decimal(value):
    value = Q(value)
    return Decimal(value.numerator) / Decimal(value.denominator)


def rational_sqrt(value):
    value = Q(value)
    if value < 0:
        return None
    n, d = math.isqrt(value.numerator), math.isqrt(value.denominator)
    return Q(n, d) if n*n == value.numerator and d*d == value.denominator else None


def transformed_coefficients(epsilon, affine, offset):
    (a, b), (c, d) = [[Q(x) for x in row] for row in affine]
    tx, ty = map(Q, offset)
    determinant = a*d-b*c
    require(determinant != 0, 'Singular independent affine reference')
    u = [d/determinant, -b/determinant]
    v = [-c/determinant, a/determinant]
    u.append(-u[0]*tx-u[1]*ty)
    v.append(-v[0]*tx-v[1]*ty)
    def expand(k, linear, constant):
        a, b, c = u
        d, e, f = v
        return [a*a+k*d*d, 2*a*b+2*k*d*e, b*b+k*e*e,
                2*a*c+2*k*d*f+linear*a, 2*b*c+2*k*e*f+linear*b,
                c*c+k*f*f+linear*c+constant]
    return [expand(Q(1), Q(0), Q(-1)),
            expand(Q(2), Q(1,2), -Q(3,2)-epsilon)]


def proportional(first, second):
    pivot = next((i for i, x in enumerate(first) if x), None)
    return pivot is not None and second[pivot] and all(
        x*second[pivot] == y*first[pivot] for x, y in zip(first, second))


@lru_cache(maxsize=2)
def cubic_bracket(bits):
    # t^3-t-2 has exactly one real root: its discriminant is 4-108<0.
    # It is strictly increasing on [1,2]. All bisection signs are rational.
    lower, upper = Q(1), Q(2)
    for _ in range(bits):
        midpoint = (lower+upper)/2
        value = midpoint**3-midpoint-2
        if value < 0:
            lower = midpoint
        else:
            upper = midpoint
    require(lower**3-lower-2 < 0 < upper**3-upper-2, 'Lost the exact cubic bracket')
    return lower, upper


def independent_points(reference, precision):
    with localcontext() as context:
        context.prec = precision
        if reference['family'] == 'rational-cubic':
            lower, upper = cubic_bracket(precision*3)
            def point(t):
                return ((1-t*t)/(1+t*t), 2*t/(1+t*t))
            p, q = point(lower), point(upper)
            require(all(float(a) == float(b) for a,b in zip(p,q)),
                    'Cubic coordinate bracket does not identify one binary64 value')
            midpoint = (lower+upper)/2
            irrational = tuple(decimal(x) for x in point(midpoint))
            return [(irrational, (None, None)), ((Decimal(1),Decimal(0)), (Q(1),Q(0)))]
        epsilon = Q(reference['epsilon'])
        radicand = Q(9,16)-epsilon
        if radicand < 0:
            return []
        s = decimal(radicand).sqrt()
        exact_s = rational_sqrt(radicand)
        (a,b),(c,d) = [[Q(x) for x in row] for row in reference['affine']]
        tx,ty = map(Q, reference['offset'])
        branches = [-1] if radicand == 0 else [-1,1]
        points = []
        for sign in branches:
            exact_u = None if exact_s is None else Q(1,4)+sign*exact_s
            if sign < 0:
                u = Decimal(1)/4-s
                squared = Decimal(3)/8+decimal(epsilon)+s/2
            else:
                # 3/4-s = epsilon/(3/4+s). Do not subtract already-rounded
                # nearly equal values before taking the small transverse root.
                denominator = Decimal(3)/4+s
                u = 1-decimal(epsilon)/denominator
                squared = decimal(epsilon)*(Decimal(5)/4+s)/denominator
            exact_square = None if exact_u is None else 1-exact_u*exact_u
            if exact_square is not None:
                squared = decimal(exact_square)
            if squared < 0:
                continue
            exact_v = None if exact_square is None else rational_sqrt(exact_square)
            magnitude = squared.sqrt()
            for direction in ([1] if squared == 0 else [-1,1]):
                v = direction*magnitude
                ev = None if exact_v is None else direction*exact_v
                output = (decimal(a)*u+decimal(b)*v+decimal(tx),
                          decimal(c)*u+decimal(d)*v+decimal(ty))
                exact = []
                for left,right,translation in [(a,b,tx),(c,d,ty)]:
                    known_u = Q(0) if left == 0 else None if exact_u is None else left*exact_u
                    known_v = Q(0) if right == 0 else None if ev is None else right*ev
                    exact.append(None if known_u is None or known_v is None else known_u+known_v+translation)
                points.append((output,tuple(exact)))
        return sorted(points, key=lambda pair: pair[0])


@lru_cache(maxsize=32)
def reference_points(serialized):
    reference = json.loads(serialized)
    first = independent_points(reference, 512)
    second = independent_points(reference, 1024)
    project = lambda points: [(tuple(float(x) for x in point), exact) for point,exact in points]
    require(project(first) == project(second), 'Independent precision checks disagree')
    return second


def points_for(case):
    return reference_points(json.dumps(case['reference'], sort_keys=True))


def preflight(cases):
    require(len(cases) == CASE_COUNT and len({c['id'] for c in cases}) == CASE_COUNT,
            'The twenty original general-conic requests are missing or duplicated')
    references = []
    for case in cases:
        ref, expected = case['reference'], case['expected']
        supplied = [[Q(x) for x in row] for row in ref['sourceCoefficients']]
        if ref['family'] == 'nested-ellipse':
            independent = transformed_coefficients(Q(ref['epsilon']), ref['affine'], ref['offset'])
            require(all(proportional(a,b) for a,b in zip(independent,supplied)),
                    'The reference geometry differs from the original source coefficients')
        else:
            require(supplied == [[Q(1),Q(0),Q(1),Q(0),Q(0),Q(-1)],
                                [Q(1),Q(1),Q(2),Q(1),Q(1),Q(-2)]],
                    'The mixed rational/cubic source changed')
        if ref.get('sourceArithmetic') == 'stored-binary64':
            arguments = case['request']['arguments']
            if arguments['op'] == 'conicIntersections':
                actual = [arguments['first']['quadratic'], arguments['second']['quadratic']]
            else:
                require(all(isinstance(node.get('label'), str)
                            for node in arguments['geometry']['nodes']),
                        'Stored GeometryNode JSON needs its required label field')
                actual = [node['construction']['conic']['_0']['quadratic']
                          for node in arguments['geometry']['nodes']]
            stored = [[Q.from_float(float(row[key])) for key in ('a','b','c','d','e','f')]
                      for row in actual]
            require(stored == supplied, 'The direct reference does not use the original binary64 coefficient bits')
        for a,b,c,d,e,f in supplied:
            require(4*a*c-b*b > 0 and
                    (4*a*c-b*b)*f+b*d*e-a*e*e-c*d*d != 0,
                    'This fixed general-conic source became rank-one or degenerate')
        points = points_for(case)
        rounded = [tuple(float(x) for x in point) for point,_ in points]
        if expected['kind'] == 'error':
            proof = expected['referenceProof']
            if proof == 'collision':
                require(len(set(rounded)) < len(points), 'The representation collision is not real')
            elif proof == 'underflow':
                require(any(x != 0 and float(x) == 0 for point,_ in points for x in point),
                        'The nonzero underflow is not independently established')
            elif proof == 'overflow':
                require(any(not math.isfinite(float(x)) for point,_ in points for x in point),
                        'The final overflow is not independently established')
            else:
                raise ValueError('Unknown reference range proof')
        else:
            require(len(points) == expected['count'] and expected['maximumULPs'] == 0,
                    'The fixed exact topology or zero-ULP expectation changed')
            require(len(set(rounded)) == len(points) and
                    all(math.isfinite(float(x)) and (x == 0 or float(x) != 0)
                        for point,_ in points for x in point),
                    'A successful reference requires unrepresentable coordinates')
        references.append({'id':case['id'], 'count':len(points),
            'coordinates':[[str(x) for x in point] for point,_ in points],
            'exactComponents':[[str(x) if x is not None else None for x in exact] for _,exact in points]})
    return references


def check(case, output, error):
    try:
        expected = case['expected']
        if expected['kind'] == 'error':
            require(isinstance(error,dict) and error.get('code') == expected['code'],
                    'Expected '+expected['code']+', received '+str(error))
            require(all(x.lower() in error.get('message','').lower() for x in expected['messageContains']),
                    'The range or distinct-point diagnostic is missing')
            return []
        require(error is None, 'Unexpected original-conic error: '+str(error))
        reference = points_for(case)
        if expected['kind'] == 'conic-result':
            actual = output['points']
            require(output['tolerance'] == expected['tolerance'], 'Requested tolerance changed')
            residual = output['maximumNormalizedResidual']
            require(type(residual) in (int,float) and 0 <= residual <= expected['maximumResidual'],
                    'Missing or excessive original-equation residual')
            require(isinstance(output['method'],str) and output['method'] and isinstance(output['notes'],list),
                    'Missing direct method and limit metadata')
            require(len(actual) == len(reference), 'Direct conic cardinality differs from exact elimination')
            for index,(point,(target,_)) in enumerate(zip(actual,reference)):
                for name,coordinate in zip(('x','y'),target):
                    value = point[name]
                    require(type(value) in (int,float) and math.isfinite(value) and value == float(coordinate),
                            'Direct point '+str(index)+' '+name+' differs from the independent zero-ULP coordinate')
            return []
        typed = output if expected['kind'] == 'typed-points' else output['value']
        actual = typed['list']['_0']
        require(len(actual) == len(reference), 'Intersection cardinality differs from exact elimination')
        all_exact = True
        for index,(point,(target,exact_target)) in enumerate(zip(actual,reference)):
            coordinates = point['point']['_0']['coordinates']
            require(len(coordinates) == 2, 'An intersection is not two-dimensional')
            for axis,(node,number,rational) in enumerate(zip(coordinates,target,exact_target)):
                require(isinstance(node,dict) and set(node) in ({'real'},{'exact'}), 'Nonreal or malformed coordinate')
                value, rounded, exact = cell(node)
                should_be_exact = expected['sourceExact'] and rational is not None
                require(exact == should_be_exact, 'Original exact/approximate coordinate provenance changed')
                if exact:
                    require(value == (rational,Q(0)), 'An exact coordinate changed')
                else:
                    require(rounded[0] == float(number),
                            'Point '+str(index)+' coordinate '+str(axis)+' differs from independent zero-ULP projection')
                    require(rounded[0] != 0 or number == 0, 'A nonzero intersection coordinate was lost')
                all_exact = all_exact and exact
        if expected['kind'] == 'points':
            require(output['exact'] is all_exact and isinstance(output['text'],str) and output['text'],
                    'Evaluation result provenance or display text is missing')
        return []
    except (KeyError,TypeError,ValueError,IndexError,ArithmeticError) as failure:
        return [str(failure)]


def self_test(cases):
    references = preflight(cases)
    checks = ['twenty fixed requests and exact conic equations',
              'nondegenerate positive-definite quadratic parts',
              '512/1024-digit independently stable projections',
              'near-tangent transverse square without prior cancellation',
              'one exact tangency plus two transverse points',
              'two repeated tangencies', 'empty real intersection',
              'rationally bracketed unique cubic and exact cardinal point',
              'unrepresentable nonzero underflow and overflow remain errors',
              'four distinct points may have a genuine binary64 collision']
    original = next(c for c in cases if c['id'] == 'nonconcentric-four-original')
    ref = points_for(original)
    good = {'value': {'list': {'_0': [{'point': {'_0': {'coordinates':
        [{'real': {'_0': float(x)}} for x in point]}}} for point,_ in ref]}},
        'exact':False,'text':'independent verifier control'}
    require(not check(original,good,None), 'The independent success control is invalid')
    checks.append('independent positive response')
    for name,modify in [
        ('reject missing intersection', lambda v: v['value']['list']['_0'].pop()),
        ('reject false zero', lambda v: v['value']['list']['_0'][-1]['point']['_0']['coordinates'][1].update(real={'_0':0.0})),
        ('reject one-ULP perturbation', lambda v: v['value']['list']['_0'][0]['point']['_0']['coordinates'][0].update(
            real={'_0':math.nextafter(v['value']['list']['_0'][0]['point']['_0']['coordinates'][0]['real']['_0'],math.inf)})),
        ('reject exact relabel', lambda v: v.update(exact=True))]:
        bad = deepcopy(good)
        modify(bad)
        require(bool(check(original,bad,None)),name)
        checks.append(name)
    result = {'schemaVersion':1,'passed':True,'caseCount':len(cases),
              'referenceControlCount':len(checks),'checks':checks,'independentReferences':references,
              'scope':'Independent mathematical/harness controls only; no product process or Mac execution.'}
    output = ROOT / 'artifacts/general-conic/ReferenceControls.json'
    output.parent.mkdir(parents=True,exist_ok=True)
    output.write_text(json.dumps(result,indent=2)+'\n')
    print(json.dumps({key:result[key] for key in ('caseCount','referenceControlCount','passed')}))


if __name__ == '__main__':
    cases = json.loads(FIXTURE.read_text())['cases']
    if '--self-test' in sys.argv:
        self_test(cases)
    else:
        preflight(cases)
        raise SystemExit(main(fixture_path=FIXTURE,
            default_output=ROOT / 'artifacts/general-conic/ReferenceResults.json',
            check_case=check,entry_point=Path(__file__),scope=__doc__))
