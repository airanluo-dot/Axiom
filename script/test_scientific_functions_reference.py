#!/usr/bin/env python3
"""Fixed independent FN-001..040 checks through actual CLI and MCP binaries."""
import argparse
from datetime import datetime, timezone
import json
import math
from pathlib import Path
import platform

from release_gate import source_fingerprint
from test_exact_geometry_reference import PROTOCOL, decoded_lines, digest, run, unpack_cli, unpack_mcp
from test_formula_context_reference import check_evaluation, git_metadata
from test_list_control_reference import adjacent_resources
from version import ROOT, version

FIXTURE = ROOT/'Docs/ValidationCases/ScientificFunctions.json'


def check(case, value, error):
    reference = case['expected']
    if 'error' in reference:
        if not isinstance(error, dict) or error.get('code') != reference['error'] or not error.get('message'):
            return ['Expected a diagnostic with code '+reference['error']]
        return []
    if error is not None:
        return ['Unexpected operation error: '+str(error)]
    if 'exact' in reference:
        return check_evaluation(value, reference)
    try:
        actual = value['value']['real']['_0']
        target = float.fromhex(reference['realHex'])
        if (value['exact'] is not False or type(actual) not in (int,float)
                or not math.isfinite(actual) or not value['text']):
            return ['Missing finite, approximate, typed binary64 result']
        if actual == 0 and target != 0:
            return ['A representable nonzero component was lost']
        if abs(actual-target) > math.ulp(target)*reference['maxULPs']:
            return [f'Expected {target!r}, received {actual!r}']
    except (KeyError, TypeError, ValueError, ArithmeticError) as exc:
        return ['Malformed binary64 response: '+str(exc)]
    return []


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir', type=Path, default=ROOT/'.build/debug')
    parser.add_argument('--output', type=Path, default=ROOT/'artifacts/scientific-functions/ReferenceResults.json')
    parser.add_argument('--baseline', action='store_true', help='Use frozen helpers with their adjacent source.txt receipt')
    args = parser.parse_args()
    binary = args.binary_dir.resolve()
    def inputs():
        return {'fingerprint': source_fingerprint(), 'scriptSHA256': digest(Path(__file__)),
                'fixtureSHA256': digest(FIXTURE),
                'binarySHA256': {name:digest(binary/name) for name in ('axiom','axiom-mcp')},
                'adjacentResourceSHA256': adjacent_resources(binary)}
    receipt = {'schemaVersion':1, 'startedAt':datetime.now(timezone.utc).isoformat(),
               'sourceCommit':git_metadata('rev-parse','HEAD'),
               'worktreeChanges':git_metadata('status','--porcelain').splitlines(), 'inputs':inputs(),
               'system':platform.system(), 'architecture':platform.machine(), 'baselineOnly':args.baseline,
               'transcripts':{}, 'results':[], 'verificationIssues':[],
               'scope':'Selected FN-001..040 executable checks. No complete feature or physical acceptance.'}
    records, issues = receipt['transcripts'], receipt['verificationIssues']
    cases = json.loads(FIXTURE.read_text())['cases']
    requirements = sorted({r['requirement'] for r in cases})
    if requirements != [f'FN-{i:03}' for i in range(1,41)] or len(cases) != len({r['id'] for r in cases}):
        raise ValueError('Incomplete or duplicate scientific-function fixture')
    if args.baseline:
        commit, fingerprint = (binary/'source.txt').read_text().splitlines()
        receipt['frozenBinarySource'] = {'sourceCommit':commit, 'sourceFingerprint':fingerprint}
    try:
        records['version'] = run([binary/'axiom','--version'])
        versions, problems = decoded_lines(records['version'],'version')
        issues.extend(problems)
        if len(versions) != 1:
            raise ValueError('Invalid helper version response')
        actual = receipt['version'] = versions[0]
        if not args.baseline and (actual['version'] != version()['semver'] or actual['build'] != str(version()['build'])):
            issues.append('Helper and canonical version metadata differ')
        requests = [{'operation':'evaluate', 'arguments':case['arguments']} for case in cases]
        records['CLI'] = run([binary/'axiom','serve'], ''.join(json.dumps(q)+'\n' for q in requests))
        cli, problems = decoded_lines(records['CLI'],'CLI')
        issues.extend(problems)
        messages = [{'jsonrpc':'2.0', 'id':'initialize', 'method':'initialize', 'params':{
            'protocolVersion':PROTOCOL, 'capabilities':{}, 'clientInfo':{'name':'axiom-scientific-reference','version':'1'}}},
            {'jsonrpc':'2.0', 'method':'notifications/initialized'}]
        messages.extend({'jsonrpc':'2.0', 'id':row['id'], 'method':'tools/call',
                         'params':{'name':'evaluate','arguments':row['arguments']}} for row in cases)
        records['MCP'] = run([binary/'axiom-mcp'], ''.join(json.dumps(q)+'\n' for q in messages))
        rpc, problems = decoded_lines(records['MCP'],'MCP')
        issues.extend(problems)
        by_id = {row['id']:row for row in rpc}
        if len(cli) != len(cases) or len(rpc) != len(cases)+1 or set(by_id) != {c['id'] for c in cases}|{'initialize'}:
            issues.append('Missing, duplicate or unexpected protocol replies')
        initialized = by_id['initialize']['result']
        if initialized['protocolVersion'] != PROTOCOL or initialized['serverInfo']['version'] != actual['version']:
            issues.append('MCP version/handshake differs')
        for i, case in enumerate(cases):
            a, e, left = unpack_cli(cli[i] if i < len(cli) else None)
            b, f, right = unpack_mcp(by_id.get(case['id']))
            left += check(case,a,e)
            right += check(case,b,f)
            if a != b or e != f:
                right.append('CLI/MCP responses differ')
            receipt['results'].append({'id':case['id'], 'requirement':case['requirement'],
                'request':requests[i], 'expected':case['expected'],
                'CLI':{'result':a, 'error':e, 'passed':not left, 'issues':left},
                'MCP':{'result':b, 'error':f, 'passed':not right, 'issues':right}})
    except (ValueError, TypeError, ArithmeticError, KeyError, IndexError) as exc:
        issues.append(str(exc))
    if inputs() != receipt['inputs']:
        issues.append('Source, fixtures, helpers or resources changed during verification')
    receipt['caseCount'] = len(cases)
    receipt['byRequirement'] = {}
    for requirement in requirements:
        rows = [r for r in receipt['results'] if r['requirement'] == requirement]
        receipt['byRequirement'][requirement] = {'caseCount':sum(r['requirement'] == requirement for r in cases),
            **{key:sum(r[key]['passed'] for r in rows) for key in ('CLI','MCP')}}
    for key in ('CLI','MCP'):
        receipt[key.lower()+'Passed'] = sum(r[key]['passed'] for r in receipt['results'])
    receipt['passed'] = not issues and receipt['cliPassed'] == receipt['mcpPassed'] == len(cases)
    receipt['finishedAt'] = datetime.now(timezone.utc).isoformat()
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(receipt, indent=2, allow_nan=False)+'\n')
    print(json.dumps({k:receipt[k] for k in ('caseCount','cliPassed','mcpPassed','verificationIssues','passed')}))
    return 0 if receipt['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
