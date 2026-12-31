#!/usr/bin/env python3
"""Fixed independent densities via actual structured and expression CLI/MCP calls."""
import argparse
from datetime import datetime, timezone
import json
import math
from pathlib import Path
import platform
import sys
from release_gate import source_fingerprint
from test_exact_geometry_reference import PROTOCOL, decoded_lines, digest, run, unpack_cli
from test_formula_context_reference import git_metadata
from version import ROOT, version

FIXTURE=ROOT/'Docs/ValidationCases/DistributionDensityScaling.json'

def check(output,error,case,expression):
    if error is not None:return ['Unexpected operation error: '+str(error)]
    try:
        actual=output['value']['real']['_0'] if expression else output
        if isinstance(actual,bool) or not isinstance(actual,(int,float)) or not math.isfinite(actual):
            return ['Expected a finite numerical density']
        expected=float(case['expected'])
        if expected==0:return [] if actual==0 else ['Expected correctly underflowed zero or outside-support zero']
        if actual<=0:return ['Representable positive density was lost']
        tolerance=max(abs(expected)*case['relativeTolerance'],case['subnormalULPTolerance']*math.ulp(0.0))
        return [] if abs(actual-expected)<=tolerance else [f'Density {actual!r} differs from independent {expected!r}']
    except (KeyError,TypeError,ValueError):return ['Missing actual numerical density']

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir',type=Path,default=ROOT/'.build/debug')
    parser.add_argument('--output',type=Path,default=ROOT/'artifacts/distribution-density/ReferenceResults.json')
    parser.add_argument('--baseline',action='store_true')
    args=parser.parse_args();binary=args.binary_dir.resolve()
    cases=json.loads(FIXTURE.read_text())['cases'];jobs=[]
    for case in cases:
        jobs.append((case,False,{'operation':'distribution','arguments':case['arguments']}))
        jobs.append((case,True,{'operation':'evaluate','arguments':{'expression':case['expression']}}))
    receipt={'schemaVersion':1,'recordedAt':datetime.now(timezone.utc).isoformat(),
             'sourceCommit':git_metadata('rev-parse','HEAD'),'sourceFingerprint':source_fingerprint(),
             'worktreeChanges':git_metadata('status','--porcelain').splitlines(),'platform':platform.platform(),
             'fixture':str(FIXTURE.relative_to(ROOT)),'fixtureSHA256':digest(FIXTURE),
             'binaryDirectory':str(binary),'binarySHA256':{},'baselineOnly':args.baseline,
             'caseCount':len(cases),'entryPointsPerCase':2,'results':[],'transcripts':{},'verificationIssues':[],
             'scope':'Independent fixed density values only; not all distributions or full native product acceptance.'}
    try:
        receipt['binarySHA256']={name:digest(binary/name) for name in ['axiom','axiom-mcp']}
        ver=run([binary/'axiom','--version']);receipt['transcripts']['version']=ver
        versions,issues=decoded_lines(ver,'CLI version');receipt['verificationIssues']+=issues
        if len(versions)!=1:raise ValueError('Expected exactly one actual version')
        receipt['version']=versions[0];expected_version=version()
        if not args.baseline and (versions[0]['version']!=expected_version['semver'] or str(versions[0]['build'])!=str(expected_version['build'])):
            raise ValueError('Actual executable version differs from source')
        requests=[job[2] for job in jobs]
        cli=run([binary/'axiom','serve'],''.join(json.dumps(q)+'\n' for q in requests));receipt['transcripts']['CLI']=cli
        first,issues=decoded_lines(cli,'CLI');receipt['verificationIssues']+=issues
        messages=[{'jsonrpc':'2.0','id':'initialize','method':'initialize','params':{'protocolVersion':PROTOCOL,'capabilities':{},'clientInfo':{'name':'density-reference','version':'1'}}},
                  {'jsonrpc':'2.0','method':'notifications/initialized'}]
        messages += [{'jsonrpc':'2.0','id':str(i),'method':'tools/call','params':{'name':q['operation'],'arguments':q['arguments']}} for i,q in enumerate(requests)]
        mcp=run([binary/'axiom-mcp'],''.join(json.dumps(q)+'\n' for q in messages));receipt['transcripts']['MCP']=mcp
        second,issues=decoded_lines(mcp,'MCP');receipt['verificationIssues']+=issues
        by_id={item.get('id'):item for item in second}
        if len(first)!=len(jobs) or len(second)!=len(jobs)+1 or len(by_id)!=len(second):raise ValueError('Missing/duplicate protocol response')
        if by_id['initialize']['result']['serverInfo']['version']!=expected_version['semver'] and not args.baseline:
            raise ValueError('MCP server version differs')
        for i,(case,expression,request) in enumerate(jobs):
            output,error,one=unpack_cli(first[i]);one+=check(output,error,case,expression)
            tool=by_id[str(i)].get('result',{});two=[];other=None;other_error=None
            try:
                if type(tool.get('isError')) is not bool:raise ValueError('MCP isError missing')
                structured=tool['structuredContent']
                if tool['isError']:other_error=structured['error']
                else:other=structured if expression else structured['result']
                content=tool['content']
                if len(content)!=1 or content[0]['type']!='text' or json.loads(content[0]['text'])!=(other_error if tool['isError'] else other):
                    two.append('MCP text/structured result differ')
            except (KeyError,TypeError,ValueError,IndexError) as exc:two.append('Malformed MCP result: '+str(exc))
            two+=check(other,other_error,case,expression)
            if output!=other or error!=other_error:two.append('Actual CLI/MCP outputs differ')
            receipt['results'].append({'id':case['id']+('-expression' if expression else '-structured'),'request':request,
                'expected':case['expected'],'cli':first[i],'mcp':by_id[str(i)],'cliPassed':not one,'mcpPassed':not two,'cliIssues':one,'mcpIssues':two})
    except Exception as exc:receipt['verificationIssues'].append(type(exc).__name__+': '+str(exc))
    if source_fingerprint()!=receipt['sourceFingerprint']:receipt['verificationIssues'].append('Source changed during measurement')
    if any(digest(binary/name)!=sha for name,sha in receipt['binarySHA256'].items()):receipt['verificationIssues'].append('Binary changed during measurement')
    receipt['cliPassed']=sum(item['cliPassed'] for item in receipt['results']);receipt['mcpPassed']=sum(item['mcpPassed'] for item in receipt['results'])
    receipt['failedCases']=[item['id'] for item in receipt['results'] if not item['cliPassed'] or not item['mcpPassed']]
    receipt['passed']=not receipt['verificationIssues'] and not receipt['failedCases'] and len(receipt['results'])==len(jobs)
    args.output.parent.mkdir(parents=True,exist_ok=True);args.output.write_text(json.dumps(receipt,indent=2,allow_nan=False)+'\n')
    print(json.dumps({key:receipt[key] for key in ['passed','caseCount','entryPointsPerCase','cliPassed','mcpPassed','failedCases','verificationIssues']}))
    return 0 if receipt['passed'] else 1

if __name__=='__main__':sys.exit(main())
