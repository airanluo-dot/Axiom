#!/usr/bin/env python3
"""Regenerate independent developer references with mpmath 1.3.0; never runs in Axiom.

This explicit command rewrites ComplexHyperbolic.json only from analytic inputs.
It does not read Axiom binaries or use their output as a reference.
"""
from pathlib import Path
import json, math
import mpmath as mp
ROOT = Path(__file__).resolve().parents[1]
assert mp.__version__ == '1.3.0'
functions=['sinh','cosh','tanh','sech','csch','coth','asinh','acosh','atanh','asech','acsch','acoth']
cases=[]
def add(identifier,operation,x,y,category='ordinary',side=None,expression=None,error=None):
 c={'id':identifier,'category':category,'function':operation,'input':{'real':str(x),'imaginary':str(y)},'ulpTolerance':8}
 if not (str(x).startswith('-0') and float(x)==0 or str(y).startswith('-0') and float(y)==0):
  c['expression']=expression or f'{operation}(complex({x},{y}))'
 if side: c['sideLimit']=side
 if error: c['expectedError']=error
 cases.append(c)
for f in functions: add(f+'-one-plus-i',f,1,1)
for f in ['asinh','acosh','atanh','asech','acsch','acoth']:
 add(f+'-negative-real-upper',f,-2,'1e-20','branch')
 add(f+'-negative-real-lower',f,-2,'-1e-20','branch')
add('cosh-imaginary-pi','cosh',0,math.pi,'identity',expression='cosh(i*pi)')
add('sinh-imaginary-half-pi','sinh',0,math.pi/2,'identity')
add('cosh-zero','cosh',0,0,'identity')
add('asinh-zero','asinh',0,0,'identity')
add('acosh-one','acosh',1,0,'identity')
add('asinh-branch-right','asinh',0,2,'branch',side='real-positive')
add('asinh-branch-left','asinh','-0.0',2,'branch',side='real-negative')
add('acosh-cut-above','acosh',-2,0,'branch',side='imaginary-positive')
add('acosh-cut-below','acosh',-2,'-0.0','branch',side='imaginary-negative')
add('atanh-cut-above','atanh',2,0,'branch',side='imaginary-positive')
add('atanh-cut-below','atanh',2,'-0.0','branch',side='imaginary-negative')
for f in ['tanh','coth']: add(f+'-1000-plus-i',f,1000,1,'range')
add('tanh-small-imaginary-component','tanh',350,1,'range')
add('tanh-large-imaginary-argument','tanh',1,'1e308','range')
for f in ['tanh','coth']:
 for label,x,y in [('scaled-boundary',math.nextafter(20,math.inf),1),
                   ('lower-half-plane',350,-1),('negative-real',-350,1),
                   ('negative-both',-350,-1),('last-subnormal',373,1),
                   ('scaled-large-angle',350,'1e308')]:
  add(f+'-'+label,f,x,y,'range')
for f in ['sinh','cosh']: add(f+'-finite-components-above-real-overflow',f,710.5,1,'range')
for f in ['sech','csch']:
 for x,y in [(710,1),(-710,-1),(745,1)]: add(f+'-'+str(x),f,x,y,'range')
for f in ['asinh','acosh','atanh']:
 add(f+'-large-finite',f,'1e308','1e308','range')
for label,x,y in [('reduction-boundary',2**28,1),
                  ('before-reduction',math.nextafter(2**28,0),1),
                  ('large-negative-real','-1e308','1e308'),
                  ('large-lower-half-plane','1e308','-1e308'),
                  ('large-negative-both','-1e308','-1e308'),
                  ('large-unbalanced-real',1,'1e308'),
                  ('large-unbalanced-imaginary','1e308',1)]:
 add('atanh-'+label,'atanh',x,y,'range')
add('atanh-large-cut-above','atanh','1e308',0,'range',side='imaginary-positive')
add('atanh-large-cut-below','atanh','1e308','-0.0','range',side='imaginary-negative')
for f in ['sinh','tanh','asinh','atanh']:
 add(f+'-tiny-finite',f,'1e-320','1e-320','range')
for f in ['asech','acsch','acoth']:
 add(f+'-overflowing-reciprocal',f,'1e-320','1e-320','range')
 add(f+'-negative-overflowing-reciprocal',f,'-1e-320','1e-320','range')
 add(f+'-large-finite-input',f,'1e308','1e308','range')
for f in ['csch','coth','asech','acsch','acoth']:
 add(f+'-zero-pole',f,0,0,'diagnostic',error='division_by_zero')
for f in ['atanh','acoth']:
 add(f+'-positive-pole',f,1,0,'diagnostic',error='domain_error')
 add(f+'-negative-pole',f,-1,0,'diagnostic',error='domain_error')
for f in ['sinh','cosh']:
 add(f+'-outside-range',f,1000,1,'diagnostic',error='unsupported_operation')
for f in ['sech','csch']:
 add(f+'-nonzero-underflow',f,1000,1,'diagnostic',error='unsupported_operation')
add('coth-reciprocal-outside-range','coth','1e-320','1e-320','diagnostic',error='unsupported_operation')
for c in cases:
 x,y=(float(c['input'][k]) for k in ['real','imaginary'])
 c['input']['realHex']=x.hex(); c['input']['imaginaryHex']=y.hex()
 if 'expectedError' in c:
  c['mathematicalBasis']='A reciprocal zero or inverse endpoint is a pole; finite-input overflow/complete nonzero reciprocal underflow is an explicit binary64 representation limit.'
  continue
 rounded=[]
 for digits in [500,650]:
  with mp.workdps(digits):
   a,b=mp.mpf(x),mp.mpf(y)
   side=c.get('sideLimit')
   epsilon=mp.mpf('1e-450')
   if side=='real-positive': a=epsilon
   if side=='real-negative': a=-epsilon
   if side=='imaginary-positive': b=epsilon
   if side=='imaginary-negative': b=-epsilon
   value=getattr(mp,c['function'])(mp.mpc(a,b))
   rounded.append((float(value.real),float(value.imag)))
   if digits==650:
    c['referenceDecimal']={'real':mp.nstr(value.real,55),'imaginary':mp.nstr(value.imag,55)}
 assert rounded[0]==rounded[1],c
 a,b=rounded[-1]; assert math.isfinite(a) and math.isfinite(b)
 c['expected']={'real':repr(a),'imaginary':repr(b)}
 c['mathematicalBasis']='Independent mpmath principal '+c['function']+' of the exact stored binary64 input; 500/650 decimal digit calculations agree after binary64 rounding.'
 if c.get('sideLimit'): c['mathematicalBasis']+=' Signed-zero branch selected by the stated 1e-450 one-sided limit, as specified by C99.'
fixture={'schemaVersion':1,'arithmetic':'complex-binary64','reference':{'library':'mpmath','version':mp.__version__,'precisionDecimalDigits':[500,650],'inputInterpretation':'Each decimal input is first rounded to binary64, then lifted exactly with mp.mpf(float), not reinterpreted as the decimal spelling.','zeroPolicy':'Expected nonzero components must remain nonzero; ULP tolerance never creates an absolute floor around zero. Components whose correctly rounded value is zero must be zero.','source':'https://mpmath.org/doc/1.3.0/functions/hyperbolic.html','runtimeDependency':False},'cases':cases}
(ROOT / 'Docs/ValidationCases/ComplexHyperbolic.json').write_text(json.dumps(fixture,indent=2)+'\n')
print(len(cases),'cases',len([c for c in cases if 'expression' in c]),'machine expressions')
