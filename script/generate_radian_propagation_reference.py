#!/usr/bin/env python3
"""Generate independent symbolic-return and raw-angle controls."""
import json, math
from pathlib import Path
import mpmath as mp
rows=[]
def add(label,expr,expected,variables=None):
 a={'expression':expr,'functions':[{'name':'pass','parameters':['u'],'expression':'u'},{'name':'wave','parameters':['u'],'expression':'sin(u)'},{'name':'shift','parameters':['t'],'expression':'pass(t+1e-30)'}]}
 if variables:a['variables']=variables
 rows.append(dict(id=label,request=dict(operation='evaluate',arguments=a),expected=expected))
for label,value,target in [('zero','pi',0.),('positive','pi/2',1.),('negative','-pi/2',-1.),('fraction','tau/12',.5),('offset','pi+1e-30',-1e-30)]:
 for prefix,body in [('call','pass(v)'),('left','if(true,v,1/0)'),('right','if(false,1/0,v)'),('piece','{true:v,1/0}'),('alias','with(a,a,v)'),('nested','pass(if(true,v,1/0))')]:
  arg=body.replace('v',value)
  add(label+'-'+prefix,'sin('+arg+')',dict(bits=target.hex()))
for i,body in enumerate(['pass(pi/2)','if(false,1/0,pi/2)','pass(if(true,pi/2,1/0))','with(v,v,builtin(pi)/2)']):
 add('pole-'+str(i),'tan('+body+')',dict(error='domain_error'))
for i,value in enumerate([math.pi, math.pi/2, 3537118876014220.,math.nextafter(math.pi/2,math.inf)]):
 add('numeric-'+str(i),'sin(pass(if(1<2,x,1/0)))',dict(bits=math.sin(value).hex(),ulps=2),{'x':value})
 add('numeric-pole-'+str(i),'tan(pass(x))',dict(bits=math.tan(value).hex(),ulps=2),{'x':value})
for i,expr in enumerate(['wave([pi,pi/2])','wave(if([true,false],[pi,1/0],[1/0,pi/2]))','sin(if([true,false],[pi,1/0],[1/0,pi/2]))','sin(pass([pi,pi/2]))','sin([pi*u/2 for u=[2,1]])']):
 add('members-'+str(i),expr,dict(values=[[0,1]] if i==4 else [0,1]))
add('comprehension','sin(pi*u/2 for u=[2,1])',dict(values=[0,1]))
add('sequence','sin(sequence(pi*u/2,u,2,1,-1))',dict(values=[0,1]))
for i,x in enumerate([-3,-1,0,1,3]):
 with mp.workdps(170): a=float(mp.sin(mp.mpf(10)**100+x))
 with mp.workdps(220): assert a==float(mp.sin(mp.mpf(10)**100+x))
 add('large-offset-'+str(i),'sin(x+10^100)',dict(bits=a.hex()),{'x':x})
add('offset-chain','sin(shift(pi))',dict(bits=(-1e-30).hex()))
add('raw-through-override','sin(pass(pi))',dict(bits=math.sin(math.pi).hex(),ulps=2),{'pi':math.pi})
add('explicit-standard','sin(pass(builtin(pi)))',dict(bits=0.0.hex()),{'pi':1})
(Path(__file__).resolve().parents[1]/'Docs/ValidationCases/RadianPropagation.json').write_text(json.dumps({'schemaVersion':1,'basis':'Closed angular identities, isolated numeric libc controls, and independently stable 170/220-digit projections of unit shifts at 10^100.','cases':rows},indent=2,allow_nan=False)+'\n')
