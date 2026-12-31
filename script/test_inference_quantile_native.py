#!/usr/bin/env python3
"""Test inverse probability projections and unrounded adjacent-midpoint comparisons."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import ctypes as c
from datetime import datetime, timezone
import json
import math
from pathlib import Path
import platform
import struct

from test_exact_geometry_reference import digest
from test_formula_context_reference import git_metadata
from test_inference_native import origins
from test_inference_quantile_reference import FIXTURE
from version import ROOT


def main():
    suffix='.dylib' if platform.system()=='Darwin' else '.so'
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--library',type=Path,default=ROOT/'artifacts/native-math'/('libAxiomNativeTests'+suffix))
    parser.add_argument('--native-prefix',type=Path,default=ROOT/'.native-math')
    parser.add_argument('--output',type=Path,default=ROOT/'artifacts/inference-quantiles/NativeResults.json')
    args=parser.parse_args()
    path=args.library.resolve()
    result={'schemaVersion':1,'startedAt':datetime.now(timezone.utc).isoformat(),
            'sourceCommit':git_metadata('rev-parse','HEAD'),'worktreeChanges':git_metadata('status','--porcelain').splitlines(),
            'system':platform.system(),'architecture':platform.machine(),'fixtureSHA256':digest(FIXTURE),
            'sources':{str(p.relative_to(ROOT)):digest(p) for p in [ROOT/'Sources/CNativeMath/InferenceTails.cpp',
                                                                  ROOT/'Sources/CNativeMath/include/AxiomInferenceTails.h']},
            'library':str(path),'results':[],'boundaries':[],'concurrent':[],'verificationIssues':[],
            'scope':'Direct native inverse laws and midpoint order, independent of Swift selection and transport.'}
    try:
        result['librarySHA256']=digest(path)
        library=c.CDLL(str(path))
        result['loadedImages']=origins(library,args.native_prefix,suffix)
        special=library.axiom_inference_special_quantile
        order=library.axiom_inference_quantile_order
        prefix=[c.c_int32]+[c.c_double]*4
        special.argtypes=prefix+[c.POINTER(c.c_double),c.POINTER(c.c_uint32)]
        order.argtypes=prefix+[c.c_double,c.c_double,c.POINTER(c.c_int32),c.POINTER(c.c_uint32)]

        def check(row):
            attrs=(1 if row['family']=='t' else 2,row['p'],row['df'],row['location'],row['scale'])
            bits=c.c_uint32(0)
            if row['df'] in [1,2]:
                value=c.c_double(123)
                status=special(*attrs,c.byref(value),c.byref(bits))
                expected=row['expected'].get('binary64Hex','-inf')
                passed=status==0 and expected==value.value.hex()
                return {'id':row['id'],'status':status,'actualHex':value.value.hex(),
                        'expectedHex':expected,'precision':bits.value,'passed':passed}
            target=float.fromhex(row['expected']['binary64Hex'])
            previous=math.nextafter(target,-math.inf)
            following=math.nextafter(target,math.inf)
            if target==0 and row['family']=='chiSquare':
                previous=0
            even=struct.unpack('Q',struct.pack('d',target))[0]%2==0
            flags=[]
            for low,high,sign in [(previous,target,-1),(target,following,1)]:
                value=c.c_int32(123)
                status=order(*attrs,low,high,c.byref(value),c.byref(bits))
                flags.append({'a':low.hex(),'b':high.hex(),'status':status,'order':value.value,'expectedOrder':sign,
                              'precision':bits.value,'passed':status==0 and (value.value==sign or (value.value==0 and even))})
            return {'id':row['id'],'midpoints':flags,'passed':all(item['passed'] for item in flags)}

        rows=[row for row in json.loads(FIXTURE.read_text())['cases']
              if row['request']['operation']=='distribution' and 0<row['p']<1]
        result['results']=[check(row) for row in rows]
        for label,attrs,x,y,expected in [
            ('invalid-family',(0,.5,2,0,1),0.,0.,1),
            ('negative-probability',(1,-.1,2,0,1),0.,0.,2),
            ('unbounded-endpoint',(1,1.,3,0,1),0.,0.,2),
            ('invalid-scale',(1,.9,3,0,0),0.,0.,2),
            ('invalid-location',(1,.9,3,math.nan,1),0.,0.,1),
            ('invalid-df',(1,.9,-1,0,1),0.,0.,2),
            ('invalid-chi-location',(2,.5,3,1,1),0.,0.,1),
            ('invalid-chi-scale',(2,.5,3,0,2),0.,0.,1),
            ('negative-chi-coordinate',(2,.7,3,0,1),-1.,0.,2),
            ('inverted-interval',(1,.8,4,0,1),1.,0.,1),
            ('infinite-interval',(1,.6,3,0,1),0.,math.inf,1),
            ('chi-budget',(2,.8,1025,0,1),0.,1.,3),
            ('student-budget',(1,.8,1e20,0,1),0.,1.,3)]:
            direction=c.c_int32(123)
            bits=c.c_uint32(999)
            status=order(*attrs,x,y,c.byref(direction),c.byref(bits))
            result['boundaries'].append({'id':label,'status':status,'expectedStatus':expected,
                                          'passed':status==expected and bits.value==0 and direction.value==0})
        for df,expected in [(0,2),(3,7)]:
            value,bits=c.c_double(123),c.c_uint32(999)
            status=special(1,.75,df,0,1,c.byref(value),c.byref(bits))
            result['boundaries'].append({'id':'closed-df-'+str(df),'status':status,'expectedStatus':expected,
                                          'passed':status==expected and bits.value==0 and value.value==0})
        with ThreadPoolExecutor(max_workers=4) as pool:
            result['concurrent']=list(pool.map(check,rows))
        if digest(path)!=result['librarySHA256'] or digest(FIXTURE)!=result['fixtureSHA256']:
            result['verificationIssues'].append('Loaded library or fixed references changed')
    except (ValueError,KeyError,OSError,AttributeError,RuntimeError) as exc:
        result['verificationIssues'].append(str(exc))
    groups=['results','boundaries','concurrent']
    result['passed']=not result['verificationIssues'] and all(
        result[key] and all(row['passed'] for row in result[key]) for key in groups)
    result['finishedAt']=datetime.now(timezone.utc).isoformat()
    args.output.parent.mkdir(parents=True,exist_ok=True)
    args.output.write_text(json.dumps(result,indent=2,allow_nan=False)+'\n')
    print(json.dumps({'passed':result['passed'],'verificationIssues':result['verificationIssues'],
                      **{key:sum(row['passed'] for row in result[key]) for key in groups}}))
    return 0 if result['passed'] else 1


if __name__=='__main__':
    raise SystemExit(main())
