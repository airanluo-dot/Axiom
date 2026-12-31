#!/usr/bin/env python3
"""Stable multiple-precision references for binary64 radians and explicit turns."""
from fractions import Fraction as Q
from pathlib import Path
import json
import math
import mpmath as mp

FUNCTIONS = ['sin', 'cos', 'tan', 'csc', 'sec', 'cot']
cases = []


def reference(name, multiple, shift, precision):
    with mp.workdps(precision):
        def value(q):
            return mp.mpf(q.numerator) / q.denominator
        angle = value(multiple % 2) * mp.pi + value(shift)
        return float(getattr(mp, name)(angle)).hex()


def add(label, source, name, multiple, shift, variables=None, error=None, exact=None):
    args = {'expression': name+'('+source+')', 'angleMode': 'radians'}
    if variables is not None:
        args['variables'] = variables
    expected = {'piMultiple': str(multiple), 'radianOffset': str(shift)}
    if error:
        expected['error'] = error
    elif exact is not None:
        expected.update(realHex=float(exact).hex(), maximumULPs=0)
    else:
        low = reference(name, multiple, shift, 480)
        high = reference(name, multiple, shift, 650)
        if low != high:
            raise ValueError(label)
        expected.update(realHex=high, maximumULPs=2 if variables else 0)
    cases.append({'id': label+'-'+name, 'requirement': 'FN-%03d' % (FUNCTIONS.index(name)+1),
        'request': {'operation': 'evaluate', 'arguments': args}, 'expected': expected})


for i, angle in enumerate([float(3537118876014220), -float(3537118876014220), math.pi, math.pi/2,
                            -math.pi/2, 3*math.pi, 7*math.pi/2, math.nextafter(math.pi,0.0),
                            math.nextafter(math.pi/2,math.inf), math.ldexp(math.pi,40),
                            math.ldexp(math.pi,500), math.ldexp(math.pi,1022), -math.ldexp(math.pi,768)]):
    for name in FUNCTIONS:
        add('numeric-'+str(i),'x',name,Q(0),Q(angle),{'x':angle})

for name in FUNCTIONS:
    add('exact-large','3537118876014220',name,Q(0),Q(3537118876014220))
    add('exact-shadowed','pi',name,Q(0),Q(math.pi),{'pi':math.pi})
    add('symbolic-offset','pi/2+1e-30',name,Q(1,2),Q(1,10**30))
    add('symbolic-offset-negative','pi-1e-50',name,Q(1),Q(-1,10**50))
    add('symbolic-period','(10^32+1)*tau+pi/3',name,Q(2*(10**32+1))+Q(1,3),Q(0))
    add('symbolic-inverse','-pi/3',name,Q(-1,3),Q(0))
    add('symbolic-general','(2*pi+1)/7',name,Q(2,7),Q(1,7))
    add('symbolic-override','builtin(pi)/6',name,Q(1,6),Q(0),{'pi':123})
for name, ans in zip(FUNCTIONS, (0, -1, 0, 'division_by_zero', -1, 'division_by_zero')):
    add('half-turn','pi',name,Q(1),Q(0),error=ans if isinstance(ans,str) else None,exact=ans)
for name, ans in zip(FUNCTIONS, (1, 0, 'domain_error', 1, 'division_by_zero', 0)):
    add('quarter-turn','pi/2',name,Q(1,2),Q(0),error=ans if isinstance(ans,str) else None,exact=ans)

if __name__ == '__main__':
    (Path(__file__).resolve().parents[1]/'Docs/ValidationCases/Radians.json').write_text(
        json.dumps({'schemaVersion': 1, 'reference': 'mpmath 1.3.0, 480 and 650 decimal places, exact input bits or symbolic rational turns. Cardinal values and poles are specified analytically.', 'cases': cases}, indent=2, allow_nan=False)+'\n')
