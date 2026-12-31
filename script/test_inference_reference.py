#!/usr/bin/env python3
"""Compare independent fixed inference references with actual CLI/MCP responses."""
import argparse
from datetime import datetime, timezone
import json
import math
from pathlib import Path
import platform
import xml.etree.ElementTree as ET

from release_gate import source_fingerprint
from test_arc_intersections_reference import exchange
from test_exact_geometry_reference import decoded_lines, digest, run, unpack_cli, unpack_mcp
from test_formula_context_reference import git_metadata
from test_list_control_reference import adjacent_resources
from version import ROOT, version

FIXTURE = ROOT/'Docs/ValidationCases/Inference.json'
TOLERANCES = {'normalProbabilityRelative':2e-14, 'studentEndpointRelative':5e-12,
              'otherEndpointRelative':3e-14, 'scoreEstimateSDDegreesAndNativeProbabilityULPs':0}


def compare(field, actual, target, family):
    if type(actual) not in (float,int) or not math.isfinite(actual):
        return [field+': missing or nonfinite number']
    if actual == target:
        return []
    tolerance = 0
    if target != 0 and abs(target) >= float.fromhex('0x1p-1022') and actual != 0:
        if field in ('pValue','leftPValue','rightPValue') and family == 'standardNormal' and target != 1:
            tolerance = TOLERANCES['normalProbabilityRelative']*abs(target)
        if field.split('.')[-1] in ('lower','upper') and not (target == 1 and family == 'wilson'):
            key = 'studentEndpointRelative' if family == 'studentT' else 'otherEndpointRelative'
            tolerance = TOLERANCES[key]*abs(target)
    if abs(actual-target) <= tolerance:
        return []
    return [f'{field}: expected {target!r}, received {actual!r}, bound {tolerance!r}']


def check_diagram(payload, expected, arguments, test):
    diagram=payload['diagram']
    issues=[]
    family=expected['family']
    if (diagram['distribution'] != family or diagram['statistic'] != test['statistic']
            or diagram['alternative'] != expected['alternative'] or diagram['pValue'] != test['pValue']
            or diagram.get('degreesOfFreedom') != test.get('degreesOfFreedom')):
        issues.append('Diagram changed the family, score, alternative, degrees or p-value')
    p=float.fromhex(expected['numbers']['pValue'])
    issues+=compare('pValue',diagram['recomputedPValue'],p,family)
    density=diagram['density']
    if len(density)<arguments['samples'] or any(not math.isfinite(v['density']) or v['density']<0 for v in density):
        issues.append('Missing or invalid null density')
    if not all(b['x']>a['x'] for a,b in zip(density,density[1:])):
        issues.append('Non-monotone diagram abscissas')
    sides={'left','right'} if test['alternative']=='twoSided' else {'right'}
    if len(diagram['tails']) != len(sides) or {tail['side'] for tail in diagram['tails']} != sides:
        issues.append('Missing or duplicate probability regions')
    for tail in diagram['tails']:
        right=tail['side']=='right'
        score=test['statistic']
        target=abs(score) if right else -abs(score)
        if tail['threshold'] != target:
            issues.append('Wrong tail threshold')
        value=float.fromhex(expected['numbers']['rightPValue']) if family=='chiSquared' else min(
            float.fromhex(expected['numbers'][key]) for key in ['leftPValue','rightPValue'])
        issues+=compare('pValue',tail['probability'],value,family)
        total=tail['visibleProbability']+tail['clippedProbability']
        if not math.isclose(total,tail['probability'],rel_tol=2e-11,abs_tol=0):
            issues.append('Visible and clipped masses differ from the tail probability')
    if sum(t['probability'] for t in diagram['tails'])==0 and p>0:
        if not any('round' in w.lower() for w in diagram['warnings']):
            issues.append('A rounded zero on each individual tail needs an explanatory warning')
    if arguments.get('format')=='svg':
        root=ET.fromstring(payload['svg'])
        if not any(node.get('class')=='inference-density' for node in root.iter()):
            issues.append('Missing actual SVG null density')
    return issues


def check(case, output, error):
    expected=case['expected']
    if 'error' in expected:
        if error and error.get('code') == expected['error'] and error.get('message'):
            return []
        return ['Expected '+expected['error']+' with a diagnostic, received '+str(error)]
    if error is not None or not isinstance(output,dict):
        return ['Unexpected operation error or missing object: '+str(error)]
    issues=[]
    try:
        operation=case['request']['operation']
        family=expected['family']
        if operation=='evaluate':
            if output['exact'] is not False or not output['text']:
                issues.append('Inconsistent statistical result type')
            if 'member' in expected:
                key=expected['member']
                return issues+compare(key, output['value']['real']['_0'],float.fromhex(expected['numbers'][key]),family)
            test=output['value']['inferenceTest']['_0']
            if 'arguments' not in test['specification'] or not test['specification']['arguments']:
                issues.append('Original formula test input was not retained')
        elif operation=='statistics.diagram':
            test=output['test']
            issues+=check_diagram(output,expected,case['request']['arguments'],test)
        else:
            test=output
        if not test.get('method'):
            issues.append('Missing statistical method')
        if family!='wilson':
            if operation!='evaluate' and test['alternative']!=expected['alternative']:
                issues.append('Wrong alternative')
            if family=='chiSquared' and any(test.get(k) is not None for k in ['standardError','estimate','confidenceInterval','nullValue']):
                issues.append('Chi-square output invented inapplicable fields')
            if family=='standardNormal' and test.get('degreesOfFreedom') is not None:
                issues.append('Z result invented degrees of freedom')
            if family!='chiSquared':
                interval=test['confidenceInterval']
                if not interval['method'] or interval['lower'] >= interval['upper']:
                    issues.append('Missing method or collapsed confidence interval')
        for key,value in expected['numbers'].items():
            actual=test
            for part in key.split('.'):
                actual=actual.get(part)
            issues+=compare(key,actual,float.fromhex(value),family)
    except (ValueError,KeyError,TypeError,ArithmeticError,AttributeError,ET.ParseError) as exc:
        issues.append('Malformed structured inference: '+str(exc))
    return issues


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir',type=Path,default=ROOT/'.build/debug')
    parser.add_argument('--baseline',action='store_true',help='Verify frozen helpers against their source.txt receipt')
    parser.add_argument('--output',type=Path,default=ROOT/'artifacts/inference/ReferenceResults.json')
    args=parser.parse_args()
    binary=args.binary_dir.resolve()
    def inputs():
        return {'sourceFingerprint':source_fingerprint(),'fixtureSHA256':digest(FIXTURE),
                'binarySHA256':{name:digest(binary/name) for name in ('axiom','axiom-mcp')},
                'resourceSHA256':adjacent_resources(binary)}
    receipt={'schemaVersion':1, 'startedAt':datetime.now(timezone.utc).isoformat(),
             'sourceCommit':git_metadata('rev-parse','HEAD'), 'inputs':inputs(),
             'worktreeChanges':git_metadata('status','--porcelain').splitlines(),
             'baselineOnly':args.baseline,'system':platform.system(),'architecture':platform.machine(),
             'tolerances':TOLERANCES,'transcripts':{},'results':[],'verificationIssues':[],
             'scope':'Selected inference, member and null diagram checks through actual helper binaries. No native UI or complete acceptance.'}
    cases=json.loads(FIXTURE.read_text())['cases']
    ids=sorted({identifier for row in cases for identifier in row['requirements']})
    if ids!=[f'INFER-{i:03}' for i in range(1,20)] or len(cases)!=len({row['id'] for row in cases}):
        raise ValueError('Missing inference requirement or duplicate case ID')
    if args.baseline:
        commit,fingerprint,*entries=(binary/'source.txt').read_text().splitlines()
        receipt['frozenBinarySource']={'sourceCommit':commit,'sourceFingerprint':fingerprint}
        if {Path(value.split()[1]).name:value.split()[0] for value in entries}!=receipt['inputs']['binarySHA256']:
            raise ValueError('Frozen helper hashes changed')
    try:
        vr=run([binary/'axiom','--version'])
        receipt['transcripts']['version']=vr
        values,issues=decoded_lines(vr,'version')
        receipt['verificationIssues']+=issues
        if len(values)!=1: raise ValueError('Missing helper version')
        actual=receipt['version']=values[0]
        if not args.baseline and (actual['version']!=version()['semver'] or actual['build']!=str(version()['build'])):
            receipt['verificationIssues'].append('Version differs from this checkout')
        replies=exchange(binary,[(row['id'],row['request']) for row in cases], 'inference',receipt,{'semver':actual['version']})
        for row in cases:
            cli,mcp=replies[row['id']]
            a,e,left=unpack_cli(cli)
            b,f,right=unpack_mcp(mcp)
            left+=check(row,a,e)
            right+=check(row,b,f)
            if a!=b or e!=f:
                right.append('CLI/MCP results differ')
            receipt['results'].append({**row,'cliPassed':not left,'mcpPassed':not right,
                                       'cliIssues':left,'mcpIssues':right})
    except (KeyError,ValueError,TypeError,ArithmeticError,IndexError) as exc:
        receipt['verificationIssues'].append(str(exc))
    if receipt['inputs']!=inputs():
        receipt['verificationIssues'].append('Source, fixture, executable or resource changed during verification')
    receipt['caseCount']=len(cases)
    receipt['byRequirement']={}
    for key in ids:
        grouped=[r for r in receipt['results'] if key in r['requirements']]
        receipt['byRequirement'][key]={'cases':sum(key in r['requirements'] for r in cases),
            'cliPassed':sum(r['cliPassed'] for r in grouped),'mcpPassed':sum(r['mcpPassed'] for r in grouped)}
    for prefix in ['cli','mcp']:
        receipt[prefix+'Passed']=sum(r[prefix+'Passed'] for r in receipt['results'])
    receipt['passed']=not receipt['verificationIssues'] and receipt['cliPassed']==receipt['mcpPassed']==len(cases)
    receipt['finishedAt']=datetime.now(timezone.utc).isoformat()
    args.output.parent.mkdir(parents=True,exist_ok=True)
    args.output.write_text(json.dumps(receipt,indent=2,allow_nan=False)+'\n')
    print(json.dumps({k:receipt[k] for k in ['caseCount','cliPassed','mcpPassed','verificationIssues','passed']}))
    return 0 if receipt['passed'] else 1


if __name__=='__main__':
    raise SystemExit(main())
