#!/usr/bin/env python3
"""Exact local derivative tests, poles and source exclusions independent of the runtime."""
from decimal import Decimal, localcontext
from fractions import Fraction as Q
from pathlib import Path
import json

cases = []


def add(label, expression, basis, *, contacts=(), poles=(), counts=(0,0), holes=(), interval=(-3,3),
        end=None, empty=False, classification='function', detailed=True):
    args = {'expression':expression, 'lower':interval[0], 'upper':interval[1]}
    check = {'basis':basis, 'classification':classification, 'rational':detailed}
    if detailed:
        check.update(contacts=contacts, poles=poles, realPoleCount=counts[0], realExclusionCount=counts[1],
                     holeLocations=holes, end=end, empty=empty)
    cases.append({'id':label, 'request':{'operation':'analyze', 'arguments':args}, 'expected':check})


def point(x, y, kind, order):
    def encode(x):
        return {'text':str(x), 'bits':float(x).hex()} if not isinstance(x,tuple) else {'text':x[0],'bits':float(x[1]).hex()}
    return {'x':encode(x),'y':encode(y),'order':order,'kind':kind}


def pole(x, order, right):
    left = right if order%2 == 0 else -right
    def limit(s): return 'positiveInfinity' if s > 0 else 'negativeInfinity'
    return {'x':point(x,0,'',0)['x'],'order':order,'left':limit(left),'right':limit(right)}


low, high, inflection = 'localMinimum','localMaximum','stationaryInflection'
for n in [2,3,4,5,6,7,8,9,10,11,13,16,17,32,64]:
    for sign in [-1,1]:
        origin = Q(sign,3) if n <= 11 else Q(0)
        height = Q(2,7)
        kind = inflection if n%2 else low if sign>0 else high
        expr = f'({sign})*(x-({origin}))^{n}+({height})'
        add(f'polynomial-{n}-{sign}', expr,
            'The first nonzero derivative at the translated origin is n! times the leading sign.',
            contacts=[point(origin,height,kind,n)])
for order in [1,2,3,4,5,7]:
    for sign in [-1,1]:
        a = Q(-sign,3)
        add(f'pole-{sign}-{order}',f'({sign})/(x-({a}))^{order}',
            'The denominator changes sign exactly for an odd multiplicity. The numerator has constant nonzero sign.',
            poles=[pole(a,order,sign)],counts=(1,1),end='horizontal')

with localcontext() as ctx:
    ctx.prec=100
    sqrt2=Decimal(2).sqrt()
    neg=('-builtin(sqrt,2)',-sqrt2)
    pos=('builtin(sqrt,2)',sqrt2)
    add('symmetric-poles','1/(x^2-2)','At each zero of the denominator the numerator stays one. The sole derivative zero is 0.',
        contacts=[point(0,Q(-1,2),high,2)],poles=[pole(neg,1,-1),pole(pos,1,1)],counts=(2,2),end='horizontal')
    add('symmetric-holes','(x^2-2)/(x^2-2)','The function is identically one on its punctured domain.',
        holes=[neg[1].to_eng_string(),pos[1].to_eng_string()],counts=(0,2))
    add('symmetric-reduced','(x^2-2)^2/(x^2-2)','The reduced parabola retains two holes. Its vertex is regular.',
        contacts=[point(0,-2,low,2)],holes=[neg[1].to_eng_string(),pos[1].to_eng_string()],counts=(0,2))
    add('surd-contacts','x^3-6*x','The derivative is 3(x squared minus 2). Use x squared = 2 to evaluate y = -4x.',
        contacts=[point(neg,('builtin(sqrt,32)',4*sqrt2),high,2),point(pos,('-builtin(sqrt,32)',-4*sqrt2),low,2)])
    add('surd-minima','(x^2-2)^2','The square is nonnegative, with two exact minima of value zero and a local maximum at zero.',
        contacts=[point(neg,0,low,2),point(0,4,high,2),point(pos,0,low,2)])
    add('surd-contact-and-hole','(x^3-6*x)*(x^2-2)/(x^2-2)','Both putative extrema are missing from the original domain.',
        holes=[neg[1].to_eng_string(),pos[1].to_eng_string()],counts=(0,2))
    add('same-denominator-root-and-critical','(x^2-2)^2/(x^2-2)^3',
        'Cancellation leaves two poles and a single real extremum. The uncancelled derivative has extraneous roots.',
        contacts=[point(0,Q(-1,2),high,2)],poles=[pole(neg,1,-1),pole(pos,1,1)],counts=(2,2),end='horizontal')
    add('oblique','(x^2+4)/(x-1)','Polynomial division gives x+1+5/(x-1). Only the left critical point is in the requested interval.',
        contacts=[point(('(1 - builtin(sqrt,5))',1-Decimal(5).sqrt()),('(2 - builtin(sqrt,20))',2-Decimal(20).sqrt()),high,2)],
        poles=[pole(1,1,1)],counts=(1,1),end='oblique')
    add('pole-interval','1/(x^2-2)','Only the positive pole belongs to this viewport. Both are real on the full line.',
        poles=[pole(pos,1,1)],counts=(2,2),end='horizontal',interval=(1,2))

small=Q(1,10**20)
add('coincident-projections','(x-1)^3-3*10^-40*(x-1)',
    'The derivative has two roots at 1 plus and minus 1e-20. Values are minus and plus 2e-60.',
    contacts=[point(1-small,2*small**3,high,2),point(1+small,-2*small**3,low,2)])
add('same-viewport-coordinate','(x-1)^2/(x-1+1e-20)',
    'The derivative numerator is (x-1)(x-1+2e-20). Both extrema and the intervening pole project to one.',
    contacts=[point(1-2*small,-4*small,high,2),point(1,0,low,2)],poles=[pole(1-small,1,1)],counts=(1,1),end='oblique')
add('pole-outside','1/(x-20)','Viewport excludes the unique real pole.',counts=(1,1),end='horizontal')
add('no-real-poles','1/(x^2+1)','The denominator is strictly positive.',contacts=[point(0,1,high,2)],end='horizontal')
add('removed-origin','x^3/x','The derivative of the reduced parabola vanishes only at its missing origin.',holes=[0],counts=(0,1))
add('unary-domain','x^0','Zero to the zero power is excluded.',holes=[0],counts=(0,1))
add('empty-domain','1/(x-x)','No input satisfies the original domain.',empty=True,counts=(None,None))
add('constant','3/7','The expression has no free variable.',classification='constant')
add('unknown-name','a+1','No binding for a.',classification='unresolved',detailed=False)
add('unknown-parameter','a*x+1','The slope is undefined until a is supplied.',classification='unresolved',detailed=False)
add('known-constant','pi+1','The constant pi is defined.',classification='constant',detailed=False)
add('known-parameter','a*x+1','A binding for a exists in this request.',detailed=False)
cases[-1]['request']['arguments']['variables']={'a':2}
if __name__=='__main__':
    path=Path(__file__).resolve().parents[1]/'Docs/ValidationCases/GraphContacts.json'
    path.write_text(json.dumps({'schemaVersion':1,'cases':cases},indent=2,allow_nan=False)+'\n')
