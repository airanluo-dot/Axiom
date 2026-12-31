#!/usr/bin/env python3
"""Generate the fixed spatial references using elementary identities and Python's standard library."""
from decimal import Decimal, localcontext
from fractions import Fraction
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUTPUT = ROOT / 'Docs/ValidationCases/SpatialEntities.json'


def exact(value):
    return {'exact': str(Fraction(value))}


def radical(square, sign=1):
    q = Fraction(square)
    with localcontext() as ctx:
        ctx.prec = 180
        first = sign * (Decimal(q.numerator) / Decimal(q.denominator)).sqrt()
        ctx.prec = 260
        second = sign * (Decimal(q.numerator) / Decimal(q.denominator)).sqrt()
        if float(first) != float(second):
            raise ValueError('Independent square-root precision mismatch')
    return {'numeric': str(first), 'scalarType': 'real', 'maxULPs': 0}


def point(*coords):
    return {'point': [v if isinstance(v,dict) else exact(v) for v in coords]}


def exact_result(value):
    if 'point' in value or 'list' in value:
        return all(exact_result(c) for c in value.get('point', value.get('list')))
    return 'exact' in value


def main():
    cases = []

    def add(name, ids, operation, arguments, expected):
        cases.append({'id': name, 'coverageIDs': [f'PLOT3-{i:03d}' for i in ids],
                      'request': {'operation': operation, 'arguments': arguments}, 'expected': expected})

    def evaluate(name, ids, expression, value, degrees=False):
        args = {'expression': expression}
        if degrees:
            args['angleMode'] = 'degrees'
        add(name, ids, 'evaluate', args, {'kind':'evaluation', 'value':value, 'exact':exact_result(value)})

    evaluate('anchored-start',[6,18],'vector((1/3,2,3),(4,5,6)).start',point('1/3',2,3))
    evaluate('anchored-end',[6,19],'vector((1/3,2,3),(4,5,6)).end',point(4,5,6))
    evaluate('displacement',[6,18,19],'vector((1/3,2,3),(4,5,6)).displacement',point('11/3',3,3))
    evaluate('rebase-start',[6,18],'vector(vector((1/3,2,3),(4,5,6))).start',point(0,0,0))
    evaluate('new-anchor-end',[6,19],'vector((7,8,9),vector((1,2,3),(4,5,6))).end',point(10,11,12))
    evaluate('translated-dot',[6,18,19],'translate(vector((1,2,3),(4,6,8)),(7,8,9)).dot(vector(1,2,3))',exact(26))
    evaluate('anchored-dot',[6],'vector((1,2,3),(4,6,8)).dot(vector((-4,-5,-6),(-3,-3,-3)))',exact(26))
    evaluate('list-dot',[6],'vector(1,0,0).dot([vector(2,3,4),vector(-1,0,1)])',{'list':[exact(2),exact(-1)]})
    evaluate('free-dot',[6],'dot(vector(1,2,3),vector(4,-5,6))',exact(12))
    evaluate('oriented-cross',[6,19],'cross(vector(1,2,3),vector(4,5,6)).end',point(-3,6,-3))
    evaluate('rational-unit',[6],'normalize(vector(2,3,6)).end',point('2/7','3/7','6/7'))
    for name, v in [('unit','1'), ('huge-unit','1e400'), ('tiny-unit','1e-400')]:
        evaluate(name,[6],f'normalize(vector({v},{v},0)).end',point(radical('1/2'),radical('1/2'),radical(0)))
    evaluate('unit-three',[6],'normalize((1,2,3))',point(radical('1/14'),radical('4/14'),radical('9/14')))
    evaluate('segment-exact-length',[13,16],'segment((1,2,3),(3,5,9)).length',exact(7))
    evaluate('distance-rational',[16],'distance((0,0,0),(2/7,3/7,6/7))',exact(1))
    evaluate('distance-irrational',[16],'distance((1,1,1),(2,2,2))',radical(3))
    evaluate('distance-large',[16],'distance((0,0,0),(1e300,1e300,0))',radical('2e600'))
    evaluate('distance-tiny',[16],'distance((0,0,0),(1e-300,1e-300,0))',radical('2e-600'))
    evaluate('segment-midpoint',[13,17],'midpoint(segment((1/3,2,3),(1,0,0)))',point('2/3',1,'3/2'))
    evaluate('point-midpoint',[17],'midpoint((1e400,2/3,0),(-1e400,0,3/7))',point(0,'1/3','3/14'))
    evaluate('triangle-area',[14],'triangle((0,0,0),(1,0,1),(0,1,1)).area',radical('3/4'))
    evaluate('triangle-perimeter',[14],'triangle((0,0,0),(1,0,1),(0,1,1)).perimeter',radical(18))
    evaluate('triangle-exact-perimeter',[14],'triangle((0,0,0),(3,0,0),(0,0,4)).perimeter',exact(12))
    evaluate('triangle-winding',[14],'triangle((0,0,0),(1,0,0),(0,1,0)).vertices',
             {'list':[point(0,0,0),point(1,0,0),point(0,1,0)]})
    evaluate('sphere-radius',[15],'sphere((1,2,3),2/7).radius',exact('2/7'))
    evaluate('sphere-negative-scale',[15],'dilate(sphere((1,2,3),2/7),(0,0,0),-5).radius',exact('10/7'))
    evaluate('sphere-center',[15],'sphere((1,2,3),2/7).center',point(1,2,3))
    for name, expr, result, ids in [
        ('half-turn','rotate3d((1,0,0),vector(1,1,0),180)',point(0,1,0),[6]),
        ('half-turn-huge','rotate3d((1e300,0,0),vector(1,1,0),180)',point(0,'1e300',0),[6]),
        ('fixed-on-axis','rotate3d((1,1,0),vector(1,1,0),90)',point(1,1,0),[6]),
        ('quarter-irrational','rotate3d((0,0,1),vector(1,1,0),90)',point(radical('1/2'),radical('1/2',-1),0),[6]),
        ('full-turn','rotate3d((1/3,2/7,1),vector(1,1,0),360)',point('1/3','2/7',1),[6]),
        ('cyclic','rotate3d((1,0,0),vector(1,1,1),120)',point(0,1,0),[6]),
        ('reverse-cyclic','rotate3d((1,0,0),vector(1,1,1),-120)',point(0,0,1),[6]),
        ('segment-axis','rotate3d((2,2,3),segment((1,2,3),(2,3,4)),120)',point(1,3,3),[6,13]),
        ('rotated-start','rotate3d(vector((1,2,3),(3,4,5)),vector(1,1,0),180).start',point(2,1,-3),[6,18]),
        ('rotated-end','rotate3d(vector((1,2,3),(3,4,5)),vector(1,1,0),180).end',point(4,3,-5),[6,19]),
        ('rotated-sphere-center','rotate3d(sphere((1,2,3),1/7),vector(1,1,0),180).center',point(2,1,-3),[6,15]),
    ]:
        evaluate(name,ids,expr,result,degrees=True)
    for name,ids,expr,code in [
        ('preserve-free-vector-domain',[6],'dot(vector((1,2,3),(4,5,6)),vector(1,0,0))','domain_error'),
        ('zero-direction',[6],'normalize(vector(0,0,0))','domain_error'),
        ('invalid-dot-dimension',[6],'vector(1,2,3).dot(vector(1,2))','dimension_mismatch'),
        ('invalid-dot-kind',[6],'vector(1,2,3).dot((1,2,3))','domain_error'),
        ('zero-axis',[6],'rotate3d((1,0,0),vector(0,0,0),0)','domain_error'),
        ('mixed-distance',[16],'distance((1,2),(3,4,5))','dimension_mismatch'),
        ('mixed-midpoint',[17],'midpoint((1,2),(3,4,5))','dimension_mismatch'),
        ('mixed-segment',[13],'segment((1,2,3),(4,5))','dimension_mismatch'),
        ('mixed-triangle',[14],'triangle((0,0),(1,2,3),(1,1,1))','dimension_mismatch'),
        ('negative-radius',[15],'sphere((1,2,3),-1e-400)','domain_error'),
        ('nonuniform-sphere',[15],'matrix([[1,0,0],[0,2,0],[0,0,1]])*sphere((1,2,3),1)','unsupported_operation'),
    ]:
        add(name,ids,'evaluate',{'expression':expr},{'kind':'error','code':code})
    for name,ids,entity,vertices,radius in [
        ('shaft',[6,18,19],'vector',[[1,2,3],[4,5,6]],None),
        ('zero-vector',[6,18,19],'vector',[[1,2,3],[1,2,3]],None),
        ('endpoints',[13],'segment',[['1/3',2,3],[1,0,0]],None),
        ('zero-segment',[13],'segment',[[1,2,3],[1,2,3]],None),
        ('face',[14],'triangle',[[0,0,0],[1,0,1],[0,1,1]],None),
        ('flat',[14],'triangle',[[0,0,0],[1,1,1],[2,2,2]],None),
        ('regular-sphere',[15],'sphere',[[1,2,3]],'2'),
        ('large-sphere',[15],'sphere',[[1,2,3]],'1e300'),
        ('singleton-sphere',[15],'sphere',[[1,2,3]],'0'),
    ]:
        parameters = ['('+','.join(map(str,p))+')' for p in vertices]
        if radius is not None:
            parameters.append(radius)
        args = {'expression':entity+'('+','.join(parameters)+')',
                'options':{'sphereResolution':8,'arrowheadWidthRatio':0.5,'arrowheadLength':0.5}}
        target = {'kind':'primitive','entity':entity,'points':vertices,'radius':radius}
        add('primitive-'+name,ids,'plot.primitives',dict(args,dimension=3),target)
        if name in ['shaft','face','regular-sphere','endpoints']:
            add('plot3d-'+name,ids,'plot3d',args,target)
    bounds = {'xMin':-2,'xMax':2,'yMin':-2,'yMax':2,'zMin':-2,'zMax':2}
    for name,row,source,axis,value,target in [
        ('sphere',10,'rho=1','z',0,'circle'), ('unicode',10,'ρ=1','x',0,'circle'),
        ('cylinder',11,'r=1','z',1.75,'circle'), ('inclination',10,'ϕ=45','z',1,'circle'),
        ('latex-phi',10,r'\varphi=45','z',1,'circle'), ('horizontal',10,'φ=90','x',1,'horizontal'),
        ('vertical',11,'r=1','x',0,'vertical-pair'), ('free-function',10,'f(1)=0','y',0,'circle')
    ]:
        args={'expression':source,'kind':'section','resolution':8,'axis':axis,'value':value,
              'bounds':bounds,'angleMode':'degrees'}
        if name=='free-function':
            args['functions']=[{'name':'f','parameters':['a'],'expression':'rho-a'}]
        add('section-'+name,[row],'plot3d',args,{'kind':'section','locus':target,'maxResidual':1e-6})
    for name,row,expr,locus in [
        ('sphere',10,'ρ=1','sphere'),('cylinder',11,'r=1','cylinder'),
        ('azimuth',11,'θ=0','azimuth'),('inclination',10,'phi=pi/2','horizontal'),
        ('alternate-phi',10,'ϕ=pi/2','horizontal'),('latex-phi',10,r'\varphi=pi/2','horizontal')
    ]:
        add('mesh-'+name,[row],'plot3d',{'expression':expr,'bounds':bounds,'resolution':4,'kind':'implicit'},
            {'kind':'mesh','locus':locus,'maxResidual':1e-6})
    grid={'xMin':-0.5,'xMax':3.5,'yMin':-0.5,'yMax':3.5,'zMin':-0.5,'zMax':3.5}
    for name,row,expr in [('cylindrical',11,'r'),('spherical',10,'rho')]:
        for op in ['<','<=','>','>=']:
            args={'kind':'region','bounds':grid,'resolution':4,'expression':expr+op+'1'}
            add('region-'+name+'-'+op,[row],'plot3d',args,
                {'kind':'region','field':expr,'op':op,'strict':len(op)==1})
    for name,row,expr,field,strict in [
        ('phi-open',10,'φ<90','positive-z',True),('phi-closed',10,'phi<=90','not-origin',False),
        ('alternate-phi',10,'ϕ<=90','not-origin',False),('tex-phi',10,r'\varphi<90','positive-z',True),
        ('theta-open',11,'theta<0','empty',True),('theta-closed',11,'θ<=0','positive-x',False),
        ('lazy-azimuth',11,'if(r=0,0,theta)<=0','axis-inclusive',False),
        ('lazy-inclination',10,'if(rho=0,0,phi)<=90','all',False),
    ]:
        args={'kind':'region','bounds':grid,'resolution':4,'expression':expr,'angleMode':'degrees'}
        if name.startswith('lazy'):
            args['variables']={'theta':170,'phi':170}
        add('region-'+name,[row],'plot3d',args,{'kind':'region','field':field,'strict':strict})
    for name,source,unit in [('degrees','theta=270','degrees'),('radians','θ=3*pi/2','radians')]:
        add('mesh-azimuth-'+name,[11],'plot3d',{'expression':source,'angleMode':unit,'kind':'implicit',
            'bounds':bounds,'resolution':4},{'kind':'mesh','locus':'negative-y','maxResidual':1e-12})
    for name,source,unit,field,strict in [('lower-half','theta>180','degrees','lower-half',True),
                                          ('fourth-quadrant','θ>=3*pi/2','radians','fourth-quadrant',False)]:
        add('region-'+name,[10,11],'plot3d',{'expression':source,'angleMode':unit,'kind':'region',
            'bounds':bounds,'resolution':4},{'kind':'region','field':field,'strict':strict})
    add('section-azimuth-270',[11],'plot3d',{'expression':'θ=270','angleMode':'degrees','kind':'section',
        'axis':'z','value':0,'resolution':4,'bounds':bounds},{'kind':'section','locus':'negative-y','maxResidual':1e-12})
    fixture={'schemaVersion':1,'scope':'Selected 3D geometry, orientation, membership and actual mesh checks through both machine adapters.',
             'coordinateReference':'Exact rational arithmetic and 180/260-digit Decimal square roots. Normalized geometry uses independent Euclidean and orientation identities. Region references classify all 4³ supplied unit-cell centers. Finite meshes use the explicit residual limits in each fixture.',
             'cases':cases}
    OUTPUT.write_text(json.dumps(fixture,ensure_ascii=False,indent=2)+'\n')
    print(len(cases),'spatial reference cases')


if __name__ == '__main__':
    main()
