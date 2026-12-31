#!/usr/bin/env python3
"""Offline t and chi-square inverse CDF references, generated only during development."""
from functools import lru_cache
import json
import math
from pathlib import Path

import mpmath as mp

OUTPUT=Path(__file__).resolve().parents[1]/'Docs/ValidationCases/InferenceQuantiles.json'


@lru_cache(None)
def quantile(family, df, probability, digits):
    # p is the exact binary64 input. Never form 1-p in binary64 on the
    # lower half, especially for the least positive subnormal probability.
    with mp.workdps(digits):
        p=mp.mpf(probability)
        d=mp.mpf(df)
        if family=='t':
            if p==mp.mpf('0.5'): return mp.mpf(0)
            if df==1:
                if p in (mp.mpf('0.25'),mp.mpf('0.75')): return mp.sign(p-mp.mpf('0.5'))
                return mp.tan(mp.pi*(p-mp.mpf('0.5')))
            if df==2: return (2*p-1)/mp.sqrt(2*p*(1-p))
        else:
            if df==1: return 2*mp.erfinv(p)**2
            if df==2: return -2*mp.log1p(-p)
        # Independent monotone inversion on a logarithmic coordinate. The
        # direct small tail avoids subtraction of nearly equal probabilities.
        with mp.workdps(120 if digits==420 else 160):
            target=min(p,1-p)
            if family=='t':
                def below(x):
                    y=d/(d+x*x)
                    return mp.betainc(d/2,mp.mpf('0.5'),0,y,regularized=True)/2 > target
            elif p<=mp.mpf('0.5'):
                def below(x): return mp.gammainc(d/2,0,x/2,regularized=True)<target
            else:
                def below(x): return mp.gammainc(d/2,x/2,mp.inf,regularized=True)>target
            low,high=mp.mpf(-5000),mp.mpf(5000 if family=='t' else 15)
            assert below(mp.power(2,low)) and not below(mp.power(2,high))
            for _ in range(210):
                mid=(low+high)/2
                if below(mp.power(2,mid)): low=mid
                else: high=mid
            value=mp.power(2,(low+high)/2)
            return -value if family=='t' and p<mp.mpf('0.5') else value


def generate(digits):
    mp.mp.dps=digits
    rows=[]
    def add(label, family, df, p, *, location=0, scale=1, error=False, formula=False):
        name='tdist' if family=='t' else 'chisqdist'
        if formula:
            params=str(df) if family!='t' else f'{df},{location},{scale}'
            request={'operation':'evaluate','arguments':{'expression':f'{name}({params}).inversecdf({p})'}}
        else:
            args={'op':'quantile','name':family,'df':df,'p':p}
            if family=='t':args.update(shift=location,scale=scale)
            request={'operation':'distribution','arguments':args}
        if error:
            expected={'error':'operation_error'}
        elif p==0:
            expected={'binary64Hex':0.0.hex()}
        else:
            x=quantile(family,df,p,digits)
            y=mp.mpf(location)+mp.mpf(scale)*x
            projected=float(mp.nstr(y,180))
            assert math.isfinite(projected)
            expected={'binary64Hex':projected.hex()}
        rows.append({'id':label,'family':family,'df':df,'p':p,'location':location,'scale':scale,
                     'request':request,'expected':expected})
    highest=math.nextafter(1.0,0.0)
    minimum=math.ulp(0.0)
    near_left=math.nextafter(.5,0.0)
    near_right=math.nextafter(.5,1.0)
    for family in ('t','chiSquare'):
        for df in [1,2,3,7.25]:
            for label,p in [('low',.025),('high',.975),('highest',highest),('near-left',near_left),
                            ('near-right',near_right),('tiny',1e-300),('minimum',minimum)]:
                add(f'{family}-{df}-{label}',family,df,p,error=(family=='t' and df==1 and p==minimum))
            add(f'{family}-{df}-expression',family,df,highest,formula=True)
        add(f'{family}-unbounded',family,3,1,error=True)
        add(f'{family}-negative',family,2,-.25,error=True)
        add(f'{family}-zero',family,2,0,error=family=='t')
    for family in ('t','chiSquare'):
        add(f'{family}-half-degree',family,.5,.975)
    add('chi-large-degree','chiSquare',1024,.025)
    add('chi-large-upper','chiSquare',1024,highest)
    add('student-cauchy-intermediate-overflow','t',1,minimum,scale=1e-20)
    add('student-cauchy-quartile-cancellation','t',1,.25,location=1e308,scale=1e308)
    add('student-cauchy-upper-translation','t',1,.75,location=-1e308,scale=1e308)
    add('student-two-near-null','t',2,.975,location=-4.302652729749462)
    add('student-three-affine','t',3,.975,location=-3.1824463052837086)
    add('student-two-tiny-scale','t',2,near_left,scale=minimum)
    add('student-three-tiny-scale','t',3,near_left,scale=minimum)
    add('student-noninteger-affine','t',7.25,.975,location=4.5,scale=1.75,formula=True)
    return rows


if __name__=='__main__':
    assert mp.__version__=='1.3.0'
    cases=generate(420)
    assert cases==generate(540)
    assert len(cases)==len({r['id'] for r in cases})
    payload={'schemaVersion':1,'reference':'mpmath 1.3.0 on stored binary64 values. Exact laws at 420 and 540 digits. '
        'Independent regularized beta/gamma inversion at 120 and 160 digits, 210 logarithmic bisections. '
        'All finite comparisons use the nearest binary64 projection, including signed underflow.',
        'cases':cases}
    OUTPUT.write_text(json.dumps(payload,indent=2,allow_nan=False)+'\n')
    print(len(cases),'fixed quantile cases')
