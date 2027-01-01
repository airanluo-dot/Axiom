"""Replay existing mathematical references against the actual installed adapters."""
from pathlib import Path
import argparse
import contextlib
from decimal import localcontext
import ctypes
import math
import hashlib
import json
import os
import subprocess
import sys

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'script'))
import test_complex_hyperbolic_reference as hyperbolic
import test_complex_elementary_reference as elementary
import test_linear_algebra_reference as linear
import test_precision_reference as precision
import test_list_control_reference as lists


def actual_requests(directory,cases,target):
    exe='.exe' if os.name=='nt' else ''
    data=[c['request']for c in cases]
    rpc=[dict(jsonrpc='2.0',id=0,method='initialize',params=dict(
            protocolVersion=lists.PROTOCOL,capabilities={},clientInfo=dict(name='AxiomReferences',version='1'))),
         dict(jsonrpc='2.0',method='notifications/initialized')]
    rpc+=[dict(jsonrpc='2.0',id=i,method='tools/call',params=dict(name=row['operation'],arguments=row['arguments']))
          for i,row in enumerate(data,1)]
    def invoke(name,cmd,rows):
        stdin=b''.join((json.dumps(x,ensure_ascii=False)+'\n').encode()for x in rows)
        p=subprocess.run([directory/(name+exe),*cmd],input=stdin,capture_output=True,cwd=directory,timeout=240)
        (target/(name+'.jsonl')).write_bytes(p.stdout)
        if p.returncode or p.stderr.strip():
            raise ValueError(f'{name} exit {p.returncode}: {p.stderr[:400]}')
        return [json.loads(l)for l in p.stdout.splitlines()]
    cli=invoke('axiom',['serve'],data)
    out=invoke('axiom-mcp',[],rpc)
    mcp={row['id']:row for row in out}
    if len(cli)!=len(cases) or len(out)!=len(mcp) or set(mcp)!=set(range(len(cases)+1)):
        raise ValueError('Incomplete or duplicated interface responses')
    if mcp[0]['result']['protocolVersion']!=lists.PROTOCOL:
        raise ValueError('Unexpected MCP protocol')
    return cli,mcp


def verify(case,value,error):
    group=case['group']
    expectation=case['spec']
    if group=='matrix':
        with localcontext() as context:
            context.prec=100
            return linear.check(expectation,value,error,case['fixture'])[1]
    if group=='list':
        return lists.check(expectation,value,error)
    fn=precision.check if group=='precision' else hyperbolic.check_tool
    return [] if fn(expectation,value,error) else ['Outside fixed reference']


def native(library, api, family):
    with os.add_dll_directory(str(library.parent)) if os.name=='nt' else contextlib.nullcontext():
        lib=ctypes.CDLL(str(library))
        call=getattr(lib,'axiom_complex_'+api)
        cases=json.loads(family.FIXTURE.read_bytes())['cases']
        out=ctypes.POINTER(ctypes.c_double)
        call.argtypes=[ctypes.c_int,ctypes.c_double,ctypes.c_double,out,out]
        call.restype=ctypes.c_int
        for case in cases:
            re,im=ctypes.c_double(10),ctypes.c_double(20)
            status=call(family.OPERATIONS.index(case['function']),float(case['input']['real']),
                        float(case['input']['imaginary']),ctypes.byref(re),ctypes.byref(im))
            if 'expectedError'in case:
                code={'division_by_zero':2,'domain_error':2,'unsupported_operation':3}[case['expectedError']]
                valid=status==code and re.value==0 and im.value==0
            else:
                valid=status==0 and hyperbolic.expected_components(case,re.value,im.value)
            yield dict(id=case['id'],family=api,status=status,realHex=re.value.hex(),imaginaryHex=im.value.hex(),passed=valid)
        for index in (0,2,6,8):
            re,im=ctypes.c_double(),ctypes.c_double()
            code=call(index,-0.,-0.,ctypes.byref(re),ctypes.byref(im))
            yield dict(id=api+'-signed-zero-'+family.OPERATIONS[index],status=code,realHex=re.value.hex(),imaginaryHex=im.value.hex(),
                       passed=(not code and re.value==im.value==0 and math.copysign(1,re.value)<0 and math.copysign(1,im.value)<0))


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--native-library',type=Path,help='Also verify an explicitly built shared C ABI on the host')
    parser.add_argument('--bin',type=Path,default=ROOT/'.windows/engine')
    parser.add_argument('--out',type=Path,default=ROOT/'.windows/reports/reference')
    args=parser.parse_args()
    folder=args.bin.resolve()
    dest=args.out.resolve()
    dest.mkdir(exist_ok=True,parents=True)
    report={'commit':subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip(),'fixtures':{},'results':[]}
    cases=[]
    for group,fixture in [('complex',hyperbolic.FIXTURE),('elementary',elementary.FIXTURE),('list',lists.FIXTURE),('precision',precision.FIXTURE),('matrix',linear.FIXTURE)]:
        raw=fixture.read_bytes()
        inputs=json.loads(raw)
        report['fixtures'][group]=hashlib.sha256(raw).hexdigest()
        for spec in inputs['cases']:
            if group in ('complex','elementary') and 'expression' not in spec:
                continue # the direct ABI still exercises signed-zero-only inputs
            request=spec.get('request')or dict(operation='evaluate',arguments={
                k:spec[k]for k in ('expression','digits')if k in spec})
            cases.append(dict(group=group,id=spec['id'],request=request,spec=spec,fixture=inputs))
    cli,mcp=actual_requests(folder,cases,dest)
    for i,(case,reply)in enumerate(zip(cases,cli),1):
        a,e,ai=lists.unpack_cli(reply)
        if case['group']=='matrix' and isinstance(a,list):
            # The protocol wraps a non-object array in structuredContent,
            # while the text block is the unwrapped JSON array.
            tool=mcp[i].get('result',{})
            structured=tool.get('structuredContent',{})
            content=tool.get('content',[])
            b,f,bi=structured.get('result'),None,[]
            if tool.get('isError') is not False or set(structured)!={'result'} or not isinstance(b,list) or \
               len(content)!=1 or content[0].get('type')!='text' or json.loads(content[0]['text'])!=b:
                bi.append('Malformed MCP array response')
        else:
            b,f,bi=lists.unpack_mcp(mcp[i])
        ai+=verify(case,a,e)
        bi+=verify(case,b,f)
        if (a,e)!=(b,f):
            bi+=['CLI and MCP disagree']
        report['results'].append(dict(id=case['id'],group=case['group'],cli=ai,mcp=bi))
    library=args.native_library
    if library is None and os.name=='nt' and os.environ.get('PROCESSOR_ARCHITECTURE','').lower()=='amd64':
        library=folder/'AxiomNative.dll'
    if library:
        library=library.resolve()
        report['nativeLibrarySHA256']=hashlib.sha256(library.read_bytes()).hexdigest()
        report['native']=list(native(library,'hyperbolic',hyperbolic))+list(native(library,'elementary',elementary))
    failed=[r['id']for r in report['results']if r['cli'] or r['mcp']]
    failed+=[r['id']for r in report.get('native',[])if not r['passed']]
    report['failed']=failed
    (dest/'Results.json').write_text(json.dumps(report,indent=2)+'\n',encoding='utf-8')
    print(len(cases),'cases through each helper,',len(report.get('native',[])),'native DLL checks including axis signs, failed:',failed)
    if failed:
        raise SystemExit(1)


if __name__=='__main__':
    main()
