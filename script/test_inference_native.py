#!/usr/bin/env python3
"""Call the actual inference ABI built by script/test_native_math.py."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import ctypes as c
from datetime import datetime, timezone
import json
import math
from pathlib import Path
import platform

from test_exact_geometry_reference import digest
from test_formula_context_reference import git_metadata
from test_inference_reference import FIXTURE
from version import ROOT


def origins(library, prefix, suffix):
    class Image(c.Structure):
        _fields_=[('filename',c.c_char_p),('base',c.c_void_p),('symbol',c.c_char_p),('address',c.c_void_p)]
    addr=c.CDLL(None).dladdr
    addr.argtypes=[c.c_void_p,c.POINTER(Image)]
    addr.restype=c.c_int
    loaded={}
    for symbol in ('arb_hypgeom_beta_lower','arb_hypgeom_gamma_lower','arb_hypgeom_gamma_upper',
                   'arb_get_interval_mpfr','mpfr_get_d'):
        info=Image()
        if not addr(c.cast(getattr(library,symbol),c.c_void_p),c.byref(info)) or not info.filename:
            raise RuntimeError('Cannot identify loaded image for '+symbol)
        actual=Path(info.filename.decode()).resolve()
        target='mpfr' if symbol.startswith('mpfr') else 'flint'
        if actual!=(prefix/'lib'/('lib'+target+suffix)).resolve():
            raise RuntimeError('Unexpected native image for '+symbol+': '+str(actual))
        loaded[symbol]={'path':str(actual),'sha256':digest(actual)}
    return loaded


def main():
    suffix='.dylib' if platform.system()=='Darwin' else '.so'
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--library',type=Path,default=ROOT/'artifacts/native-math'/('libAxiomNativeTests'+suffix))
    parser.add_argument('--native-prefix',type=Path,default=ROOT/'.native-math')
    parser.add_argument('--output',type=Path,default=ROOT/'artifacts/inference/NativeResults.json')
    args=parser.parse_args()
    path=args.library.resolve()
    receipt={'schemaVersion':1,'sourceCommit':git_metadata('rev-parse','HEAD'),
             'worktreeChanges':git_metadata('status','--porcelain').splitlines(),
             'startedAt':datetime.now(timezone.utc).isoformat(),'system':platform.system(),
             'architecture':platform.machine(),'library':str(path),'fixtureSHA256':digest(FIXTURE),
             'sourceSHA256':{str(item.relative_to(ROOT)):digest(item) for item in [
               ROOT/'Sources/CNativeMath/InferenceTails.cpp', ROOT/'Sources/CNativeMath/include/AxiomInferenceTails.h']},
             'results':[],'boundaries':[],'concurrent':[],'verificationIssues':[],
             'scope':'Actual native probability C ABI with installed FLINT/Arb and MPFR. Swift and UI are separate.'}
    try:
        receipt['librarySHA256']=digest(path)
        library=c.CDLL(str(path))
        receipt['loadedImages']=origins(library,args.native_prefix,suffix)
        call=library.axiom_inference_probability_binary64
        call.argtypes=[c.c_int32,c.c_double,c.c_double,c.c_int32,c.POINTER(c.c_double),c.POINTER(c.c_uint32)]
        call.restype=c.c_int
        def check(row):
            x, bits=c.c_double(123),c.c_uint32(999)
            status=call(1 if row['family']=='studentT' else 2,row['score'],row['df'],row['side'],c.byref(x),c.byref(bits))
            expected_bits=(0,) if row['score']==0 else (128,256,512,1024,2048,4096)
            return {**row,'status':status,'actualHex':x.value.hex(),'precision':bits.value,
                    'passed':status==0 and x.value.hex()==row['hex'] and bits.value in expected_bits}
        rows=json.loads(FIXTURE.read_text())['nativeCases']
        if not rows: raise ValueError('No independent inference probability references')
        for op in ('mpfr_get_emin','mpfr_get_emax','mpfr_get_default_prec'):
            getattr(library,op).restype=c.c_long
        library.mpfr_flags_save.restype=c.c_uint
        library.mpfr_flags_restore.argtypes=[c.c_uint,c.c_uint]
        def environment():
            return {'minimum':library.mpfr_get_emin(),'maximum':library.mpfr_get_emax(),
                    'precision':library.mpfr_get_default_prec(),'flags':library.mpfr_flags_save()}
        saved=library.mpfr_flags_save()
        try:
            library.mpfr_clear_flags()
            library.mpfr_set_inexflag()
            receipt['environmentBefore']=environment()
            receipt['results']=[check(row) for row in rows]
            receipt['environmentAfter']=environment()
            if receipt['environmentAfter']!=receipt['environmentBefore']:
                receipt['verificationIssues'].append('Inference calls changed MPFR flags, precision or exponents')
        finally:
            library.mpfr_flags_restore(saved,c.c_uint(-1).value)
        for label,family,score,df,side,expected in [
            ('invalid-family',0,1,1,0,1),('invalid-side',1,0,1,-1,1),('invalid-chi-side',2,1,1,2,1),
            ('invalid-df',1,1,0,0,2),('invalid-chi-score',2,-1,1,1,2),
            ('nonfinite-df',1,1,math.inf,0,1),('nonfinite-score',1,math.nan,1,0,1),
            ('chi-work-limit',2,10000,10000,0,3),('student-work-limit',1,39,1e20,2,3),
            ('null-value',1,1,1,2,1),('null-bits',1,1,1,2,1)]:
            x,bits=c.c_double(123),c.c_uint32(999)
            status=call(family,score,df,side,None if label=='null-value' else c.byref(x),
                        None if label=='null-bits' else c.byref(bits))
            good=status==expected and (label=='null-value' or x.value==0) and (label=='null-bits' or bits.value==0)
            receipt['boundaries'].append({'case':label,'status':status,'expected':expected,'passed':good})
        with ThreadPoolExecutor(max_workers=4) as pool:
            receipt['concurrent']=list(pool.map(check,rows))
        if digest(path)!=receipt['librarySHA256'] or digest(FIXTURE)!=receipt['fixtureSHA256']:
            receipt['verificationIssues'].append('Native test library or references changed during validation')
    except (ValueError,KeyError,RuntimeError,OSError,AttributeError) as error:
        receipt['verificationIssues'].append(str(error))
    groups=('results','boundaries','concurrent')
    receipt['passed']=not receipt['verificationIssues'] and all(
        receipt[group] and all(row['passed'] for row in receipt[group]) for group in groups)
    receipt['finishedAt']=datetime.now(timezone.utc).isoformat()
    args.output.parent.mkdir(parents=True,exist_ok=True)
    args.output.write_text(json.dumps(receipt,indent=2,allow_nan=False)+'\n')
    print(json.dumps({'passed':receipt['passed'],'verificationIssues':receipt['verificationIssues'],
                      **{group:sum(row['passed'] for row in receipt[group]) for group in groups}}))
    return 0 if receipt['passed'] else 1


if __name__=='__main__':
    raise SystemExit(main())
