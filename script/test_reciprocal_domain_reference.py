#!/usr/bin/env python3
"""Read each reported guard from analyze and evaluate it against independent real-domain truth tables."""
import argparse
from datetime import datetime, timezone
import json
import math
from pathlib import Path
import platform
from release_gate import source_fingerprint
from test_exact_geometry_reference import digest, run
from test_formula_context_reference import git_metadata
from test_list_control_reference import adjacent_resources
from test_polynomial_factor_reference import invoke
from version import ROOT, version


def laws():
    for op in ['asec','arcsec','acsc','arccsc']:
        yield op+'(x)', lambda x: abs(x) >= 1
    for op in ['coth','csch','acsch']:
        yield op+'(x)', lambda x: x != 0
    yield 'acoth(x)', lambda x: abs(x) > 1
    yield 'asech(x)', lambda x: 0 < x <= 1
    yield 'asech(2*x-1)', lambda x: 0.5 < x <= 1
    yield 'root(x,4)', lambda x: x >= 0
    yield 'root(x,6-2)', lambda x: x >= 0
    yield 'root(x,-4)', lambda x: x > 0
    yield 'nthroot(x,-3)', lambda x: x != 0
    yield 'root(x,3)', lambda x: True
    yield 'if(x<0,csch(x),asech(1+x))', lambda x: x <= 0
    yield 'if(x<0,acoth(x),root(x,-2))', lambda x: x < -1 or x > 0


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir',type=Path,default=ROOT/'.build/debug')
    parser.add_argument('--baseline',action='store_true')
    parser.add_argument('--output',type=Path,default=ROOT/'artifacts/reciprocal-domain/ReferenceResults.json')
    args=parser.parse_args()
    root=args.binary_dir.resolve()
    def inputs():
        return {'sourceFingerprint':source_fingerprint(),'checker':digest(Path(__file__)),
                'binarySHA256':{n:digest(root/n) for n in ('axiom','axiom-mcp')},
                'resources':adjacent_resources(root)}
    now=lambda:datetime.now(timezone.utc).isoformat()
    data={'startedAt':now(),'sourceCommit':git_metadata('rev-parse','HEAD'),
          'worktreeChanges':git_metadata('status','--porcelain').splitlines(),'system':platform.system(),
          'architecture':platform.machine(),'inputs':inputs(),'transcripts':{},'verificationIssues':[],
          'baselineOnly':args.baseline,'scope':__doc__,'results':[]}
    setup=data['verificationIssues']
    if args.baseline: data['binarySource']=(root/'source.txt').read_text().splitlines()[:2]
    call=run([root/'axiom','--version'])
    data['transcripts']['version']=call
    v=json.loads(call['stdout'])
    if call['exitCode'] or v['version']!=version()['semver'] or (not args.baseline and str(v['build'])!=str(version()['build'])):
        setup.append('Wrong CLI version')
    points=[-3,-2,-1,math.nextafter(-1,0),-.5,-.25,0,.25,.5,math.nextafter(.5,1),.75,1,math.nextafter(1,2),2,3]
    requests=[dict(id=s,request=dict(operation='analyze',arguments=dict(expression=s,lower=-3,upper=3)))
              for s,_ in laws()]
    matrix={}
    for name in ('CLI','MCP'):
        reports,log,issues=invoke(root,name,requests)
        data['transcripts'][name]=dict(analyze=log)
        setup.extend(issues)
        checks=[]
        for s, valid in laws():
            _,report,error,problems=reports[s]
            if error or problems:
                setup.append([s,error,problems])
                continue
            rules=report['domain']['conditions']
            terms=[]
            for item in rules:
                guard=item['condition']
                if item.get('when'):
                    guard='if(('+item['when']+'),('+guard+'),true)'
                terms.append('('+guard+')')
            combined=' and '.join(terms) or 'true'
            for j,x in enumerate(points):
                label=s+'-'+str(j)
                checks.append({'id':label,'request':{'operation':'evaluate','arguments':{
                    'expression':combined,'variables':{'x':x}}}, 'expected':valid(x)})
        values,log,issues=invoke(root,name,checks)
        data['transcripts'][name]['evaluate']=log
        setup.extend(issues)
        for case in checks:
            _,value,error,problems=values[case['id']]
            predicate=(value or {}).get('value',{}).get('boolean',{}).get('_0')
            passed=not (error or problems) and predicate is case['expected']
            data['results'].append(dict(case,protocol=name,actual=predicate,error=error,issues=problems,passed=passed))
            if name=='CLI': matrix[case['id']]=case['request']
            elif matrix.get(case['id'])!=case['request']: setup.append('Different guards for '+case['id'])
    data['caseCount']=len(points)*len(requests)
    for name in ('CLI','MCP'):
        data[name.lower()+'Passed']=sum(r['passed'] and r['protocol']==name for r in data['results'])
    if inputs()!=data['inputs']:setup.append('Source or helper changed')
    data['finishedAt']=now()
    data['passed']=not setup and data['cliPassed']==data['mcpPassed']==data['caseCount']
    args.output.parent.mkdir(parents=True,exist_ok=True)
    args.output.write_text(json.dumps(data,ensure_ascii=False,indent=2,allow_nan=False)+'\n')
    print(json.dumps({k:data[k] for k in ('caseCount','cliPassed','mcpPassed','verificationIssues','passed')}))
    return 0 if data['passed'] else 1


if __name__=='__main__':
    raise SystemExit(main())
