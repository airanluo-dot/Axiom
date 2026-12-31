#!/usr/bin/env python3
"""Verify fixed conic incidence references through the real CLI and MCP.

No build or runtime oracle is invoked. Only the requested geometry enters the
product; the independent expected values remain in the development checker.
"""
import argparse
from datetime import datetime, timezone
import json
from pathlib import Path
import platform
import sys

from release_gate import source_fingerprint
from test_arc_intersections_reference import exchange, record_case
from test_exact_geometry_reference import decoded_lines, digest, run, unpack_cli, unpack_mcp
from test_formula_context_reference import git_metadata
from test_list_control_reference import adjacent_resources, shared_semver
from version import ROOT, version

FIXTURE = ROOT/'Docs/ValidationCases/ConicPrecision.json'
OUTPUT = ROOT/'artifacts/conic-precision/ReferenceResults.json'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir', type=Path, default=ROOT/'.build/debug')
    parser.add_argument('--output', type=Path, default=OUTPUT)
    parser.add_argument('--baseline', action='store_true')
    parser.add_argument('--binary-source-commit', help='Explicit provenance of a retained baseline; not a build attestation')
    args = parser.parse_args()
    binary = args.binary_dir.resolve()
    receipt = {
        'schemaVersion': 1, 'startedAt': datetime.now(timezone.utc).isoformat(),
        'sourceCommit': git_metadata('rev-parse','HEAD'), 'sourceFingerprint': source_fingerprint(),
        'worktreeChanges': git_metadata('status','--porcelain').splitlines(),
        'baselineOnly': args.baseline, 'declaredBinarySourceCommit': args.binary_source_commit,
        'sourceVersion': version(), 'system': platform.system(), 'architecture': platform.machine(),
        'fixture': str(FIXTURE.relative_to(ROOT)), 'fixtureSHA256': digest(FIXTURE),
        'binaryDirectory': str(binary), 'binarySHA256': {}, 'adjacentResourceSHA256': {},
        'transcripts': {}, 'results': [], 'verificationIssues': [], 'swiftWasRun': False,
        'scope': 'Fixed conic incidence, exact topology and declared numerical limits. '
                 'No general quartic completeness, native UI, physical acceptance or Beta completion is inferred.',
    }
    try:
        fixture = json.loads(FIXTURE.read_text())
        cases = fixture['cases']
        if fixture['schemaVersion'] != 1 or not cases or len({c['id'] for c in cases}) != len(cases):
            raise ValueError('Invalid fixed conic fixture')
        if any(c['request']['operation'] != 'evaluate' or not c.get('analyticReference') for c in cases):
            raise ValueError('Each conic case needs an evaluation request and an independent reference')
        receipt['caseCount'] = len(cases)
        receipt['binarySHA256'] = {name: digest(binary/name) for name in ['axiom','axiom-mcp']}
        receipt['adjacentResourceSHA256'] = adjacent_resources(binary)
        execution = run([str(binary/'axiom'),'--version'])
        receipt['transcripts']['version'] = execution
        versions, issues = decoded_lines(execution,'CLI version')
        receipt['verificationIssues'] += issues
        if len(versions) != 1 or not isinstance(versions[0],dict):
            raise ValueError('Expected one executable version object')
        actual = receipt['version'] = versions[0]
        expected = version()
        if not args.baseline and (actual.get('version') != expected['semver'] or actual.get('build') != str(expected['build'])):
            raise ValueError('Executable version does not match the source checkout')
        requests = [('version',{'operation':'version','arguments':{}})] + [(case['id'],case['request']) for case in cases]
        responses = exchange(binary,requests,'conic-incidence',receipt,{'semver':actual['version']})
        receipt['versionResponses'] = {'cli':responses['version'][0],'mcp':responses['version'][1]}
        for name, reply, unpack in [('CLI',responses['version'][0],unpack_cli),('MCP',responses['version'][1],unpack_mcp)]:
            output, error, issues = unpack(reply)
            receipt['verificationIssues'] += issues
            if error is not None or shared_semver(output) != actual['version'] or str(output['build']) != actual['build']:
                receipt['verificationIssues'].append(name+' shared version differs from actual CLI version')
        for case in cases:
            result, _, _ = record_case(case,responses[case['id']])
            receipt['results'].append(result)
    except Exception as error:
        receipt['verificationIssues'].append(type(error).__name__+': '+str(error))
    finally:
        receipt['sourceFingerprintAfter'] = source_fingerprint()
        receipt['fixtureSHA256After'] = digest(FIXTURE)
        receipt['binarySHA256After'] = {name:digest(binary/name) for name in receipt['binarySHA256']}
        receipt['adjacentResourceSHA256After'] = adjacent_resources(binary)
        for before, after in [('sourceFingerprint','sourceFingerprintAfter'),('fixtureSHA256','fixtureSHA256After'),
                              ('binarySHA256','binarySHA256After'),('adjacentResourceSHA256','adjacentResourceSHA256After')]:
            if receipt[before] != receipt[after]:
                receipt['verificationIssues'].append(before+' changed during validation')
        receipt['cliPassed'] = sum(result['cliPassed'] for result in receipt['results'])
        receipt['mcpPassed'] = sum(result['mcpPassed'] for result in receipt['results'])
        receipt['failedCases'] = [result['id'] for result in receipt['results'] if not result['cliPassed'] or not result['mcpPassed']]
        receipt['passed'] = not receipt['verificationIssues'] and not receipt['failedCases'] and len(receipt['results']) == receipt.get('caseCount')
        receipt['finishedAt'] = datetime.now(timezone.utc).isoformat()
        args.output.parent.mkdir(parents=True,exist_ok=True)
        args.output.write_text(json.dumps(receipt,ensure_ascii=False,indent=2)+'\n')
    print(f"Conic references: CLI {receipt['cliPassed']}/{receipt.get('caseCount',0)}, MCP {receipt['mcpPassed']}/{receipt.get('caseCount',0)}; {args.output}")
    if not receipt['passed']:
        print('; '.join(receipt['verificationIssues']+receipt['failedCases']),file=sys.stderr)
    return 0 if receipt['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
