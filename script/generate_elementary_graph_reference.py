#!/usr/bin/env python3
"""Independent affine graph oracles. Use mpmath only when regenerating the fixed fixture."""
from pathlib import Path
from fractions import Fraction as Q
import json
import math
import mpmath as mp

NEG,POS='negativeInfinity','positiveInfinity'
ZERO,MIN,MAX='zero','localMinimum','localMaximum'
rows=[]


def hx(x):
    return float(x).hex() if x else (0.).hex()


def add(label,source,method,*,bounds=(-3,3),unit='radians',points=(),vertical=(),horizontal=(),zeros=True):
    result={'basis':method,'points':sorted([[hx(x),hx(y),kind,stationary] for x,y,kind,stationary in points]),
        'vertical':sorted([[hx(x),left,right,order] for x,left,right,order in vertical]),
        'horizontal':sorted([[direction,hx(y)] for direction,y in horizontal]),'enumerateZeros':zeros}
    rows.append({'id':label, 'request':{'operation':'analyze','arguments':{'expression':source,'angleMode':unit,
        'lower':bounds[0], 'upper':bounds[1]}},'expected':result})


def circular(name,a,b,unit,bounds,digits):
    with mp.workdps(digits):
        quarter=mp.pi/2 if unit=='radians' else mp.mpf(90)
        def scaled(x):return mp.mpf(x[0])/x[1]
        slope,offset=scaled(a),scaled(b)
        points=[]
        poles=[]
        left,right=map(mp.mpf,bounds)
        for k in range(-32,33):
            x=(k*quarter-offset)/slope
            if not left<=x<=right:continue
            # Values and signs on either side from the independent functions.
            def value(dx):
                u=(x+dx)*slope+offset
                return getattr(mp,name)(u if unit=='radians' else u*mp.pi/180)
            delta=mp.mpf('1e-20')
            l,r=value(-delta),value(delta)
            if min(abs(l),abs(r))>mp.mpf('1e12'):
                poles.append((x,POS if l>0 else NEG,POS if r>0 else NEG,1))
            elif max(abs(l),abs(r))<mp.mpf('1e-12'):
                points.append((x,0,ZERO,False))
            else:
                y=mp.nint(value(0))
                if not ((l>y and r>y) or (l<y and r<y)):raise ValueError('Ambiguous local derivative')
                points.append((x,y,MIN if l>y else MAX,True))
        return sorted([(float(x),int(y),k,s) for x,y,k,s in points]),sorted([(float(x),l,r,o) for x,l,r,o in poles])


for name in ['sin','cos','tan','cot','csc','sec']:
    for j,(a,b,unit,bounds) in enumerate([
            ((1,1),(0,1),'radians',(-3,3)),((-2,1),(1,1),'radians',(-4,4)),
            ((3,5),(-1,7),'radians',(-10,10)),((1,1),(0,1),'degrees',(-360,360)),
            ((-3,1),(15,1),'degrees',(-100,115)),((1,1),(0,1),'radians',(-math.pi/2,math.pi/2)),
            ((1,1),(0,1),'radians',(math.nextafter(math.pi/2,0),math.nextafter(math.pi/2,math.inf)))]):
        points,poles=circular(name,a,b,unit,bounds,130)
        assert (points,poles)==circular(name,a,b,unit,bounds,240)
        expression=name+'(('+str(Q(*a))+')*x+('+str(Q(*b))+'))'
        add(name+'-'+str(j),expression,'Quarter-turn grid with independent sign and magnitude probes at 130 and 240 decimal places.',
            bounds=bounds,unit=unit,points=points,vertical=poles)

def zero(x):return (x,0,ZERO,False)
def minimum(x,y=0,stationary=False):return (x,y,MIN,stationary)
def maximum(x,y=0,stationary=False):return (x,y,MAX,stationary)
def ends(a,b):return [(dir,v) for dir,v in [(NEG,a),(POS,b)] if v is not None]
def pole(x,l,r,n=None):return (x,l,r,n)

add('log-positive','ln(2*x-1)','log t goes to negative infinity from the positive side.',points=[zero(1)],vertical=[pole(.5,None,NEG)])
add('log-negative','log10(3-2*x)','The decreasing affine argument is positive on the left.',points=[zero(1)],vertical=[pole(1.5,NEG,None)])
add('log-reversed','log(2*x+1,1/2)','A base between zero and one reverses the limit.',points=[zero(0)],vertical=[pole(-.5,None,POS)])
add('log-two','log2(x+2)','Base 2 exceeds one.',points=[zero(-1)],vertical=[pole(-2,None,NEG)])
add('exp-negative','exp(-x)','The exponent tends to negative infinity on the right.',horizontal=ends(None,0),zeros=False)
add('exp-positive','exp(2*x+1)','The exponent tends to negative infinity on the left.',horizontal=ends(0,None),zeros=False)
for i,(source,points,vertical,horizontal) in enumerate([
    ('sqrt(x-1)',[zero(1),minimum(1)],[],[]),
    ('root(2-3*x,4)',[zero(Q(2,3)),minimum(Q(2,3))],[],[]),
    ('root(1-2*x,-4)',[],[pole(.5,POS,None)],ends(0,None)),
    ('root(x,-3)',[],[pole(0,NEG,POS)],ends(0,0)),
    ('root(x,-1)',[],[pole(0,NEG,POS,1)],ends(0,0)),
    ('cbrt(x+1)',[zero(-1)],[],[]),
    ('sinh(2*x-3)',[zero(1.5)],[],[]),
    ('cosh(x+1)',[minimum(-1,1,True)],[],[]),
    ('sech(1-2*x)',[maximum(.5,1,True)],[],ends(0,0)),
    ('tanh(-x)',[zero(0)],[],ends(1,-1)),
    ('coth(2*x+1)',[],[pole(-.5,NEG,POS,1)],ends(-1,1)),
    ('csch(1-2*x)',[],[pole(.5,POS,NEG,1)],ends(0,0)),
    ('asinh(x-1)',[zero(1)],[],[]),
    ('acosh(x)',[zero(1),minimum(1)],[],[]),
    ('atanh(2*x)',[zero(0)],[pole(-.5,None,NEG),pole(.5,POS,None)],[]),
    ('arctanh(-x)',[zero(0)],[pole(-1,None,POS),pole(1,NEG,None)],[]),
    ('acoth(x)',[],[pole(-1,NEG,None),pole(1,None,POS)],ends(0,0)),
    ('asech(2-x)',[zero(1),minimum(1)],[pole(2,POS,None)],[]),
    ('acsch(-x)',[],[pole(0,POS,NEG)],ends(0,0)),
    ('asin(x)',[zero(0),minimum(-1,-math.pi/2),maximum(1,math.pi/2)],[],[]),
    ('acos(-x)',[zero(-1),minimum(-1),maximum(1,math.pi)],[],[]),
    ('asec(x)',[zero(1),minimum(1),maximum(-1,math.pi)],[],ends(math.pi/2,math.pi/2)),
    ('acsc(x)',[minimum(-1,-math.pi/2),maximum(1,math.pi/2)],[],ends(0,0)),
    ('atan(-x)',[zero(0)],[],ends(math.pi/2,-math.pi/2)),
    ('acot(x)',[],[],ends(math.pi,0)),
    ('ln(x-10)',[],[],[]),
    ('root(x-10,-2)',[],[],ends(None,0)),
]):
    add('elementary-'+str(i),source,'Standard real principal branch, monotonicity, endpoint values and one-sided limits in argument order.',
        points=points,vertical=vertical,horizontal=horizontal)
add('degrees-arcsec','arcsec(x)','Principal degree branch, including both domain endpoints.',
    unit='degrees',points=[zero(1),minimum(1),maximum(-1,180)],horizontal=ends(90,90))
add('degrees-atan','arctan(-2*x)','Reverse finite end limits for decreasing input in degrees.',
    unit='degrees',points=[zero(0)],horizontal=ends(90,-90))
if __name__=='__main__':
    (Path(__file__).resolve().parents[1]/'Docs/ValidationCases/ElementaryGraphs.json').write_text(
        json.dumps({'schemaVersion':1,'cases':rows},indent=2,allow_nan=False)+'\n')
