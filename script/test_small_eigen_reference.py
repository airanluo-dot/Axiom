#!/usr/bin/env python3
"""Actual CLI/MCP 2×2 eigen checks; never compile Swift or substitute outputs."""
import argparse
from datetime import datetime, timezone
from decimal import Decimal, localcontext
import itertools
import json
import math
from pathlib import Path
import platform

from release_gate import source_fingerprint
from test_exact_geometry_reference import PROTOCOL, decoded_lines, digest, run, unpack_cli, unpack_mcp
from test_formula_context_reference import git_metadata
from test_list_control_reference import adjacent_resources
from version import ROOT, version

FIXTURE=ROOT/'Docs/ValidationCases/SmallEigen.json'


def numeric(value):
    if isinstance(value,bool) or not isinstance(value,(int,float)) or not math.isfinite(value):
        raise ValueError('Expected a finite numerical component')
    return Decimal.from_float(float(value))


def check(case, output, error, fixture):
    issues, observations=[],{}
    if case.get('expectedError'):
        if error is None or error.get('code')!=case['expectedError']:
            issues.append('Expected explicit unrepresentable-range error')
        elif case['expectedMessageContains'] not in error.get('message',''):
            issues.append('The error does not identify binary64 range loss')
        return issues,observations
    if error is not None: return ['Unexpected operation error: '+json.dumps(error)],observations
    try:
        roots=output['eigenvalues']; vectors=output['eigenvectors']
        if len(roots)!=2 or len(vectors)!=2 or any(len(row)!=2 for row in vectors):
            raise ValueError('Expected two roots and a 2×2 column-vector matrix')
        expected=[(float(item['real']),float(item['imaginary'])) for item in case['expectedEigenvalues']]
        actual=[(float(item['real']),float(item['imaginary'])) for item in roots]
        if not any(actual==list(order) for order in itertools.permutations(expected)):
            issues.append('A root differs from its independent correctly rounded reference (0 ULP tolerance)')
        matrix=[[numeric(value) for value in row] for row in case['request']['arguments']['values']]
        matrix_norm=max(sum(map(abs,row)) for row in matrix)
        maximum=Decimal(0); relative=Decimal(0); norm_error=Decimal(0)
        for column in range(2):
            lr,li=numeric(roots[column]['real']),numeric(roots[column]['imaginary'])
            real=[numeric(vectors[row][column]['real']) for row in range(2)]
            imaginary=[numeric(vectors[row][column]['imaginary']) for row in range(2)]
            squared_norm=sum(real[row]**2+imaginary[row]**2 for row in range(2))
            norm_error=max(norm_error,abs(squared_norm-1))
            vector_norm=max(abs(real[row])+abs(imaginary[row]) for row in range(2))
            denominator=(matrix_norm+abs(lr)+abs(li))*vector_norm
            for row in range(2):
                rr=sum(matrix[row][k]*real[k] for k in range(2))-(lr*real[row]-li*imaginary[row])
                ri=sum(matrix[row][k]*imaginary[k] for k in range(2))-(lr*imaginary[row]+li*real[row])
                residual=(rr*rr+ri*ri).sqrt()
                maximum=max(maximum,residual)
                relative=max(relative,residual/denominator if denominator else residual)
        limits=fixture['comparison']
        if norm_error>numeric(limits['maximumVectorNormError']): issues.append('A returned vector is not normalized')
        if relative>numeric(limits['maximumRelativeResidual']): issues.append('Returned pairs fail independent AV−VΛ backward residual')
        reported=numeric(output['maximumResidual']); expected_residual=float(maximum)
        allowed=numeric(math.ulp(expected_residual))*limits['residualMetadataMaximumULPs']
        if abs(reported-maximum)>allowed: issues.append('Reported residual differs from the independently recomputed returned-pair residual')
        observations={'maximumResidualReference':str(maximum),'maximumRelativeResidual':str(relative),'maximumVectorNormSquaredError':str(norm_error)}
    except (KeyError,TypeError,ValueError,ArithmeticError) as exception:
        issues.append('Malformed or invalid eigendecomposition: '+str(exception))
    return issues,observations


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir',type=Path,default=ROOT/'.build/debug')
    parser.add_argument('--output',type=Path,default=ROOT/'artifacts/small-eigen/ReferenceResults.json')
    parser.add_argument('--baseline',action='store_true')
    parser.add_argument('--binary-source-root',type=Path)
    args=parser.parse_args();binary=args.binary_dir.resolve();output=args.output.resolve()
    fixture=json.loads(FIXTURE.read_text());cases=fixture['cases']
    assert len(cases)==20 and len({case['id'] for case in cases})==len(cases)
    receipt={'schemaVersion':1,'startedAt':datetime.now(timezone.utc).isoformat(),'sourceCommit':git_metadata('rev-parse','HEAD'),
             'sourceFingerprint':source_fingerprint(),'worktreeChanges':git_metadata('status','--porcelain').splitlines(),
             'system':platform.system(),'architecture':platform.machine(),'baselineOnly':args.baseline,'swiftWasRun':False,
             'fixture':str(FIXTURE.relative_to(ROOT)),'fixtureSHA256':digest(FIXTURE),'caseCount':len(cases),
             'binaryDirectory':str(binary),'binarySHA256':{name:digest(binary/name) for name in ['axiom','axiom-mcp']},
             'adjacentResourceSHA256':adjacent_resources(binary),'transcripts':{},'verificationIssues':[],'results':[],
             'scope':'Fixed actual binary64 eigenvalue and independent returned-vector residual checks. Not full linear-algebra, native UI or Beta acceptance.'}
    if args.binary_source_root:
        import subprocess
        source=args.binary_source_root.resolve()
        receipt['separatelyInspectedBinarySource']={'path':str(source),'head':subprocess.check_output(['git','rev-parse','HEAD'],cwd=source,text=True).strip(),
                                                   'status':subprocess.check_output(['git','status','--porcelain'],cwd=source,text=True).splitlines(),
                                                   'limit':'This identifies the inspected checkout; actual binary hashes and version are recorded independently.'}
    try:
        version_call=run([binary/'axiom','--version']);receipt['transcripts']['version']=version_call
        versions,issues=decoded_lines(version_call,'CLI version');receipt['verificationIssues']+=issues
        if len(versions)!=1: raise ValueError('Expected one actual version reply')
        receipt['version']=versions[0]
        if not args.baseline and (versions[0]['version']!=version()['semver'] or versions[0]['build']!=str(version()['build'])):
            raise ValueError('Built executable resources do not match this checkout version')
        requests=[case['request'] for case in cases]
        cli=run([binary/'axiom','serve'],''.join(json.dumps(item)+'\n' for item in requests))
        receipt['transcripts']['CLI']=cli
        cli_replies,issues=decoded_lines(cli,'CLI');receipt['verificationIssues']+=issues
        messages=[{'jsonrpc':'2.0','id':'initialize','method':'initialize','params':{'protocolVersion':PROTOCOL,'capabilities':{},'clientInfo':{'name':'axiom-small-eigen-reference','version':'1'}}},
                  {'jsonrpc':'2.0','method':'notifications/initialized'}]
        messages += [{'jsonrpc':'2.0','id':case['id'],'method':'tools/call','params':{'name':case['request']['operation'],'arguments':case['request']['arguments']}} for case in cases]
        mcp=run([binary/'axiom-mcp'],''.join(json.dumps(item)+'\n' for item in messages));receipt['transcripts']['MCP']=mcp
        replies,issues=decoded_lines(mcp,'MCP');receipt['verificationIssues']+=issues
        by_id={reply.get('id'):reply for reply in replies}
        if len(cli_replies)!=len(cases) or len(by_id)!=len(cases)+1 or len(replies)!=len(by_id):
            raise ValueError('Incomplete or duplicate CLI/MCP replies')
        if by_id['initialize'].get('result',{}).get('protocolVersion')!=PROTOCOL: raise ValueError('MCP initialization mismatch')
        with localcontext() as context:
            context.prec=2500
            for case,cli_reply in zip(cases,cli_replies):
                co,ce,ci=unpack_cli(cli_reply);mo,me,mi=unpack_mcp(by_id[case['id']])
                cissues,cobs=check(case,co,ce,fixture);missues,mobs=check(case,mo,me,fixture)
                ci+=cissues;mi+=missues
                if co!=mo or ce!=me: mi.append('CLI and MCP mathematical results differ')
                receipt['results'].append({'id':case['id'],'request':case['request'],'CLI':{'passed':not ci,'issues':ci,'observations':cobs,'reply':cli_reply},
                                           'MCP':{'passed':not mi,'issues':mi,'observations':mobs,'reply':by_id[case['id']]}})
    except (ValueError,KeyError,TypeError,ArithmeticError) as exception:
        receipt['verificationIssues'].append(str(exception))
    receipt['sourceFingerprintAfter']=source_fingerprint()
    if receipt['sourceFingerprintAfter']!=receipt['sourceFingerprint']: receipt['verificationIssues'].append('Measured source changed during verification')
    if digest(FIXTURE)!=receipt['fixtureSHA256']: receipt['verificationIssues'].append('Fixed reference changed during verification')
    if {name:digest(binary/name) for name in ['axiom','axiom-mcp']}!=receipt['binarySHA256']: receipt['verificationIssues'].append('An executable changed during verification')
    if adjacent_resources(binary)!=receipt['adjacentResourceSHA256']: receipt['verificationIssues'].append('An executable resource changed during verification')
    receipt['cliPassed']=sum(item['CLI']['passed'] for item in receipt['results'])
    receipt['mcpPassed']=sum(item['MCP']['passed'] for item in receipt['results'])
    receipt['passed']=not receipt['verificationIssues'] and receipt['cliPassed']==receipt['mcpPassed']==len(cases)
    receipt['finishedAt']=datetime.now(timezone.utc).isoformat()
    output.parent.mkdir(parents=True,exist_ok=True);output.write_text(json.dumps(receipt,indent=2)+'\n')
    print(json.dumps({key:receipt[key] for key in ['caseCount','cliPassed','mcpPassed','verificationIssues','passed']}))
    return 0 if receipt['passed'] else 1


if __name__=='__main__': raise SystemExit(main())
