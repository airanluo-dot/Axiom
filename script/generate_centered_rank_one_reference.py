#!/usr/bin/env python3
"""Generate exact and independently rounded line-pair/circle references."""
from decimal import Decimal as D, localcontext
from fractions import Fraction
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUTPUT = ROOT / 'Docs/ValidationCases/CenteredRankOne.json'


def signs(value):
    if value == 0:
        return [D(0)]
    return [-value.sqrt(), value.sqrt()]


def solve_lines(k, *, a=1, b=1, center=(0, 0), radius_squared=1, digits):
    # Substitute y = (t-ax)/b into x²+y²=r² for each t = ±sqrt(k).
    # This is independent of the product's orthogonal-coordinate reduction.
    with localcontext() as ctx:
        ctx.prec = digits
        a, b, k, r = map(D, [a, b, k, radius_squared])
        norm = a*a + b*b
        if k < 0 or k > norm*r:
            return []
        points = []
        for t in signs(k):
            if b == 0:
                points.extend((t/a, y) for y in signs(r-k/(a*a)))
            else:
                for delta in signs(4*b*b*(norm*r-k)):
                    x = (2*a*t + delta) / (2*norm)
                    y = (t-a*x)/b
                    points.append((x, y))
        for x, y in points:
            if abs(x*x+y*y-r) > D(10)**(8-digits) or abs((a*x+b*y)**2-k) > D(10)**(8-digits):
                raise ValueError('Original line-pair or circle incidence check failed')
        return sorted((center[0]+x, center[1]+y) for x, y in points)


def coordinates(k, **kwargs):
    first = solve_lines(k, **kwargs, digits=160)
    second = solve_lines(k, **kwargs, digits=240)
    if [(float(x), float(y)) for x, y in first] != [(float(x), float(y)) for x, y in second]:
        raise ValueError('Independent projection disagreement')
    return first


def real(value):
    return {'numeric': str(value), 'maxULPs': 0, 'scalarType': 'real'}


def exact(value):
    return {'exact': str(Fraction(value))}


def points(values, *, scalar=real):
    result = [{'point': [scalar(x), scalar(y)]} for x, y in values]
    return {'kind': 'evaluation', 'value': {'list': result},
            'exact': all('exact' in item for point in result for item in point['point'])}


def main():
    cases = []
    unit = 'circle((0,0),1)'
    narrow = 'conic(1,2,1,0,0,-2e-20)'
    translated = 'circle((2,-3),5)'
    oblique = 'conic(9,24,16,36,48,34)'
    first_quarter = 'arcCenter((0,0),(1,0),(0,1),true)'

    def add(name, first, second, expected, reference):
        cases.append({'id': name, 'request': {'operation': 'evaluate', 'arguments':
                      {'expression': f'intersections({first},{second})'}},
                      'expected': expected, 'analyticReference': reference})

    near = coordinates('2e-20')
    near_text = 'Intersect the two distinct lines x+y=±sqrt(2e-20) with the unit circle. Four different points remain representable.'
    for name, conic in [
        ('original-close-secants', narrow),
        ('negative-scale', 'conic(-1,-2,-1,0,0,2e-20)'),
        ('large-scale', 'conic(1e300,2e300,1e300,0,0,-2e280)'),
        ('small-negative-scale', 'conic(-1e-300,-2e-300,-1e-300,0,0,2e-320)'),
        ('rational-scale', 'conic(1/3,2/3,1/3,0,0,-2e-20/3)'),
    ]:
        add(name, unit, conic, points(near), near_text)
    add('reversed-input', narrow, unit, points(near), near_text)
    add('circle-as-conic', 'conic(-3,0,-3,0,0,3)', narrow, points(near), near_text)
    for k in ['2e-16', '2e-18', '2e-8', '1e-20', '0.2', '1.99999999999999999998', '2', '0', '-2e-20', '2.00000000000000000002']:
        add('line-square-' + k, unit, f'conic(1,2,1,0,0,-({k}))', points(coordinates(k)),
            'Solve (x+y)²=' + k + ' by the signed line equations. A negative square or a distance beyond the radius gives no points. Tangencies and repeated lines contribute no duplicates.')
    cardinal = [(-1,0),(0,-1),(0,1),(1,0)]
    add('exact-cardinal', unit, 'conic(1,2,1,0,0,-1)', points(cardinal, scalar=exact),
        'Subtracting the circle gives 2xy=0. All four cardinal points are rational.')
    with localcontext() as ctx:
        ctx.prec = 160
        h = D(2).sqrt()
        add('shared-radicals-cancel-on-axis', 'conic(1,0,1,0,0,-2)', 'conic(1,2,1,0,0,-2)',
            points([(-h,0),(0,-h),(0,h),(h,0)], scalar=lambda x: exact(x) if x == 0 else real(x)),
            'Subtract to get xy=0 on x²+y²=2. Exact zeros must stay rational.')
    for a,b in [(1,0),(0,1)]:
        add('axial-direction-' + str(a), 'circle((0,0),3)', f'conic({a},0,{b},0,0,-2)',
            points(coordinates(2, a=a, b=b, radius_squared=9)), 'One coordinate has square 2, the other has square 7.')
    shifted = coordinates(2, a=3, b=4, center=(2,-3), radius_squared=25)
    text = 'The translated lines 3(x−2)+4(y+3)=±sqrt(2) meet the radius-five circle in four points.'
    add('oblique-translation', translated, oblique, points(shifted), text)
    add('oblique-reverse', oblique, translated, points(shifted), text)
    add('negative-cross-term', translated, 'conic(9,-24,16,-108,144,322)',
        points(coordinates(2, a=3, b=-4, center=(2,-3), radius_squared=25)),
        'Change the sign of the y term to reflect both lines across y=−3.')
    add('oblique-exact-tangency', translated, 'conic(9,24,16,36,48,-589)',
        points([(-1,-7),(5,1)], scalar=exact),
        'Distance 25/5 equals the circle radius. The tangent points are (2,−3)±(3,4).')
    add('translated-arc', 'translate(arcCenter((0,0),(5,0),(-5,0),true),(2,-3))', oblique,
        points([p for p in shifted if p[1] > -3]), 'The translated upper semicircle keeps y ≥ −3.')
    add('first-quadrant', first_quarter, narrow, points([]), 'The first quadrant has x+y ≥ 1.')
    add('endpoints', first_quarter, 'conic(1,2,1,0,0,-1)', points([(0,1),(1,0)], scalar=exact),
        'The first quarter includes both cardinal endpoints.')
    for name, arc, keep in [
        ('positive-semicircle','arcCenter((0,0),(1,0),(-1,0),true)',near[:2]),
        ('negative-semicircle','arcCenter((0,0),(1,0),(-1,0),false)',near[2:]),
        ('reverse-boundaries','arcCenter((0,0),(-1,0),(1,0),false)',near[:2]),
        ('through-upper','arc((1,0),(0,1),(-1,0))',near[:2]),
        ('radians-positive','arcRadians((0,0),1,0,3)',near[:2]),
        ('radians-negative','arcRadians((0,0),1,0,-3)',near[2:]),
        ('full-positive','arcRadians((0,0),1,0,7)',near),
        ('full-negative','arcRadians((0,0),1,0,-7)',near),
        ('reflected-upper','reflect(arcCenter((0,0),(1,0),(-1,0),true),lineCoefficients(0,1,0))',near[2:]),
    ]:
        add(name, narrow, arc, points(keep),
            'The four near points lie in pairs near 3π/4 and −π/4. Apply the indicated signed arc sweep from the positive x axis, with reflected or reversed endpoint directions as specified.')
    collapsed = 'conic(1,2,1,0,0,-2e-40)'
    add('collision', unit, collapsed,
        {'kind':'error','code':'operation_error','messageContains':['Distinct intersections','coordinate representation']},
        'Distinct mathematical intersections closer than one binary64 rounding cell must not be silently merged.')
    left = 'arcCenter((0,0),(-1,1),(-1,-1),true)'
    single = 'arcCenter((0,0),(-1,1),(-1,1),true)'
    left_points = coordinates('2e-40',radius_squared=2)
    add('select-before-projection', left, collapsed, points([left_points[0]]),
        'The left arc subtends [3π/4,5π/4]. Exactly the point with x < −1 is included. Its rounded coordinates are (−1,1).')
    add('rounded-non-endpoint', single, collapsed, points([]),
        'The exact singleton (−1,1) has x+y=0 and belongs to neither displaced line.')
    add('singleton-actual-endpoint', single, 'conic(1,2,1,0,0,0)', points([(-1,1)],scalar=exact),
        'The line x+y=0 contains the singleton (−1,1) exactly.')
    add('off-center-control', unit, 'conic(1,0,0,-1,0,0)', points([(0,-1),(0,1),(1,0)],scalar=exact),
        'The lines x=0 and x=1 are off center. Their actual intersection with the circle has three points.')
    add('unresolved-control', unit, 'conic(5,-6,5,0,0,-8+6e-20)',
        {'kind':'error','code':'non_convergence','messageContains':['coefficient ratios']},
        'The existing non-rank-one rotated ellipse keeps its unresolved higher-degree coordinate diagnostic.')
    for index, tolerance in enumerate([0.1, 1e-14]):
        circle = {'quadratic':dict(zip('abcdef',[1,0,1,0,0,-1]))}
        pair = {'quadratic':dict(zip('abcdef',[1,2,1,0,0,-2e-20]))}
        raw = coordinates(D.from_float(2e-20))
        first, second = (circle,pair) if index == 0 else (pair,circle)
        cases.append({'id':'direct-conic-'+str(index),'request':{'operation':'geometry','arguments':{
            'op':'conicIntersections','first':first,'second':second,'tolerance':tolerance}},
            'expected':{'kind':'conic-result','points':[{'x':float(x),'y':float(y)} for x,y in raw],
                        'maxULPs':0,'tolerance':tolerance,'maximumResidual':1e-14},
            'analyticReference':'Line substitution with the exact binary64 constant. Tolerance cannot combine the two nearby intersections on each side.'})
    data = {'schemaVersion':1, 'reference':'Independent substitution of each signed line into the circle at 160 and 240 decimal digits. Exact rational expectations use Fraction. No expected values enter the requests.',
            'cases':cases}
    OUTPUT.write_text(json.dumps(data,ensure_ascii=False,indent=2)+'\n')
    print(len(cases),'fixed cases')


if __name__ == '__main__':
    main()
