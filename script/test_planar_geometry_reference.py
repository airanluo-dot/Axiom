#!/usr/bin/env python3
"""Check fixed planar constructions, measurements and geometric constraints through CLI and MCP."""
from fractions import Fraction
from segment_length_reference import difference
import json
import math
from pathlib import Path
from test_arc_intersections_reference import check as check_geometry
from test_native_polynomial_solve_reference import main
from version import ROOT


FIXTURE = ROOT / 'Docs/ValidationCases/PlanarGeometry.json'


def finite(value):
    return type(value) in (int,float) and math.isfinite(value)


def coordinates(point):
    if set(point) != {'x','y'} or not all(finite(value) for value in point.values()):
        raise ValueError('Nonfinite or malformed point')
    return point['x'],point['y']


def residuals(nodes, constraints):
    """Compute each observable constraint from the returned document, not the reported residual vector."""
    constructions = {node['id']:node['construction'] for node in nodes}
    points = {name:coordinates(construction['freePoint']['_0'])
              for name,construction in constructions.items() if 'freePoint' in construction}

    def direction(p,q):
        return tuple(Fraction(x)-Fraction(y) for x,y in zip(points[q],points[p]))

    def length_difference(a, b, c, d):
        # Round the full difference only after subtracting independent
        # high-precision roots of the exact dyadic squared lengths.
        value = difference([*a, *b, *c, *d])
        projected = float(value)
        if value and projected == 0:
            raise ValueError('Nonzero distance residual falls below binary64')
        return projected

    def line(name):
        construction = constructions[name]['line']
        p,q = construction['through'],construction['and']
        x,y = direction(p,q)
        sign = -1 if -y < 0 or y == 0 and x < 0 else 1
        length = math.hypot(x,y)
        return -sign*y/length,sign*x/length,points[p]

    result = []
    for rule in constraints:
        if len(rule)!=1:
            raise ValueError('Expected a single typed geometric constraint')
        kind,params = next(iter(rule.items()))
        if kind=='fixedPoint':
            result.extend(x-y for x,y in zip(points[params['point']],coordinates(params['position'])))
        elif kind in ('horizontal','vertical','coincident'):
            delta = [x-y for x,y in zip(points[params['_0']],points[params['_1']])]
            result.extend(delta if kind=='coincident' else [delta[1 if kind=='horizontal' else 0]])
        elif kind=='distance':
            result.append(length_difference(points[params['first']], points[params['second']], (0, 0), (params['value'], 0)))
        elif kind=='angle':
            a,b = direction(params['vertex'],params['first'])
            c,d = direction(params['vertex'],params['second'])
            cross,dot = a*d-b*c,a*c+b*d
            scale = max(abs(cross),abs(dot))
            if not scale:
                raise ValueError('Zero ray in an angle constraint')
            signed = math.atan2(float(cross/scale),float(dot/scale))
            result.append(math.remainder(signed-params['radians'],math.tau))
        elif kind=='pointOnLine':
            a,b,(x,y) = line(params['line'])
            u,v = points[params['point']]
            result.append(a*(u-x)+b*(v-y))
        elif kind=='pointOnCircle':
            circle = constructions[params['circle']]['circleRadius']
            result.append(length_difference(points[params['point']], points[circle['center']], (0, 0), (circle['radius'], 0)))
        elif kind in ('parallel','perpendicular'):
            a,b,_ = line(params['_0'])
            c,d,_ = line(params['_1'])
            result.append(a*d-b*c if kind=='parallel' else a*c+b*d)
        elif kind=='equalLength':
            result.append(length_difference(points[params['firstStart']], points[params['firstEnd']],
                                            points[params['secondStart']], points[params['secondEnd']]))
        else:
            raise ValueError('Unverified constraint kind '+kind)
    return result


def check(case,output,error):
    expected = case['expected']
    if expected['kind'] != 'constraints':
        return check_geometry(case,output,error)
    if error is not None or not isinstance(output,dict):
        return ['Missing numerical constraint result: '+str(error)]
    args = case['request']['arguments']
    initial = args['geometry']
    issues = []
    try:
        document = output['document']
        if document['constraints'] != initial['constraints']:
            issues.append('The original constraints changed')
        nodes = document['nodes']
        if len(nodes) != len(initial['nodes']):
            raise ValueError('Missing or additional construction nodes')
        for before,after in zip(initial['nodes'],nodes):
            if 'freePoint' not in before['construction']:
                if before != after:
                    raise ValueError('A non-free construction changed')
            else:
                if any(before[key]!=after[key] for key in ['id','label']) or set(after['construction'])!={'freePoint'}:
                    raise ValueError('A free point changed identity or type')
        iterations = output['iterations']
        if type(iterations)!=int or not 0<=iterations<=args['iterations']:
            issues.append('Inconsistent iteration budget')
        if expected['stationary'] and (iterations!=0 or document!=initial):
            issues.append('The originally satisfied geometry should be unchanged')
        observed = output['residuals']
        reference = residuals(nodes,initial['constraints'])
        if not isinstance(observed,list) or len(observed)!=len(reference) or not all(map(finite,observed)):
            raise ValueError('Missing, extra or nonfinite residuals')
        if any(not finite(x) or abs(x-y)>2*math.ulp(x) for x,y in zip(reference,observed)):
            issues.append('Reported residuals disagree with the returned coordinates')
        for values in [observed,reference]:
            satisfied = all(abs(value)<=args['tolerance'] for value in values)
            if satisfied is not expected['converged'] or satisfied is not output['converged']:
                issues.append('Convergence disagrees with the requested tolerance or the mathematical expectation')
                break
    except (KeyError,TypeError,IndexError,ValueError,ArithmeticError) as failure:
        issues.append('Malformed constraint output: '+str(failure))
    return issues


if __name__ == '__main__':
    references = json.loads(FIXTURE.read_text())['cases']
    if not all(c['expected'].get('coverageIDs') and c['expected'].get('basis') for c in references):
        raise ValueError('A planar case lacks its requirement or mathematical basis')
    raise SystemExit(main(fixture_path=FIXTURE, check_case=check, entry_point=Path(__file__), scope=__doc__,
        default_output=ROOT / 'artifacts/planar-geometry/ReferenceResults.json'))
