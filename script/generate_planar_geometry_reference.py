#!/usr/bin/env python3
"""Regenerate independent planar references. Only ordinary input expressions reach the helpers."""
from decimal import Decimal, localcontext
from fractions import Fraction as Q
from pathlib import Path
import json
import math
import sys

ROOT = Path(__file__).resolve().parent.parent
OUTPUT = ROOT / 'Docs/ValidationCases/PlanarGeometry.json'


def exact(q):
    return {'exact': str(Q(q))}


def real(x, ulps=0):
    return {'numeric': str(x), 'maxULPs': ulps, 'scalarType':'real'}


def point(x,y):
    return {'point':[q if isinstance(q,dict) else exact(q) for q in [x,y]]}


def items(*values):
    return {'list':list(values)}


def is_exact(value):
    for key in ['list','point']:
        if key in value:
            return all(is_exact(v) for v in value[key])
    return 'exact' in value


def main():
    cases=[]

    def add(name, ids, expr, target, why, mode='degrees', **extra):
        expected = {'kind':'error','code':target} if isinstance(target,str) else {
            'kind':'evaluation','value':target,'exact':is_exact(target)}
        expected['coverageIDs']=[f'GEO-{i:03d}' for i in ids]
        expected['basis']=why
        cases.append({'id':name,'request':{'operation':'evaluate','arguments':{
            'expression':expr,'angleMode':mode,**extra}},'expected':expected})

    for key,angle,interior,exterior in [
        ('right','angle((1,0),(0,0),(0,1))',(1,1),(-1,1)),
        ('clockwise','angle((1,0),(0,0),(0,-1))',(1,-1),(-1,-1)),
        ('unequal','angle((3,0),(0,0),(0,7))',(1,1),(-1,1)),
        ('reversed','angle((0,1),(0,0),(1,0))',(1,1),(1,-1)),
        ('straight','angle((1,0),(0,0),(-1,0))',(0,1),(-1,0)),
        ('coincident','angle((1,0),(0,0),(2,0))',(1,0),(0,1)),
        ('extreme-magnitudes','angle((1e400,0),(0,0),(0,1e-400))',(1,1),(-1,1)),
        ('obtuse','angle((4,-3),(0,0),(-4,-3))',(0,-1),(-1,0)),
        ('coterminal','coterminal(directedangle((1,0),(0,0),(0,-1)))',(-1,1),(-1,-1))
    ]:
        for external, xy in [(False,interior),(True,exterior)]:
            x,y=xy
            params=',true' if external else ''
            source=f'intersections(anglebisector({angle}{params}),({x},{y}))'
            add(key+('-external' if external else '-internal'),[12],source,items(point(x,y)),
                'Exact incidence on the indicated half-line. The external ray differs by a signed quarter turn.')
    add('negative-halfline',[12], 'intersections(anglebisector(angle((3,0),(0,0),(0,7))),(-1,-1))',items(),
        'The opposite point is on the supporting line but outside the ray.')
    add('translated-halfline',[12], 'intersections((4,3),anglebisector(angle((4,2),(3,2),(3,9))))',items(point(4,3)),
        'The vertex is (3,2) and both positive coordinate offsets are one.')
    for sign, y in [('',1),('-',-1)]:
        add('near-straight-'+str(y),[12],f'glider(anglebisector(angle((1,0),(0,0),(-1,{sign}1e-20))),1)',
            point(real('5e-21',2),real(y)), 'Half-angle expansion gives x = 5e-21 + O(1e-60) with the selected orientation.')
    for key,kind,x,y,answer in [
        ('cw-right','angle',0,-1,90), ('ccw-right','angle',0,1,90),
        ('cw-small','angle',1,-1,135), ('cw-large','angle',-1,-1,45),
        ('signed-right','directedangle',0,-1,270), ('signed-large','directedangle',-1,-1,315),
        ('same-ray','directedangle',2,0,180), ('antipodal','directedangle',-1,0,0)
    ]:
        add('supplement-'+key,[14 if kind=='angle' else 15,29],
            f'supplement({kind}((1,0),(0,0),({x},{y}))).measure',real(answer,2),
            'Supplement in degrees is 180 minus the original unsigned or signed measure.')
    for name, expr, y, coverage in [
        ('cw','directedangle((1,0),(0,0),(0,-1))',-90,[15]),
        ('ccw','directedangle((1,0),(0,0),(0,1))',90,[15]),
        ('unsigned','angle((1,0),(0,0),(0,-1))',90,[14]),
        ('cw-complement','coterminal(directedangle((1,0),(0,0),(0,-1)))',270,[15,28]),
        ('ccw-complement','coterminal(directedangle((1,0),(0,0),(0,1)))',-270,[15,28]),
        ('multi-turn','angleObject((1,0),(0,0),(0,1),true,-3,true)',-990,[15,28]),
        ('multi-turn-supplement','supplement(angleObject((1,0),(0,0),(0,1),true,-3,true))',1170,[15,28,29]),
        ('reflected-straight','reflect(directedangle((1,0),(0,0),(-1,0)),line((0,0),(1,0)))',-180,[15,34])
    ]:
        add(name,coverage,expr+'.measure',real(y,2),'Quarter-turn identities with signed whole turns and reflected orientation.')
    add('radians-unit',[14], 'angle((1,0),(0,0),(0,-1)).radians',real(math.pi/2),
        'A right angle retains its radian interpretation independently of the degree setting.')
    yes={'boolean':True}
    for name,expr,expected,ids in [
        ('parallel','parallel(segment((0,0),(3,4)),(1,2))=line((1,2),(4,6))',yes,[10]),
        ('perpendicular','perpendicular(ray((0,0),(3,4)),(1,2))=line((1,2),(5,-1))',yes,[11]),
        ('perpendicular-bisector','perpendicularbisector((1,2),(3,6))=line((2,4),(4,3))',yes,[8,11]),
        ('parallel-vector','parallel(vector((1,2),(4,6)),(-2,1))=line((-2,1),(1,5))',yes,[10,17]),
        ('midpoint','midpoint(segment((1/3,2),(2/3,4)))',point('1/2',3),[8]),
        ('quarter-circle','rotate(circle((1,0),2),(0,0),90).center',point(0,1),[27,33]),
        ('large-quarter','rotate(circle((1e300,0),2),(0,0),90).center',point(0,'1e300'),[27,33]),
        ('huge-angle','rotate(circle((1,0),2),(0,0),360*10^400+90).center',point(0,1),[27,33]),
        ('noncardinal-radius','rotate(circle((1,0),1/7),(0,0),30).radius',exact('1/7'),[26,33]),
        ('rotation-by-rays','rotate(circle((1,0),2),(0,0),directedangle((1,0),(0,0),(3,4))).center',point('3/5','4/5'),[15,27,33]),
        ('quarter-line','rotate(line((1,0),(1,1)),(0,0),90)=line((0,1),(-1,1))',yes,[33]),
        ('angle-segment','rotate(segment((1,0),(0,1)),(0,0),directedangle((1,0),(0,0),(3,4))).end',point('-4/5','3/5'),[15,33]),
        ('reflected-end','reflect(segment((1,2),(3,4)),line((0,0),(0,1))).end',point(-3,4),[34]),
        ('reflected-center','reflect(circle((1,2),2),line((0,0),(1,1))).center',point(2,1),[27,34]),
        ('translate-vector','translate(vector((1,2),(3,4)),vector((0,0),(2,-1))).end',point(5,3),[17,31,35]),
        ('translate-start','translate(vector((1,2),(3,4)),(0,0),(2,-1)).start',point(3,1),[17,30,35]),
        ('negative-dilation','dilate(circle((1,2),2),(0,0),-3).radius',exact(6),[26,32]),
        ('zero-dilation','dilate(circle((1,2),2),(3,4),0)',point(3,4),[32]),
        ('translated-polygon','(polygon((0,0),(1,0),(0,1))+(3,4)).vertices',items(point(3,4),point(4,4),point(3,5)),[7,22,35]),
        ('translated-ray','intersections((3,4)+ray((0,0),(1,0)),(5,4))',items(point(5,4)),[35]),
        ('scaled-circle','(-2*circle((1,2),1/7)).radius',exact('2/7'),[26,32]),
        ('scaled-center','(circle((1,2),1/7)*(-2)).center',point(-2,-4),[27,32]),
        ('polygon-matrix','(matrix([[1,2],[3,4]])*polygon((0,0),(1,0),(0,1))).vertices',items(point(0,0),point(1,3),point(2,4)),[7,22]),
        ('singular-line-image','matrix([[1,0],[0,0]])*line((2,0),(2,1))',point(2,0),[10,11]),
        ('singular-ray-image','matrix([[0,1],[0,0]])*ray((3,2),(4,2))',point(2,0),[10,11]),
        ('invalid-circle-map','matrix([[1,2],[3,4]])*circle((0,0),1)','unsupported_operation',[26,32]),
        ('invalid-angle','angle((0,0),(0,0),(1,0))','domain_error',[14]),
        ('invalid-parallel','parallel(segment((0,0),(0,0)),(1,1))','domain_error',[10]),
    ]:
        add(name,ids,expr,expected,'Direct rational construction, endpoint substitution, signed permutation or exact affine image of the input vertices.')
    add('adjacent-quarter',[33], 'rotate(circle((1,0),1),(0,0),90+1e-30).center.x',
        real('-1.7453292519943295769236907684886127e-32',1),
        'The first term of −sin(π·10⁻³⁰/180) determines binary64. The absolute cubic remainder is below 1e-95.')
    measurement_cases(add)
    constraint_cases(cases)
    output={'schemaVersion':1,'scope':'Planar constructions, orientation, measurements, transformations, incidence and independently reconstructed constraint residuals. All expected values are held outside the requests.',
            'cases':cases}
    OUTPUT.write_text(json.dumps(output,ensure_ascii=False,indent=2)+'\n')
    print(len(cases),'fixed planar geometry cases')


def measurement_cases(add):
    # Python Decimal square roots and the Machin identity are independent
    # of the linked native libraries. No product output is used to set a target.
    with localcontext() as ctx:
        ctx.prec = 100
        def atan_inverse(n):
            x = Decimal(1) / n
            term, result = x, Decimal(0)
            for i in range(90):
                result += term / (2*i+1)
                term *= -x*x
            return result
        pi = 16*atan_inverse(5) - 4*atan_inverse(239)
        root2 = Decimal(2).sqrt()
        invroot2 = 1 / root2
        for name, source, target, ids in [
            ('segment-length', 'length(segment((1,2),(4,6)))', exact(5), [18]),
            ('zero-length', 'segment((4,6),(4,6)).length', exact(0), [18]),
            ('vector-length', 'vector((1,2),(4,6)).length', exact(5), [17,18]),
            ('rational-length', 'length(vector((1/3,2/5),(4/3,2/5)))', exact(1), [17,18]),
            ('anchored-start', 'vector((1/3,2/5),(4/3,2/5)).start', point('1/3','2/5'), [17,30]),
            ('anchored-end', 'vector((1/3,2/5),(4/3,2/5)).end', point('4/3','2/5'), [17,31]),
            ('point-distance', 'distance((1,2),(4,6))', exact(5), [19]),
            ('distance-reversed', 'distance((4,6),(1,2))', exact(5), [19]),
            ('distance-tiny', 'distance((1,2),(1+1e-400,2))', exact('1e-400'), [19]),
            ('distance-translated', 'distance((1e400,1e400),(1e400+1,1e400-1))', real(root2), [19]),
            ('distance-scaled', 'distance((0,0),(1e308,1e308))', real(root2*Decimal('1e308')), [19]),
            ('distance-dimension', 'distance((0,0),(0,0,1))', 'dimension_mismatch', [19]),
            ('midpoint-cancellation', 'midpoint((-1e400,2),(1e400,6))', point(0,4), [8]),
            ('midpoint-real', 'midpoint((a,2),(a,6))', point(real(1e308),4), [8]),
        ]:
            variables = {'variables':{'a':1e308}} if name == 'midpoint-real' else {}
            add(name,ids,source,target,'Endpoint substitution, exact differences and the Euclidean norm. A point pair must have equal dimensions.',**variables)
        for name,source,value,ids in [
            ('area-tiny','circle((0,0),1e-162).area',pi*Decimal('1e-324'),[20]),
            ('area-ellipse-tiny','ellipse((0,0),1e-162,1e-162).area',pi*Decimal('1e-324'),[20]),
            ('area-ellipse-mixed','ellipse((0,0),1e400,1e-400).area',pi,[20]),
            ('area-circle-rational','circle((1/3,1/7),1/7).area',pi/49,[20,26]),
            ('area-zero','circle((1,2),0).area',0,[20]),
            ('perimeter-tiny','circle((0,0),1e-324).perimeter',2*pi*Decimal('1e-324'),[18,21]),
            ('perimeter-rational','circle((1/3,1/7),1/7).perimeter',2*pi/7,[18,21]),
            ('length-circumference','circle((1,2),3).length',6*pi,[18,21]),
        ]:
            add(name,ids,source,real(value),'Area = πab and circumference = 2πr. Evaluate at 100 decimal digits before rounding the final result.')
        for name,source,coverage in [
            ('area-underflow','circle((0,0),1e-163).area',[20]),
            ('area-overflow','circle((0,0),1e155).area',[20]),
            ('circumference-underflow','circle((0,0),1e-325).perimeter',[18,21]),
            ('circumference-overflow','circle((0,0),1e308).length',[18,21]),
            ('perimeter-underflow','polygon((0,0),(1e-325,1e-325),(2e-325,0)).perimeter',[21]),
            ('perimeter-overflow','polygon((0,0),(1e308,1e308),(1e308,0)).perimeter',[21]),
        ]:
            add(name,coverage,source,'resource_limit','The positive irrational final value cannot be represented as a finite nonzero binary64 value.')
        for name,source,target in [
            ('perimeter-two','polygon((0,0),(1e308,1e308)).perimeter',real(root2*Decimal('1e308'))),
            ('perimeter-two-exact','polygon((1,2),(4,6)).perimeter',exact(5)),
            ('perimeter-three','polygon((0,0),(1,1),(-1,1)).perimeter',real(2+2*root2)),
            ('perimeter-three-sharp','polygon((0,0),(1,1),(2,0)).perimeter',real(2+2*root2)),
            ('perimeter-deep','polygon((0,0),(1e-324,1e-324),(2e-324,0),(1e-324,-1e-324)).perimeter',real(4*root2*Decimal('1e-324'))),
            ('perimeter-diamond','polygon((0,0),(1,1),(2,0),(1,-1)).perimeter',real(4*root2)),
            ('perimeter-exact','polygon((0,0),(1/3,0),(1/3,1/7),(0,1/7)).perimeter',exact('20/21')),
        ]:
            add(name,[7,18,21],source,target,'Two vertices define one segment. For three or more vertices include the last-to-first edge and round the full sum once.')
        for name,side in [('tiny','5e-324'),('huge','1.5e308'),('outside','1e400'),('microscopic','1e-400')]:
            add('ray-direction-'+name,[16,18],f'glider(rayDirection((0,0),({side},{side})),1)',
                point(real(invroot2),real(invroot2)), 'The normalized diagonal is (1/√2,1/√2) independently of the positive direction scale.')
        add('ray-distance',[16,18],'glider(rayDirection((1,2),(3e400,-4e400)),5)',point(4,-2),
            'A rational direction with proportions 3:−4 gives a displacement of (3,−4) after five units.')
        add('ray-origin',[16,18],'glider(rayDirection((1,2),(1e400,-1e400)),0)',point(1,2),
            'An arc length of zero returns the exact initial point.')
        add('ray-negative',[16],'glider(rayDirection((1,2),(3,4)),-1)','domain_error',
            'A ray cannot take a negative arc length.')
        for name,sign,kind in [('positive',1,'angle'),('unsigned',-1,'angle'),('negative',-1,'directedangle')]:
            source=f'{kind}((1,0),(0,0),(1,{sign}e-325)).measure'
            target=Decimal('1e-325')*180/pi * (sign if kind=='directedangle' else 1)
            add('angle-subnormal-'+name,[14 if kind=='angle' else 15],source,real(target),
                'For x = 10⁻³²⁵ the angular error of the linear term of atan(x) is below 10⁻⁹⁷⁵ radians. Round only in degrees.')
        add('angle-unrepresentable',[14],'angle((1,0),(0,0),(1,1e-400)).radians','resource_limit',
            'The angle is nonzero but cannot round to a positive binary64 radian measure.')
    concave = 'polygon((0,0),(2,0),(2,2),(1,1),(0,2))'
    clockwise = 'polygon((0,2),(1,1),(2,2),(2,0),(0,0))'
    for key,polygon,angles,directed in [
        ('positive',concave,[90,90,45,270,45],[-90,-90,-45,90,-45]),
        ('negative',clockwise,[45,270,45,90,90],[45,-90,45,90,90]),
    ]:
        add('interior-'+key,[7,23],polygon+'.angles',items(*map(real,angles)),
            'The notch has reflex angle 270°. Reversing the vertices reverses their order and preserves interior measures.')
        add('directed-'+key,[7,24],polygon+'.directedangles',items(*map(real,directed)),
            'Each signed angle goes from the previous vertex ray to the next. Reversal changes both sign and ordering.')
    for key,a in [('tiny',1e-200),('large',1e200)]:
        add('polygon-orientation-'+key,[7,23],'polygon((0,0),(a,0),(a,a),(0,a)).angles',items(*map(real,[90]*4)),
            'Uniform positive scaling preserves all right angles even if the area is outside binary64 range.',variables={'a':a})
        add('polygon-directed-'+key,[7,24],'polygon((0,0),(a,0),(a,a),(0,a)).directedangles',items(*map(real,[-90]*4)),
            'The previous-to-next turn is clockwise for every vertex of this CCW square.',variables={'a':a})
    for key,source,target,ids,why in [
        ('property-two-angle','polygon((0,0),(3,4)).angles','domain_error',[7,23],'A segment has no interior angle list.'),
        ('property-collinear-angle','polygon((0,0),(1,0),(2,0)).directedangles','domain_error',[7,24],'A zero-area boundary cannot define the requested polygon angle list.'),
        ('crossed-polygon-angle','polygon((0,0),(2,2),(0,2),(2,0)).angles','domain_error',[7,23],'A self-crossing boundary has no simple interior.'),
        ('crossed-polygon-area','polygon((0,0),(2,2),(0,2),(2,0)).area','domain_error',[7,20],'The self-crossing boundary is rejected by simple area.'),
        ('crossed-oriented-area','signedarea(polygon((0,0),(2,2),(0,2),(2,0)))',exact(0),[7,20],'The two oppositely oriented triangular lobes cancel in the ordered boundary sum.'),
        ('positive-area',concave+'.area',exact(3),[7,20],'A square of area four loses a triangular notch of area one.'),
        ('negative-area',clockwise+'.signedarea',exact(-3),[7,20],'The clockwise signed sum negates the area of three.'),
        ('translated-area','polygon((1e400,1e400),(1e400+3,1e400),(1e400,1e400+4)).area',exact(6),[7,20],'Translation preserves the area of a right triangle with legs three and four.'),
        ('segment-single','length(polygon((1,2),(4,6)).segments)',exact(1),[7,25],'A two-point polygon has exactly one edge.'),
        ('segment-first',concave+'.segments[1].start',point(0,0),[25],'The first edge begins at the first vertex.'),
        ('segment-mid',concave+'.segments[3].end',point(1,1),[25],'The third edge terminates at the concave vertex.'),
        ('segment-last',concave+'.segments[5].end',point(0,0),[25],'The last edge returns to the first vertex.'),
        ('segment-count','length('+clockwise+'.segments)',exact(5),[25],'Reversal preserves all five edge records.'),
    ]:
        add(key,ids,source,target,why)


def constraint_cases(cases):
    def node(name,kind,params):
        return {'id':name,'label':name,'construction':{kind:params}}

    def pt(name,x,y):
        return node(name,'freePoint',{'_0':{'x':x,'y':y}})

    def fixed(name,x,y):
        return {'fixedPoint':{'point':name,'position':{'x':x,'y':y}}}

    def add(name,nodes,rules,why,tolerance=1e-8,steps=25,success=True,stationary=False):
        args={'op':'constraints','geometry':{'nodes':nodes,'constraints':rules},'iterations':steps,'tolerance':tolerance}
        expected={'kind':'constraints','coverageIDs':['GEO-036'],'basis':why,
                  'converged':success,'stationary':stationary}
        cases.append({'id':'constraint-'+name,'request':{'operation':'geometry','arguments':args},'expected':expected})

    for key,start,target,tolerance in [
        ('large-coordinate',1e200,0,1e-8),('tiny-coordinate',1e-200,0,1e-215),
        ('large-target',1e200,1.5e200,1e188),('same-scale-error',1e-209,2e-209,1e-224),
        ('normal-coordinate',2,3,1e-12),('max-coordinate',sys.float_info.max,1e308,1e294),
    ]:
        add(key,[pt('A',start,0)],[fixed('A',target,0)],
            'A single fixed point has a unique solution, independently of scale. Check actual final x and y against the requested absolute tolerance.',tolerance)
    for key,t,y,theta,tolerance in [
        ('tiny-angle',1e-200,1e-200,math.pi/4,1e-12),
        ('huge-angle',1e200,1e200,math.pi/4,1e-12),
        ('different-angle',1e200,2e200,math.atan2(2,1),1e-18),
        ('cw-negative',1,-1,-math.pi/4,1e-18),
        ('cw-negative-tiny',1e-200,-1e-200,-math.pi/4,1e-18),
        ('cw-coterminal',1,-1,7*math.pi/4,1e-18),
    ]:
        nodes=[pt('A',t,0),pt('O',0,0),pt('B',t,y)]
        constraints=[{'angle':{'first':'A','vertex':'O','second':'B','radians':theta}}]
        add(key,nodes,constraints,'The initial rays already meet the signed angular constraint modulo one turn. No movement or iteration is appropriate.',
            tolerance,1,stationary=True)
    add('simultaneous',[pt('A',0,0),pt('B',3,1)],
        [fixed('A',0,0),{'horizontal':{'_0':'A','_1':'B'}},{'distance':{'first':'A','second':'B','value':2}}],
        'A fixed origin, horizontal alignment and radius two hold simultaneously. Reconstruct all residuals from the returned points.')
    add('inconsistent',[pt('A',0,0)],[fixed('A',0,0),fixed('A',1,0)],
        'A single point cannot have two distinct fixed positions. Nonconvergence is required.',success=False)
    add('iteration-budget',[pt('A',1e200,0)],[fixed('A',0,0)],
        'One damped step from a large offset does not certify an absolute error below 1e-8.',steps=1,success=False)
    add('empty',[pt('A',3,4)],[],'An unconstrained document stays unchanged.',stationary=True)
    common=[pt('O',0,0),pt('X',3,0),pt('Y',0,4),pt('U',0,3),pt('V',3,3),pt('P',0,0)]
    geometry=[
        node('l','line',{'through':'O','and':'X'}),
        node('m','line',{'through':'O','and':'Y'}),
        node('n','line',{'through':'U','and':'V'}),
        node('c','circleRadius',{'center':'O','radius':3})
    ]
    constraints=[
        {'parallel':{'_0':'l','_1':'n'}}, {'perpendicular':{'_0':'l','_1':'m'}},
        {'vertical':{'_0':'O','_1':'Y'}}, {'pointOnLine':{'point':'X','line':'l'}},
        {'pointOnCircle':{'point':'U','circle':'c'}}, {'coincident':{'_0':'O','_1':'P'}},
        {'equalLength':{'firstStart':'O','firstEnd':'X','secondStart':'U','secondEnd':'V'}}
    ]
    add('incidence',geometry+common,constraints,
        'Parallel, orthogonal, vertical, line, circle, coincidence and equal-length relations are exact in this axis-aligned construction.',
        tolerance=1e-15,stationary=True)


if __name__ == '__main__':
    main()
