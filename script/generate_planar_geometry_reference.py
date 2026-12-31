#!/usr/bin/env python3
"""Regenerate independent planar references. Only ordinary input expressions reach the helpers."""
from fractions import Fraction as Q
from pathlib import Path
import json
import math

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
    output={'schemaVersion':1,'scope':'Exact planar constructions, orientation, original-domain diagnostics, typed transformations and incidence. All expected values are held outside the original requests.',
            'cases':cases}
    OUTPUT.write_text(json.dumps(output,ensure_ascii=False,indent=2)+'\n')
    print(len(cases),'fixed planar geometry cases')


if __name__ == '__main__':
    main()
