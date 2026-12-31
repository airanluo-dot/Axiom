#!/usr/bin/env python3
"""Recheck helper results by permutation determinants and a rank-one closed form.

Usage from Axiom checkout: python3 path/to/MatrixSampling69.py .build/debug fresh-directory
"""
import argparse
import hashlib
import itertools
import json
from fractions import Fraction as F
from pathlib import Path
import random
import subprocess
import sys
import tempfile
import time
import zipfile

ROOT=Path.cwd()
sys.path.insert(0,str(ROOT/'script'))
from release_gate import source_fingerprint
from test_document_list_reference import invoke
from test_complex_matrix_inverse_reference import cell
from version import version

def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def commit():
    return subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip()

def add(a,b):
    return a[0]+b[0], a[1]+b[1]

def mul(a,b):
    return a[0]*b[0]-a[1]*b[1], a[0]*b[1]+a[1]*b[0]

def divide(a,b):
    x,y=mul(a,(b[0],-b[1]))
    norm=b[0]**2+b[1]**2
    return x/norm,y/norm

def det(m):
    n=len(m)
    total=zero
    for perm in itertools.permutations(range(n)):
        swaps=sum(a>b for i,a in enumerate(perm) for b in perm[i+1:])
        term=(F((-1)**swaps),F(0))
        for row,k in enumerate(perm):
            term=mul(term,m[row][k])
        total=add(total,term)
    return total

def cramer(m,d):
    n=len(m)
    def entry(i,j):
        return divide(det([[z if k!=i else (unit if r==j else zero)
                            for k,z in enumerate(row)] for r,row in enumerate(m)]),d)
    return [[entry(i,j) for j in range(n)]for i in range(n)]

def component():
    if rand.randrange(3)==0:
        return F(rand.randint(-23,23),rand.choice([3,7,11,29])),F(0)
    return F(rand.randint(-53,53),1<<rand.randint(0,5)),F(rand.randint(-13,13),1<<rand.randint(0,4))

def render(z):
    if z==unit:return '1'
    if z==imaginary:return 'i'
    a,b=z
    return 'complex('+str(a)+','+str(b)+')' if b else str(a)

def register(label,m,d,inv):
    text='matrix(['+','.join('['+','.join(map(render,row))+']' for row in m)+'])'
    for op,expected in [('determinant',d),('inverse',inv)]:
        key=label+'-'+op
        commands.append({'id':key,'request':{'operation':'matrix','arguments':{'op':op,'expression':text}}})
        targets[key]=expected

def compare(output,error,key):
    expected=targets[key]
    if expected is None:
        if not error or error['code']!='domain_error' or output is not None:
            raise ValueError('Expected exact singularity, received '+str(error))
        return 0
    if error or output['exact'] is not False:
        raise ValueError('Unexpected error or exactness state: '+str(error))
    ref=[[expected]] if key.endswith('-determinant') else expected
    observed=[[output['value']]] if key.endswith('-determinant') else output['value']['matrix']['_0']['values']
    n=len(ref)
    if len(observed)!=n or any(len(r)!=n for r in observed):
        raise ValueError('Wrong output size')
    for i,row in enumerate(observed):
        for j,value in enumerate(row):
            _,rounded,exact=cell(value)
            wanted=tuple(float(x) for x in ref[i][j])
            if exact or rounded!=wanted or any((x==0)!=(q==0) for x,q in zip(rounded,ref[i][j])):
                raise ValueError(f'({i},{j}) got {rounded}, expected {wanted}')
    return 2*n*n

parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('binary',type=Path)
parser.add_argument('directory',type=Path)
args=parser.parse_args()
args.directory.mkdir(exist_ok=False,parents=True)
binary=args.binary.resolve()
seed=271069
zero,unit,imaginary=(F(0),F(0)),(F(1),F(0)),(F(0),F(1))
rand=random.Random(seed)
targets={};commands=[]
for n in range(2,6):
    for iteration in range(12):
        m=[[component() for _ in range(n)]for _ in range(n)]
        m[0][1]=imaginary
        if iteration%4==0:
            m[-1]=list(m[0])
        d=det(m)
        register(f'mixed-{n}-{iteration}',m,d,None if d==zero else cramer(m,d))
# A = aI + bJ for J made of ones. J^2=nJ; fields are exact.
for n in [6,18,36,47,48,85]:
    a=(F(1),F(-1));b=imaginary
    t=add(a,mul((F(n),F(0)),b));d=t
    for _ in range(n-1):
        d=mul(d,a)
    off=divide((F(0),F(-1)),mul(a,t))
    diag=add(divide(unit,a),off)
    register('rank-one-shift-'+str(n),[[unit if i==j else b for j in range(n)]for i in range(n)],d,
             [[diag if i==j else off for j in range(n)]for i in range(n)])
report=dict(seed=seed,sourceCommit=commit(),sourceFingerprint=source_fingerprint(),version=version(),scriptSHA256=digest(Path(__file__)),
            binarySHA256={n:digest(binary/n)for n in ('axiom','axiom-mcp')},adapter={},requestCount=len(commands),issues=[])
for name in ('CLI','MCP'):
    summary=report['adapter'][name]=dict(checks=[],passed=0,components=0,singular=0)
    with tempfile.TemporaryDirectory() as folder,zipfile.ZipFile(args.directory/(name+'.zip'),'w',zipfile.ZIP_DEFLATED,compresslevel=9) as archive:
        for start in range(0,len(commands),6):
            group=commands[start:start+6]
            received,record,issues=invoke(binary,name,group,Path(folder))
            archive.writestr(str(start)+'.json',json.dumps(record,ensure_ascii=False))
            if issues:report['issues'].extend(issues)
            for item in group:
                key=item['id']
                try:
                    _,output,error,fail=received[key]
                    if fail:raise ValueError(str(fail))
                    count=compare(output,error,key)
                except Exception as e:
                    report['issues'].append([name,key,str(e)[:400]])
                else:
                    summary['checks'].append([key,count])
                    summary['passed']+=1
                    summary['components']+=count
                    if count==0:summary['singular']+=1
    summary['originalTranscriptsSHA256']=digest(args.directory/(name+'.zip'))
report['passed']=not report['issues'] and all(r['passed']==108 for r in report['adapter'].values()) and report['sourceCommit']==commit() and report['sourceFingerprint']==source_fingerprint()
(args.directory/'Results.json').write_text(json.dumps(report,indent=2)+'\n')
print([(k,r['passed'],r['components'],r['singular']) for k,r in report['adapter'].items()],report['issues'][:6],report['passed'])
raise SystemExit(int(not report['passed']))
