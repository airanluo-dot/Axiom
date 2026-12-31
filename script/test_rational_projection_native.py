#!/usr/bin/env python3
"""Exercise the real general and retained local rational-projection C ABIs."""
import argparse
import ctypes
from datetime import datetime, timezone
import hashlib
import json
import math
from pathlib import Path
import platform
import shutil
import subprocess
import sys

from test_formula_context_reference import git_metadata
from version import ROOT
from segment_length_reference import verify_segment_residuals

FIXTURE = ROOT/'Tests/Fixtures/rational-projection-reference.json'


def digest(path): return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--native-prefix', type=Path, default=ROOT/'.native-math')
    parser.add_argument('--output', type=Path, default=ROOT/'artifacts/rational-projection-native')
    args = parser.parse_args()
    prefix, output = args.native_prefix.resolve(), args.output.resolve()
    if output == prefix or prefix in output.parents: parser.error('Output cannot modify native dependencies')
    output.mkdir(parents=True, exist_ok=True)
    sources = [ROOT/'Sources/CNativeMath'/name for name in ['RationalProjection.cpp','Decimal.cpp',
                'include/AxiomRationalProjection.h','include/AxiomDecimal.h']]
    sources.append(ROOT/"script/segment_length_reference.py")
    result = {'schemaVersion':1,'startedAt':datetime.now(timezone.utc).isoformat(),
              'sourceCommit':git_metadata('rev-parse','HEAD'),'worktreeChanges':git_metadata('status','--porcelain').splitlines(),
              'system':platform.system(),'architecture':platform.machine(),'sources':{str(p.relative_to(ROOT)):digest(p) for p in sources},
              'fixtureSHA256':digest(FIXTURE),'nativeLibrarySHA256':{},'results':[],'verificationIssues':[],
              'swiftWasRun':False,'scope':'Fixed native rational projection and whole-function rounding, exact input and resource/status contracts. No Mac or complete product acceptance is inferred.'}
    try:
        suffix = '.dylib' if platform.system()=='Darwin' else '.so'
        libraries = [(prefix/'lib'/('lib'+name+suffix)).resolve() for name in ['gmp','mpfr']]
        result['nativeLibrarySHA256'] = {str(p):digest(p) for p in libraries}
        library = output/('libAxiomRationalProjection'+suffix)
        shared_flag = '-dynamiclib' if platform.system() == 'Darwin' else '-shared'
        command = [shutil.which('c++') or 'c++','-std=c++17','-O2','-fPIC',shared_flag,'-Wall','-Wextra','-Werror',
                   str(sources[0]),str(sources[1]),'-I'+str(ROOT/'Sources/CNativeMath/include'),'-I'+str(prefix/'include'),
                   '-L'+str(prefix/'lib'),'-Wl,-rpath,'+str(prefix/'lib'),'-lmpfr','-lgmp','-o',str(library)]
        if platform.system()=='Darwin':command[1:1]=['-arch','arm64','-mmacosx-version-min=27.0']
        built=subprocess.run(command,capture_output=True,text=True,timeout=180)
        result['compiler']={'argv':command,'exitCode':built.returncode,'stdout':built.stdout,'stderr':built.stderr}
        if built.returncode:raise RuntimeError('Product C++ sources did not compile')
        result['binarySHA256']=digest(library)
        native=ctypes.CDLL(str(library))
        class Origin(ctypes.Structure):
            _fields_=[('path',ctypes.c_char_p),('base',ctypes.c_void_p),('symbol',ctypes.c_char_p),('address',ctypes.c_void_p)]
        dladdr=ctypes.CDLL(None).dladdr;dladdr.argtypes=[ctypes.c_void_p,ctypes.POINTER(Origin)];dladdr.restype=ctypes.c_int
        result['loadedNativeSymbols']={}
        for name,expected in zip(['__gmpq_canonicalize','mpfr_set_q'],libraries):
            info=Origin()
            if not dladdr(ctypes.cast(getattr(native,name),ctypes.c_void_p),ctypes.byref(info)) or not info.path:
                raise RuntimeError('Missing loaded symbol origin: '+name)
            actual=Path(info.path.decode()).resolve()
            result['loadedNativeSymbols'][name]={'path':str(actual),'sha256':digest(actual)}
            if actual!=expected:raise RuntimeError('Native symbol resolved outside the selected installation')
        call=native.axiom_rational_project_binary64
        call.argtypes=[ctypes.c_char_p,ctypes.c_char_p,ctypes.c_size_t,ctypes.c_char_p,ctypes.c_size_t,
                       ctypes.c_int32,ctypes.c_uint32,ctypes.POINTER(ctypes.c_double),ctypes.POINTER(ctypes.c_uint32)]
        call.restype=ctypes.c_int
        def summary(text):
            if text is None:return None
            if len(text)<8192:return text.decode('ascii','backslashreplace')
            return {'bytes':len(text),'sha256':hashlib.sha256(text).hexdigest(),'first32':text[:32].decode(),'last32':text[-32:].decode()}
        def record(identifier, operation, numerator, denominator, expected_status=0, expected_hex=None,
                   degrees=0, maximum=1048576, null_output=False, null_precision=False):
            op=operation.encode() if operation is not None else None
            n=numerator.encode() if isinstance(numerator,str) else numerator
            d=denominator.encode() if isinstance(denominator,str) else denominator
            value=ctypes.c_double(123); precision=ctypes.c_uint32(99)
            status=call(op,n,len(n) if n is not None else 1,d,len(d) if d is not None else 1,degrees,maximum,
                        None if null_output else ctypes.byref(value),None if null_precision else ctypes.byref(precision))
            actual_hex=None if null_output else value.value.hex()
            valid=status==expected_status and (expected_hex is None or actual_hex==expected_hex)
            if status!=0 and not null_output:valid=valid and value.value==0
            result['results'].append({'id':identifier,'operation':operation,'numerator':summary(n),'denominator':summary(d),
                                      'degrees':degrees,'maximumPrecision':maximum,'status':status,'expectedStatus':expected_status,
                                      'hex':actual_hex,'expectedHex':expected_hex,'workingPrecision':None if null_precision else precision.value,'passed':valid})
        for case in json.loads(FIXTURE.read_text())['nativeCases']:
            record(case['id'],case['operation'],case['numerator'],case['denominator'],expected_hex=case['expectedHex'],degrees=int(case['degrees']))
        max_n='1'+'0'*99998+'1';max_d='1'+'0'*99998+'3'
        record('maximum-positive-digits','identity',max_n,max_d,expected_hex='0x1.0000000000000p+0')
        record('maximum-negative-digits-plus-sign','identity','-'+max_n,'+'+max_d,expected_hex='-0x1.0000000000000p+0')
        failures=[('null-operation',None,'1','1',1),('null-numerator','identity',None,'1',1),
                  ('empty-numerator','identity','','1',1),('embedded-nul','identity',b'1\0','1',1),
                  ('sign-only','identity','-','1',1),('fraction-token','identity','1/2','1',1),
                  ('zero-denominator','identity','1','0',2),('negative-denominator','identity','1','-1',2),
                  ('negative-sqrt','sqrt','-1','1',2),('zero-log','log','0','1',2),
                  ('outside-acos','acos','100000000000000000001','100000000000000000000',2),
                  ('atanh-endpoint','atanh','-1','1',2),('outside-acosh','acosh','1','2',2),
                  ('unknown-operation','unknown','1','1',7),('too-many-digits','identity','1'+'0'*100000,'1',3)]
        for identifier,op,n,d,status in failures:record(identifier,op,n,d,status)
        record('invalid-degree-mode','identity','1','1',1,degrees=1)
        record('invalid-precision-budget','identity','1','1',1,maximum=129)
        record('precision-budget-exhausted','log','1'+'0'*299+'1','1'+'0'*300,8,maximum=128)
        record('null-output','identity','1','1',1,null_output=True)
        record('null-working-precision','identity','1','1',1,null_precision=True)
        # The existing local ABI still rejects the very same >4096-byte input.
        local=native.axiom_rational_binary64
        local.argtypes=[ctypes.c_char_p,ctypes.c_size_t,ctypes.c_char_p,ctypes.c_size_t,ctypes.c_int32,ctypes.POINTER(ctypes.c_double)]
        local.restype=ctypes.c_int
        n=('1'+'0'*4999+'1').encode();d=('1'+'0'*4999+'3').encode();value=ctypes.c_double(123)
        status=local(n,len(n),d,len(d),0,ctypes.byref(value))
        result['results'].append({'id':'old-local-4096-byte-contract','status':status,'value':value.value,'passed':status==3 and value.value==0})
        flags_save=native.mpfr_flags_save;flags_save.restype=ctypes.c_uint32
        flags_set=native.mpfr_flags_set;flags_set.argtypes=[ctypes.c_uint32]
        flags_restore=native.mpfr_flags_restore;flags_restore.argtypes=[ctypes.c_uint32,ctypes.c_uint32]
        before=flags_save()
        try:
            flags_set(5);marked=flags_save()
            record('flags-preserved-call','log','2','1',expected_hex=math.log(2).hex())
            after=flags_save()
            result['results'].append({'id':'mpfr-flags-restored','before':marked,'after':after,'passed':after==marked})
        finally:flags_restore(before,63)
        result['segmentResiduals'] = verify_segment_residuals(native)
        if not result['segmentResiduals']['passed']:
            result['verificationIssues'].append('Independent segment length residual comparisons failed')
    except Exception as error:result['verificationIssues'].append(type(error).__name__+': '+str(error))
    finally:
        result['sourcesAfter']={str(p.relative_to(ROOT)):digest(p) for p in sources}
        result['nativeLibrarySHA256After']={p:digest(Path(p)) for p in result['nativeLibrarySHA256']}
        if result['sourcesAfter']!=result['sources'] or result['nativeLibrarySHA256After']!=result['nativeLibrarySHA256']:
            result['verificationIssues'].append('Sources or dependencies changed during verification')
        result['caseCount']=len(result['results']);result['passedCount']=sum(c['passed'] for c in result['results'])
        result['passed']=not result['verificationIssues'] and result['caseCount']==61 and result['passedCount']==result['caseCount']
        result['finishedAt']=datetime.now(timezone.utc).isoformat()
        (output/'Results.json').write_text(json.dumps(result,indent=2)+'\n')
    print(f"Native rational projection: {result['passedCount']}/{result['caseCount']}; {output/'Results.json'}")
    if not result['passed']:print(result['verificationIssues']+[c['id'] for c in result['results'] if not c['passed']],file=sys.stderr)
    return 0 if result['passed'] else 1


if __name__=='__main__':sys.exit(main())
