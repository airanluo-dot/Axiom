#!/usr/bin/env python3
"""Check exact-source projection, domain and machine results on real helpers.

No Swift compilation, inferred answers or external math runtime is used here.
Expected hex values are fixed independent references and never enter requests.
"""
import argparse
from datetime import datetime, timezone
import json
import math
from pathlib import Path
import platform
import sys

from release_gate import source_fingerprint
from test_arc_intersections_reference import exchange
from test_exact_geometry_reference import decoded_lines, digest, run, unpack_cli, unpack_mcp
from test_formula_context_reference import git_metadata, rational_text
from test_list_control_reference import adjacent_resources, shared_semver
from version import ROOT, version

FIXTURE = ROOT/'Tests/Fixtures/rational-projection-reference.json'
OUTPUT = ROOT/'artifacts/rational-projection/ReferenceResults.json'


def number(actual, expected_hex, maximum_ulps):
    if isinstance(actual, bool) or not isinstance(actual, (float, int)) or not math.isfinite(actual):
        return ['Expected a finite binary64 component']
    target = float.fromhex(expected_hex)
    if target == 0:
        return [] if actual == 0 and math.copysign(1, actual) == math.copysign(1, target) else ['Zero value or sign differs']
    if abs(actual-target) > maximum_ulps * math.ulp(target):
        return [f'Independent reference differs: actual {float(actual).hex()}, expected {expected_hex}, maximum {maximum_ulps} ULP']
    return []


def inspect(output, error, expected):
    if expected['kind'] == 'error':
        if not isinstance(error, dict) or error.get('code') != expected['code']:
            return ['Expected structured error '+expected['code']+', got '+str(error)]
        message = error.get('message')
        return [] if isinstance(message, str) and expected['messageContains'].lower() in message.lower() else ['Missing required diagnostic distinction']
    if error is not None or not isinstance(output, dict):
        return ['Unexpected operation error or missing result: '+str(error)]
    try:
        kind = expected['kind']
        if kind == 'solution':
            issues = []
            for field in ['exactRoots','isComplete','status']:
                if output.get(field) != expected[field]: issues.append('Solution '+field+' differs')
            roots = output.get('roots')
            if not isinstance(roots, list) or len(roots) != len(expected['rootsHex']):
                return issues+['Solution root count differs']
            return issues+[f'root[{i}]: '+issue for i,(root,reference) in enumerate(zip(roots,expected['rootsHex']))
                           for issue in number(root,reference,0)]
        value = output['value']
        if not isinstance(value, dict) or set(value) != {kind}: return ['The retained result type differs from '+kind]
        if output.get('exact') is not (kind == 'exact'): return ['Exactness metadata differs from mathematical value type']
        if not isinstance(output.get('text'), str): return ['Missing display text']
        if kind == 'exact':
            return [] if rational_text(value['exact']['_0']) == expected['value'] else ['Exact rational differs']
        if kind == 'boolean':
            return [] if value['boolean']['_0'] is expected['value'] else ['Exact comparison truth differs']
        if kind == 'real': return number(value['real']['_0'],expected['hex'],expected['maxULPs'])
        if kind == 'complex':
            z=value['complex']['_0']
            return [component+': '+issue for component in ['real','imaginary']
                    for issue in number(z[component],expected[component+'Hex'],expected['maxULPs'])]
    except (ValueError, KeyError, TypeError) as error:
        return ['Malformed mathematical response: '+str(error)]
    return ['Unknown reference kind']


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir',type=Path,default=ROOT/'.build/debug')
    parser.add_argument('--output',type=Path,default=OUTPUT)
    parser.add_argument('--baseline',action='store_true')
    parser.add_argument('--binary-source-commit',help='Declared retained binary provenance, not a compilation attestation')
    args=parser.parse_args();binary=args.binary_dir.resolve()
    receipt={'schemaVersion':1,'startedAt':datetime.now(timezone.utc).isoformat(),
             'sourceCommit':git_metadata('rev-parse','HEAD'),'sourceFingerprint':source_fingerprint(),
             'worktreeChanges':git_metadata('status','--porcelain').splitlines(),'sourceVersion':version(),
             'baselineOnly':args.baseline,'declaredBinarySourceCommit':args.binary_source_commit,
             'system':platform.system(),'architecture':platform.machine(),'binaryDirectory':str(binary),
             'fixture':str(FIXTURE.relative_to(ROOT)),'fixtureSHA256':digest(FIXTURE),
             'binarySHA256':{},'adjacentResourceSHA256':{},'transcripts':{},'results':[],
             'verificationIssues':[],'swiftWasRun':False,
             'scope':'Fixed exact-source projection, whole-function rounding, domains, shapes, types and budgets. No general transcendental, native UI or complete Beta acceptance is inferred.'}
    try:
        fixture=json.loads(FIXTURE.read_text());cases=fixture['machineCases']
        if fixture['schemaVersion']!=1 or len(cases)!=45 or len({case['id'] for case in cases})!=len(cases):
            raise ValueError('Unexpected or duplicate fixed projection cases')
        receipt['caseCount']=len(cases)
        receipt['binarySHA256']={name:digest(binary/name) for name in ['axiom','axiom-mcp']}
        receipt['adjacentResourceSHA256']=adjacent_resources(binary)
        execution=run([str(binary/'axiom'),'--version']);receipt['transcripts']['version']=execution
        versions,issues=decoded_lines(execution,'CLI version');receipt['verificationIssues']+=issues
        if len(versions)!=1 or not isinstance(versions[0],dict):raise ValueError('Missing executable version')
        actual=receipt['version']=versions[0];expected=version()
        if not args.baseline and (actual.get('version')!=expected['semver'] or actual.get('build')!=str(expected['build'])):
            raise ValueError('Executable version does not match current source')
        requests=[('version',{'operation':'version','arguments':{}})]+[(case['id'],case['request']) for case in cases]
        responses=exchange(binary,requests,'rational-projection',receipt,{'semver':actual['version']})
        # JSON permits an integer token -0. Preserve its sign when inspecting
        # serialized floating components instead of Python int(-0) erasing it.
        parse_integer=lambda text:-0.0 if text=='-0' else int(text)
        raw=receipt['transcripts']['rational-projection']
        cli=[json.loads(line,parse_int=parse_integer) for line in raw['cli']['stdout'].splitlines()]
        mcp={item['id']:item for line in raw['mcp']['stdout'].splitlines()
             for item in [json.loads(line,parse_int=parse_integer)]}
        responses={key:(cli[index] if index<len(cli) else None,mcp.get(key)) for index,(key,_) in enumerate(requests)}
        receipt['versionResponses']={'cli':responses['version'][0],'mcp':responses['version'][1]}
        for name,reply,unpack in [('CLI',responses['version'][0],unpack_cli),('MCP',responses['version'][1],unpack_mcp)]:
            output,error,issues=unpack(reply);receipt['verificationIssues']+=issues
            if error is not None or shared_semver(output)!=actual['version'] or str(output['build'])!=actual['build']:
                receipt['verificationIssues'].append(name+' shared version differs from executable')
        for case in cases:
            a,ae,ai=unpack_cli(responses[case['id']][0]);b,be,bi=unpack_mcp(responses[case['id']][1])
            ai+=inspect(a,ae,case['expected']);bi+=inspect(b,be,case['expected'])
            if a!=b or ae!=be:bi.append('CLI and MCP mathematical results differ')
            receipt['results'].append({'id':case['id'],'request':case['request'],'expected':case['expected'],
                'cli':responses[case['id']][0],'mcp':responses[case['id']][1],
                'cliPassed':not ai,'mcpPassed':not bi,'cliIssues':ai,'mcpIssues':bi})
    except Exception as error:receipt['verificationIssues'].append(type(error).__name__+': '+str(error))
    finally:
        receipt['sourceFingerprintAfter']=source_fingerprint();receipt['fixtureSHA256After']=digest(FIXTURE)
        receipt['binarySHA256After']={name:digest(binary/name) for name in receipt['binarySHA256']}
        receipt['adjacentResourceSHA256After']=adjacent_resources(binary)
        for before,after in [('sourceFingerprint','sourceFingerprintAfter'),('fixtureSHA256','fixtureSHA256After'),
                             ('binarySHA256','binarySHA256After'),('adjacentResourceSHA256','adjacentResourceSHA256After')]:
            if receipt[before]!=receipt[after]:receipt['verificationIssues'].append(before+' changed during verification')
        receipt['cliPassed']=sum(case['cliPassed'] for case in receipt['results'])
        receipt['mcpPassed']=sum(case['mcpPassed'] for case in receipt['results'])
        receipt['failedCases']=[case['id'] for case in receipt['results'] if not case['cliPassed'] or not case['mcpPassed']]
        receipt['passed']=not receipt['verificationIssues'] and not receipt['failedCases'] and len(receipt['results'])==receipt.get('caseCount')
        receipt['finishedAt']=datetime.now(timezone.utc).isoformat()
        args.output.parent.mkdir(parents=True,exist_ok=True);args.output.write_text(json.dumps(receipt,ensure_ascii=False,indent=2)+'\n')
    print(f"Rational projection: CLI {receipt['cliPassed']}/{receipt.get('caseCount',0)}, MCP {receipt['mcpPassed']}/{receipt.get('caseCount',0)}; {args.output}")
    if not receipt['passed']:print('; '.join(receipt['verificationIssues']+receipt['failedCases']),file=sys.stderr)
    return 0 if receipt['passed'] else 1


if __name__=='__main__':raise SystemExit(main())
