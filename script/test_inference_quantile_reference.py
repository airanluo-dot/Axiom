#!/usr/bin/env python3
"""Independent Student t and chi-square quantiles through actual executable protocols."""
import argparse
from datetime import datetime, timezone
import json
import math
from pathlib import Path
import platform

from release_gate import source_fingerprint
from test_arc_intersections_reference import exchange
from test_exact_geometry_reference import decoded_lines, digest, run, unpack_cli
from test_formula_context_reference import git_metadata
from test_list_control_reference import adjacent_resources
from test_normal_tail_reference import unpack_tool
from version import ROOT, version

FIXTURE=ROOT/'Docs/ValidationCases/InferenceQuantiles.json'


def decode(text):
    # JSON integer spelling "-0" still carries the sign of a binary64 result.
    return json.loads(text,parse_int=lambda raw: -0.0 if raw=='-0' else int(raw))


def check(row,value,error):
    expected=row['expected']
    if 'error' in expected:
        return [] if error and error.get('code')==expected['error'] and error.get('message') else ['Expected an explicit range/domain error']
    if error:
        return ['Unexpected error: '+str(error)]
    if row['request']['operation']=='evaluate':
        try:
            if value.get('exact') is not False or not value.get('text'):
                return ['Incorrect formula exactness or absent text']
            value=value['value']['real']['_0']
        except (KeyError,TypeError,AttributeError):
            return ['Missing typed real quantile']
    if type(value) not in (float,int) or not math.isfinite(value):
        return ['Expected a finite scalar quantile']
    actual=float(value).hex()
    return [] if actual==expected['binary64Hex'] else ['Expected '+expected['binary64Hex']+', got '+actual]


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir',type=Path,default=ROOT/'.build/debug')
    parser.add_argument('--output',type=Path,default=ROOT/'artifacts/inference-quantiles/ReferenceResults.json')
    parser.add_argument('--baseline',action='store_true')
    args=parser.parse_args()
    binary=args.binary_dir.resolve()

    def inputs():
        return {'sourceFingerprint':source_fingerprint(),'fixtureSHA256':digest(FIXTURE),
                'binarySHA256':{name:digest(binary/name) for name in ('axiom','axiom-mcp')},
                'resourceSHA256':adjacent_resources(binary)}

    rows=json.loads(FIXTURE.read_text())['cases']
    if not rows or len(rows)!=len({row['id'] for row in rows}):
        raise ValueError('Missing or duplicate quantile cases')
    receipt={'schemaVersion':1,'sourceCommit':git_metadata('rev-parse','HEAD'),
             'startedAt':datetime.now(timezone.utc).isoformat(),
             'worktreeChanges':git_metadata('status','--porcelain').splitlines(),
             'system':platform.system(),'architecture':platform.machine(),'inputs':inputs(),
             'scope':'Actual Student t / chi-square helper checks, 0 ULP including signed underflow. No UI acceptance.',
             'baselineOnly':args.baseline,'caseCount':len(rows),'transcripts':{},'results':[],'verificationIssues':[]}
    if args.baseline:
        commit,fingerprint,*entries=(binary/'source.txt').read_text().splitlines()
        receipt['frozenBinarySource']={'sourceCommit':commit,'sourceFingerprint':fingerprint}
        if {Path(item.split()[1]).name:item.split()[0] for item in entries}!=receipt['inputs']['binarySHA256']:
            raise ValueError('Frozen executable hash mismatch')
    try:
        vr=run([binary/'axiom','--version'])
        receipt['transcripts']['version']=vr
        versions,issues=decoded_lines(vr,'version')
        receipt['verificationIssues']+=issues
        if len(versions)!=1: raise ValueError('Expected one helper version')
        actual=receipt['version']=versions[0]
        if not args.baseline and (actual['version']!=version()['semver'] or actual['build']!=str(version()['build'])):
            receipt['verificationIssues'].append('Helper resources differ from canonical version')
        exchange(binary,[(row['id'],row['request']) for row in rows],'quantiles',receipt,{'semver':actual['version']})
        wire=receipt['transcripts']['quantiles']
        cli=[decode(line) for line in wire['cli']['stdout'].splitlines()]
        mcp={v['id']:v for v in map(decode,wire['mcp']['stdout'].splitlines())}
        for row,one in zip(rows,cli):
            scalar=row['request']['operation']=='distribution'
            two=mcp[row['id']]
            x,e,left=unpack_cli(one)
            y,f,right=unpack_tool(two,scalar)
            left+=check(row,x,e)
            right+=check(row,y,f)
            if f is None:
                text=decode(two['result']['content'][0]['text'])
                right+=['MCP text: '+problem for problem in check(row,text,None)]
            if x!=y or e!=f: right.append('CLI and MCP differ')
            receipt['results'].append({**row,'cliPassed':not left,'mcpPassed':not right,
                                       'cliIssues':left,'mcpIssues':right})
    except (ValueError,KeyError,TypeError,AttributeError,ArithmeticError,IndexError) as error:
        receipt['verificationIssues'].append(str(error))
    if inputs()!=receipt['inputs']:receipt['verificationIssues'].append('Inputs changed during verification')
    receipt['cliPassed']=sum(r['cliPassed'] for r in receipt['results'])
    receipt['mcpPassed']=sum(r['mcpPassed'] for r in receipt['results'])
    receipt['passed']=not receipt['verificationIssues'] and receipt['cliPassed']==receipt['mcpPassed']==len(rows)
    receipt['finishedAt']=datetime.now(timezone.utc).isoformat()
    args.output.parent.mkdir(parents=True,exist_ok=True)
    args.output.write_text(json.dumps(receipt,indent=2,allow_nan=False)+'\n')
    print(json.dumps({k:receipt[k] for k in ['caseCount','cliPassed','mcpPassed','verificationIssues','passed']}))
    return 0 if receipt['passed'] else 1


if __name__=='__main__':
    raise SystemExit(main())
