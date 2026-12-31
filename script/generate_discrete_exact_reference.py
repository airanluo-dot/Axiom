#!/usr/bin/env python3
"""Finite weighted laws by exact independent enumeration of rational pairs."""
from fractions import Fraction as Q
import json
from pathlib import Path

cases=[]


def array(items):
    return '['+','.join(str(i) for i in items)+']'


def add(name, expression, value, basis):
    if isinstance(value,dict): expected=value
    elif isinstance(value,list): expected={'list':[str(Q(x)) for x in value]}
    else: expected={'fraction':str(Q(value))}
    cases.append({'id':name,'request':{'operation':'evaluate','arguments':{'expression':expression}},
                  'expected':expected,'basis':basis})


def law(name, values, weights):
    values,weights=list(map(Q,values)),list(map(Q,weights))
    total=sum(weights)
    atoms=sorted((v,w/total) for v,w in zip(values,weights,strict=True) if w>0)
    xs=[v for v,_ in atoms]
    def mass(condition):
        return sum((w for v,w in atoms if condition(v)),Q(0))
    def quantile(p):
        acc=Q(0)
        for v,w in atoms:
            acc+=w
            if acc>=p: return v
        raise ArithmeticError(p)
    args=array(values)+','+array(weights)
    d='discretedist('+args+')'
    def query(key,body,value,basis):
        add(name+'-'+key,d+'.'+body,value,basis)
    unit=Q(1,10**85)
    threshold=mass(lambda x:x<=xs[0])
    for i,q in enumerate([xs[0],xs[-1],xs[0]-unit,xs[0]+unit,(xs[0]+xs[-1])/2]):
        query('pmf-'+str(i),f'pmf({q})',mass(lambda x:x==q),'Equality of rational atoms.')
        query('cdf-'+str(i),f'cdf({q})',mass(lambda x:x<=q),'Sum only the mass on or below the value.')
    probabilities=sorted({0,Q(1,2),1,threshold,max(0,threshold-unit),min(1,threshold+unit),1-unit})
    query('quantile','inversecdf('+array(probabilities)+')',[quantile(p) for p in probabilities],
          'First ordered positive atom reaching each exact cutoff.')
    query('median','median',quantile(Q(1,2)),'First cumulative mass at least one half.')
    mean=sum(x*w for x,w in atoms)
    query('mean','mean',mean,'Exact sum of value times normalized weight.')
    query('variance','variance',sum((x-mean)**2*w for x,w in atoms),'Independent centered weighted sum of squares.')
    query('interval',f'cdf({xs[0]},{xs[0]})',mass(lambda x:x==xs[0]),'Closed singleton interval.')
    for function,q,value in [('discretepmf',xs[0],threshold),('discretecdf',xs[0],threshold),
                        ('discretequantile',Q(1,2),quantile(Q(1,2)))]:
        add(name+'-'+function,f'{function}({q},{args})',value,'The scalar alias uses the same rational data.')


law('fraction',[Q(1,3),Q(2,3),Q(4,3)],[1,2,3])
law('coincident',[1,1+Q(1,10**30)],[1,3])
law('translated',[10**100,10**100+1,10**100+2],[1,1,1])
law('jump',[0,1,2],[1,1,Q(1,10**40)])
law('duplicates',[4,-10,-10,8,100],[Q(2,7),Q(1,7),Q(1,7),Q(3,7),0])
law('large-support',[Q(1,10**400),10**400],[1,1])
law('tiny-mass',[0,1],[Q(1,10**300),10**300])
law('large-weights',[5,-2,9],[10**500,10**500,1])
for n,(x,y) in enumerate([('1/2-1e-100',Q(1,4)),('1/2',Q(3,4)),('1/2+1e-100',Q(3,4))]):
    add('rounded-positive-'+str(n),'discretedist([0,1],[1,3]).pdf('+x+')',y,'Nearest integer, with ties away from zero.')
    add('rounded-negative-'+str(n),'discretedist([0,-1],[1,3]).pdf(-('+x+'))',y,'Negation commutes with nearest rounding away at a tie.')
for i,expression in enumerate(['discretedist([0,1],[1,-1e-400])','discretedist([0,1]).cdf(1+1e-30,1)',
                               'discretedist([0,1]).inversecdf(1+1e-80)','discretedist([1,2],[0,0])',
                               'discretedist([1,2],[1])','discretedist([],[])']):
    add('invalid-'+str(i),expression,{'error':'domain_error'},'Validate the original operands before narrowing.')
add('extreme-sd','discretedist([-1e400,1e400],[1,1]).stdev',10**400,'Symmetric atoms give an exact perfect square variance.')
add('one-atom-sample','discretedist([0,1e400],[0,7]).random(20)',[10**400]*20,'All samples belong to the only positive atom.')
if __name__=='__main__':
    target=Path(__file__).resolve().parents[1]/'Docs/ValidationCases/ExactDiscreteDistributions.json'
    target.write_text(json.dumps({'schemaVersion':1,'cases':cases},indent=2,allow_nan=False)+'\n')
