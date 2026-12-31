#!/usr/bin/env python3
"""Exercise preserved scope-audit failures through real CLI and MCP processes."""
import argparse
from datetime import datetime, timezone
from decimal import Decimal, localcontext
from fractions import Fraction
import hashlib
import json
import math
from pathlib import Path
import subprocess
import sys

from release_gate import source_fingerprint
from test_formula_context_reference import check_evaluation, check_value, git_metadata
from version import ROOT, version

FIXTURE = ROOT/'Docs/ValidationCases/ScopeBoundaryRegression.json'


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def summary_reference(data):
    values = [Fraction.from_float(float(x)) for x in data]
    n = len(values)
    total = sum(values)
    mean = total/n
    centered = sum((x-mean)**2 for x in values)
    ordered = sorted(values)
    def quantile(p):
        h = (n-1)*p
        i = h.numerator//h.denominator
        return ordered[i] if h == i else ordered[i]*(1-h+i)+ordered[i+1]*(h-i)
    exact = {'sum':total, 'mean':mean, 'minimum':ordered[0], 'maximum':ordered[-1],
             'median':quantile(Fraction(1,2)), 'firstQuartile':quantile(Fraction(1,4)),
             'thirdQuartile':quantile(Fraction(3,4)), 'populationVariance':centered/n,
             'sampleVariance':centered/(n-1) if n>1 else None}
    reference = {'count':n}
    least = Fraction.from_float(math.ulp(0.0))
    greatest = Fraction.from_float(sys.float_info.max)
    for field, value in exact.items():
        reference[field] = None if value is None or value != 0 and not least<=abs(value)<=greatest else float(value)
    with localcontext() as context:
        context.prec = 2400
        for field, variance in [('populationStandardDeviation',centered/n),('sampleStandardDeviation',centered/(n-1) if n>1 else None)]:
            if variance is None or variance != 0 and not least**2<=variance<=greatest**2:
                reference[field] = None
            else:
                reference[field] = float((Decimal(variance.numerator)/Decimal(variance.denominator)).sqrt())
    return reference


def check(case, output, error):
    expected = case['expected']
    if expected['kind'] == 'error':
        if not error or error.get('code') != expected['code']:
            return ['Expected error '+expected['code']]
        fragment = expected.get('messageContains')
        return [] if fragment is None or fragment.lower() in error.get('message','').lower() else ['Expected error explanation '+fragment]
    if error is not None:
        return ['Unexpected operation error: '+str(error)]
    kind = expected['kind']
    if kind == 'section':
        points = [point for segment in output.get('segments',[]) for point in segment]
        if not points:return ['The analytic section is missing']
        issues = []
        if any(point.get('x') != expected['u'] or not expected['vMin'] <= point.get('y',math.nan) <= expected['vMax'] for point in points):
            issues.append('Section coordinates do not use the two unfixed world axes')
        if min(point.get('y',math.nan) for point in points) != expected['vMin'] or max(point.get('y',math.nan) for point in points) != expected['vMax']:
            issues.append('Section does not cover the independent analytic interval')
        if not 0 < output.get('evaluationCount',0) <= case['request']['arguments']['maximumEvaluations']:
            issues.append('The supplied evaluation budget was not respected')
        if output.get('parameters') is not None:issues.append('An implicit section acquired invented curve parameters')
        return issues
    if kind == 'cylinder':
        points = output.get('vertices',[])
        if not points or not output.get('triangles'):return ['Missing surface of revolution geometry']
        issues = []
        if any(not 0 <= p.get('x',math.nan) <= 1 or abs(p.get('y',math.nan)**2+p.get('z',math.nan)**2-1)>1e-14 for p in points):
            issues.append('Vertices differ from the independent unit-radius cylinder')
        if not 0 < output.get('evaluationCount',0) <= case['request']['arguments']['maximumEvaluations']:
            issues.append('The supplied evaluation budget was not respected')
        if output.get('parameters') is not None:issues.append('A revolution acquired invented parametric metadata')
        return issues
    if kind == 'imported-document':
        blocks = output.get('blocks',[])
        issues = []
        if output.get('schemaVersion') != 1:issues.append('Missing editable workspace document')
        if len([b for b in blocks if b.get('kind')=='expression']) != expected['expressionCount']:
            issues.append('The imported expression count changed')
        if 'kinds' in expected and [b.get('kind') for b in blocks] != expected['kinds']:
            issues.append('Code or prose was converted to executable mathematics')
        if 'notes' in expected and [b.get('source') for b in blocks if b.get('kind')=='note'] != expected['notes']:
            issues.append('Original literal/code note source changed')
        return issues
    if kind == 'evaluation':
        return check_evaluation(output, expected['value'])
    if kind in ('number','convert'):
        actual = output.get('value') if kind == 'convert' else output
        issues = [] if isinstance(actual,(float,int)) and not isinstance(actual,bool) and float(actual).hex()==float(expected['value']).hex() else ['Final numeric result differs']
        if kind == 'convert' and output.get('unit') != expected['unit']:issues.append('Wrong target unit')
        return issues
    if kind == 'search':
        return [] if isinstance(output,list) and [x.get('id','').upper() for x in output] == expected['blockIDs'] else ['Table header/cell search returned the wrong blocks']
    if kind == 'summary':
        reference = summary_reference(case['request']['arguments']['data'])
        issues = []
        for field, expected_value in reference.items():
            actual = output.get(field)
            if expected_value is None:
                if actual is not None:issues.append(field+' must be omitted, not zero')
            elif isinstance(actual,bool) or not isinstance(actual,(float,int)) or float(actual).hex()!=float(expected_value).hex():
                issues.append(field+' differs from the independent Fraction/Decimal reference')
        if any(x is None for x in reference.values()) and not output.get('notes'):issues.append('Omitted fields lack explanation')
        return issues
    if kind == 'tangent':
        issues = []
        for field in ['point','normal']:
            actual = output.get(field,{})
            for axis, reference in zip('xyz',expected[field]):
                value = actual.get(axis)
                if isinstance(value,bool) or not isinstance(value,(float,int)) or not math.isfinite(value):
                    issues.append(field+'.'+axis+' is not finite');continue
                if reference == 0:
                    if value != 0:issues.append(field+'.'+axis+' should be exactly zero')
                elif value == 0 or abs(value-reference)>8*math.ulp(reference):
                    issues.append(field+'.'+axis+' lost its signed significant value')
        vectors = [[output.get(field,{}).get(axis,math.nan) for axis in 'xyz'] for field in ['normal','basisU','basisV']]
        if any(not math.isfinite(x) for vector in vectors for x in vector):return issues+['Missing finite tangent frame']
        if any(abs(math.hypot(*vector)-1)>2e-14 for vector in vectors):issues.append('Frame is not normalized')
        if any(abs(sum(a*b for a,b in zip(vectors[i],vectors[j])))>2e-14 for i,j in [(0,1),(0,2),(1,2)]):issues.append('Frame is not orthogonal')
        return issues
    if kind in ('guarded-system','system-status'):
        status = expected.get('status','infinite')
        complete = expected.get('isComplete',True)
        issues = [] if output.get('status')==status and output.get('isComplete') is complete else ['Wrong system classification']
        if kind == 'guarded-system':
            family = output.get('solutionSet',{})
            if any(output.get(field) is not None for field in ['solution','particularSolution','nullspaceBasis']):issues.append('Restricted family leaked an unconditional solution/basis')
            if family.get('kind')!='guarded-affine' or family.get('domainClassificationComplete') is not True:issues.append('Missing exact restricted family classification')
            issues += check_value(family.get('affineOrigin'),{'list':[{'exact':'1'},{'exact':'0'}]})
            basis = family.get('basis',[])
            if len(basis)!=1:issues.append('Wrong one-dimensional affine space')
            else:
                for actual, target in zip(basis[0],[{'exact':'-1'},{'exact':'1'}]):issues+=check_value(actual,target)
                if len(basis[0])!=2:issues.append('Wrong basis coordinates')
            if len(family.get('parameters',[]))!=1 or len(family.get('parameterConditions',[]))!=1 or len(family.get('parameterGuards',[]))!=2:issues.append('Missing whole-family domain conditions or guards')
        return issues
    return ['Unknown reference kind']


def exchange(binary_dir, requests):
    cli = subprocess.run([str(binary_dir/'axiom'),'serve'],cwd=ROOT,
        input=''.join(json.dumps(request)+'\n' for _,request in requests),text=True,capture_output=True,timeout=180,check=True)
    messages = [{'jsonrpc':'2.0','id':'initialize','method':'initialize','params':{'protocolVersion':'2025-11-25','capabilities':{},'clientInfo':{'name':'axiom-scope-reference','version':'1'}}},
                {'jsonrpc':'2.0','method':'notifications/initialized'}]
    messages += [{'jsonrpc':'2.0','id':key,'method':'tools/call','params':{'name':request['operation'],'arguments':request['arguments']}} for key,request in requests]
    mcp = subprocess.run([str(binary_dir/'axiom-mcp')],cwd=ROOT,input=''.join(json.dumps(message)+'\n' for message in messages),text=True,capture_output=True,timeout=180,check=True)
    if cli.stderr or mcp.stderr:raise RuntimeError('Noisy protocol transcript')
    cli_replies = [json.loads(line) for line in cli.stdout.splitlines()]
    rpc = [json.loads(line) for line in mcp.stdout.splitlines()]
    by_id = {reply['id']:reply for reply in rpc}
    if len(cli_replies)!=len(requests) or len(rpc)!=len(requests)+1 or set(by_id)!={key for key,_ in requests}|{'initialize'}:raise RuntimeError('Incomplete or duplicate protocol replies')
    if by_id['initialize']['result']['protocolVersion']!='2025-11-25':raise RuntimeError('Wrong MCP protocol version')
    return cli_replies,by_id


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir',type=Path,default=ROOT/'.build/debug')
    args=parser.parse_args()
    fingerprint=source_fingerprint()
    fixture=json.loads(FIXTURE.read_text());cases=fixture['cases']
    assert fixture['schemaVersion']==1 and len({x['id'] for x in cases})==len(cases)
    actual_version=json.loads(subprocess.check_output([str(args.binary_dir/'axiom'),'--version'],text=True))
    if actual_version['build']!=str(version()['build']):raise RuntimeError('Rebuild current source before verification')
    cli,mcp=exchange(args.binary_dir,[(x['id'],x['request']) for x in cases])
    results=[]
    for case,cli_reply in zip(cases,cli):
        tool=mcp[case['id']]['result'];structured=tool['structuredContent']
        mcp_error=structured.get('error') if tool.get('isError') is not False else None
        # The existing MCP adapter wraps non-object JSON in {result: ...} to
        # satisfy the structuredContent object contract; content text keeps
        # the original scalar/array. Check both forms without changing it.
        mcp_value=structured.get('result') if case['expected']['kind'] in ['number','search'] and mcp_error is None else structured
        texts=[x['text'] for x in tool.get('content',[]) if x.get('type')=='text']
        text_matches=len(texts)==1 and json.loads(texts[0])==(mcp_error if mcp_error is not None else mcp_value)
        cli_issues=check(case,cli_reply.get('result'),None if cli_reply.get('ok') is True else cli_reply.get('error'))
        mcp_issues=check(case,mcp_value,mcp_error)
        if not text_matches:mcp_issues.append('Text differs from structured response')
        results.append({'id':case['id'],'request':case['request'],'expected':case['expected'],
                        'cli':cli_reply,'mcp':mcp[case['id']],'cliPassed':not cli_issues,'mcpPassed':not mcp_issues,
                        'cliIssues':cli_issues,'mcpIssues':mcp_issues})
    # Recompute the actual imported expression sources in their returned scope.
    # Use each protocol's independently returned document, including its IDs;
    # no repaired declarations or expected formula source is substituted.
    import_requests = []
    import_expected_count = 0
    for case in cases:
        if case['expected']['kind'] != 'imported-document':continue
        record = next(row for row in results if row['id']==case['id'])
        import_expected_count += 2*len(case['expected'].get('evaluations',[]))
        for protocol, document in [('cli',record['cli'].get('result',{})),('mcp',record['mcp'].get('result',{}).get('structuredContent',{}))]:
            expressions = [b for b in document.get('blocks',[]) if b.get('kind')=='expression']
            for index, evaluation in enumerate(case['expected'].get('evaluations',[])):
                if evaluation['expressionIndex'] >= len(expressions):continue
                key = protocol+'-'+case['id']+'-'+str(index)
                request = {'operation':'evaluate','arguments':{'document':document,'expression':expressions[evaluation['expressionIndex']]['source']}}
                import_requests.append((key,request,evaluation['value']))
    import_results = []
    if import_requests:
        cli_imports,mcp_imports = exchange(args.binary_dir,[(key,request) for key,request,_ in import_requests])
        for (key,request,expected_value),response in zip(import_requests,cli_imports):
            rpc = mcp_imports[key]['result']
            error = rpc['structuredContent'].get('error') if rpc.get('isError') is not False else None
            case = {'expected':{'kind':'evaluation','value':expected_value},'request':request}
            issues = check(case,response.get('result'),None if response.get('ok') is True else response.get('error'))
            issues += check(case,rpc['structuredContent'],error)
            import_results.append({'id':key,'request':request,'expectedValue':expected_value,'cli':response,'mcp':mcp_imports[key],'passed':not issues,'issues':issues})
    # Execute the returned guards at independent analytically selected parameter
    # values. The solution is (1-t,t), with exactly t=1 excluded. This checks
    # serialized scope and eager-domain behavior in addition to the exact basis.
    guard_requests=[]
    for protocol,original in [('cli',next(x for x in results if x['id']=='system-restricted-family')['cli'].get('result',{})),('mcp',mcp['system-restricted-family']['result']['structuredContent'])]:
        family=original.get('solutionSet',{});parameters=family.get('parameters',[])
        if len(parameters)!=1:continue
        for point in [0,1,2]:
            for index,guard in enumerate(family.get('parameterGuards',[])):
                guard_requests.append((protocol+'-'+str(point)+'-'+str(index),{'operation':'evaluate','arguments':{'expression':guard,'variables':{parameters[0]:point},'functions':[{'name':'f','parameters':['t'],'expression':'1'}]}},point,index))
    guard_results=[]
    if guard_requests:
        cli_guards,mcp_guards=exchange(args.binary_dir,[(key,request) for key,request,_,_ in guard_requests])
        for (key,request,point,index),response in zip(guard_requests,cli_guards):
            expected={'kind':'error','code':'division_by_zero'} if point==1 and index==0 else {'kind':'evaluation','value':{'exact':'1'}}
            case={'expected':expected,'request':request}
            rpc=mcp_guards[key]['result'];error=rpc['structuredContent'].get('error') if rpc.get('isError') is not False else None
            issues=check(case,response.get('result'),None if response.get('ok') is True else response.get('error'))
            issues+=check(case,rpc['structuredContent'],error)
            guard_results.append({'id':key,'request':request,'expected':expected,'cli':response,'mcp':mcp_guards[key],'passed':not issues,'issues':issues})
    if len(guard_results)!=12:raise RuntimeError('The system did not return all executable domain guards')
    if fingerprint!=source_fingerprint():raise RuntimeError('Source changed during verification')
    failed=[x['id'] for x in results if not x['cliPassed'] or not x['mcpPassed']]+[x['id'] for x in guard_results+import_results if not x['passed']]
    if len(import_results)!=import_expected_count:failed.append('Missing required imported-scope evaluations')
    receipt={'schemaVersion':1,'recordedAt':datetime.now(timezone.utc).isoformat(),'sourceCommit':git_metadata('rev-parse','HEAD'),
             'sourceFingerprint':fingerprint,'worktreeChanges':git_metadata('status','--porcelain').splitlines(),
             'version':actual_version,'fixture':str(FIXTURE.relative_to(ROOT)),'fixtureSHA256':digest(FIXTURE),
             'binarySHA256':{name:digest(args.binary_dir/name) for name in ['axiom','axiom-mcp']},
             'caseCount':len(cases),'guardCaseCount':len(guard_results),'importEvaluationCount':len(import_results),'failedCases':failed,'results':results,'guardResults':guard_results,'importResults':import_results}
    output=ROOT/'artifacts/scope-boundaries/ReferenceResults.json';output.parent.mkdir(parents=True,exist_ok=True)
    output.write_text(json.dumps(receipt,indent=2)+'\n')
    if failed:print('Scope reference failures: '+', '.join(failed),file=sys.stderr);return 1
    print(f'{len(cases)} independent scope-boundary cases, {len(guard_results)} serialized domain guards and {len(import_results)} imported-scope evaluations passed through actual CLI/MCP.')
    return 0


if __name__=='__main__':sys.exit(main())
