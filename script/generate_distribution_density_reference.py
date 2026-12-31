#!/usr/bin/env python3
"""Developer-only independent density fixtures; no Axiom calls or product dependency."""
import json
import math
from pathlib import Path
import mpmath as mp

assert mp.__version__ == '1.3.0'
ROOT = Path(__file__).resolve().parents[1]
CASES = [
 ('normal-scaled-tail','normal',dict(mean=0,sd=1e-300,x=4e-299)),
 ('normal-scaled-left-tail','normal',dict(mean=0,sd=1e-300,x=-4e-299)),
 ('normal-other-scale-tail','normal',dict(mean=0,sd=1e-200,x=3.9e-199)),
 ('normal-wide-center','normal',dict(mean=0,sd=1e300,x=0)),
 ('normal-overflowing-difference','normal',dict(mean=-1e308,sd=1e308,x=1e308)),
 ('normal-true-underflow','normal',dict(mean=0,sd=1,x=40)),
 ('normal-standard-center','normal',dict(mean=0,sd=1,x=0)),
 ('normal-standard-point','normal',dict(mean=0,sd=1,x=2)),
 ('normal-small-center','normal',dict(mean=0,sd=1e-300,x=0)),
 ('cauchy-scaled-tail','t',dict(df=1,shift=0,scale=1e-300,x=1e-100)),
 ('student-three-scaled-tail','t',dict(df=3,shift=0,scale=1e-200,x=1e-100)),
 ('student-quarter-scaled-tail','t',dict(df=0.25,shift=0,scale=1e-300,x=1e50)),
 ('student-standardization-overflow','t',dict(df=1e-6,shift=0,scale=5e-324,x=1)),
 ('student-subnormal-degree-center','t',dict(df=5e-324,shift=0,scale=1,x=0)),
 ('student-overflowing-difference','t',dict(df=1,shift=-1e308,scale=1e308,x=1e308)),
 ('student-cauchy-control','t',dict(df=1,shift=0,scale=1,x=1)),
 ('student-normalizer-boundary','t',dict(df=128,shift=0,scale=1,x=2)),
 ('student-large-degree','t',dict(df=1e308,shift=0,scale=1,x=1)),
 ('exponential-scaled-tail','exponential',dict(rate=1e300,x=8e-298)),
 ('exponential-large-boundary','exponential',dict(rate=1e300,x=0)),
 ('exponential-true-underflow','exponential',dict(rate=1e-300,x=8e302)),
 ('exponential-small-boundary','exponential',dict(rate=1e-300,x=0)),
 ('exponential-outside-support','exponential',dict(rate=3,x=-1)),
 ('gamma-underflowing-ratio','gamma',dict(shape=0.5,scale=1e300,x=1e-300)),
 ('gamma-exponential-small-ratio','gamma',dict(shape=1,scale=1e300,x=1e-300)),
 ('gamma-wide-control','gamma',dict(shape=2,scale=1e300,x=1e300)),
 ('gamma-true-tail-underflow','gamma',dict(shape=2,scale=1e-300,x=1e300)),
 ('gamma-half-control','gamma',dict(shape=0.5,scale=1,x=1)),
 ('gamma-exponential-boundary','gamma',dict(shape=1,scale=1,x=0)),
 ('f-true-underflow','f',dict(df1=2,df2=2,x=1e200)),
 ('f-representable-tail','f',dict(df1=1,df2=1,x=1e200)),
 ('f-overflowing-ratio','f',dict(df1=1e300,df2=1,x=1e100)),
 ('f-underflowing-ratio','f',dict(df1=1,df2=1e300,x=1e-100)),
 ('f-control','f',dict(df1=2,df2=2,x=1)),
 ('f-outside-support','f',dict(df1=3,df2=7,x=-1)),
]

def reference(name, raw):
    a = {key:mp.mpf(float(value)) for key,value in raw.items()}
    x=a['x']
    if name=='normal':
        return mp.exp(-((x-a['mean'])/a['sd'])**2/2)/(a['sd']*mp.sqrt(2*mp.pi))
    if name=='t':
        nu=a['df']; z=(x-a['shift'])/a['scale']
        return mp.gamma((nu+1)/2)/mp.gamma(nu/2)/mp.sqrt(mp.pi*nu)*(1+z*z/nu)**(-(nu+1)/2)/a['scale']
    if name=='exponential':
        return a['rate']*mp.exp(-a['rate']*x) if x>=0 else mp.mpf(0)
    if name=='gamma':
        if x==0: return 1/a['scale'] if a['shape']==1 else mp.mpf(0)
        return (x/a['scale'])**(a['shape']-1)*mp.exp(-x/a['scale'])/(mp.gamma(a['shape'])*a['scale'])
    if name=='f':
        if x<0:return mp.mpf(0)
        first,second=a['df1']/2,a['df2']/2
        ratio=a['df1']*x/a['df2']
        return ratio**first/(x*(1+ratio)**(first+second)*mp.beta(first,second))
    raise ValueError(name)

def expression(name,a):
    fields={'normal':('normaldist',['mean','sd']), 't':('tdist',['df','shift','scale']),
            'exponential':('exponentialdist',['rate']), 'gamma':('gammadist',['shape','scale']),
            'f':('fdist',['df1','df2'])}
    function,keys=fields[name]
    return function+'('+','.join(repr(a[key]) for key in keys)+').pdf('+repr(a['x'])+')'

rows=[]
for identifier,name,args in CASES:
    with mp.workdps(1000):
        result=reference(name,args); rounded=float(result); decimal=mp.nstr(result,120)
    with mp.workdps(1200):
        assert float(reference(name,args))==rounded, identifier
    assert math.isfinite(rounded) and rounded>=0
    rows.append({'id':identifier,'arguments':dict(name=name,op='pdf',**args),
                 'expression':expression(name,args),'referenceDecimal':decimal,
                 'expected':repr(rounded),'expectedBinary64Hex':rounded.hex(),
                 'relativeTolerance':3e-12,'subnormalULPTolerance':2})
fixture={'schemaVersion':1,'reference':'mpmath1.3.0; closed-form PDFs at1000 and1200 decimal digits on exact binary64 inputs. Neither Axiom nor its outputs are read.',
         'sources':['https://www.itl.nist.gov/div898/handbook/eda/section3/eda3661.htm',
                    'https://www.itl.nist.gov/div898/handbook/eda/section3/eda3664.htm',
                    'https://www.itl.nist.gov/div898/handbook/eda/section3/eda3667.htm'],
         'cases':rows}
(ROOT/'Docs/ValidationCases/DistributionDensityScaling.json').write_text(json.dumps(fixture,indent=2,allow_nan=False)+'\n')
print('Generated',len(rows),'independent fixed density references')
