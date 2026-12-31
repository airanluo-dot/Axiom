#!/usr/bin/env python3
"""Verify structural list-result paths and closed-form lines over real CLI/MCP.

No Swift build or coordinate probe for shape occurs. Actual plotted coordinates
are checked against independent exact Fraction arithmetic after both processes
return; the expected paths and formulas are never sent to the product.
"""
import argparse
from datetime import datetime, timezone
from fractions import Fraction
import json
import math
from pathlib import Path
import platform
import sys

from release_gate import source_fingerprint
from test_exact_geometry_reference import PROTOCOL, decoded_lines, digest, run, unpack_cli, unpack_mcp
from test_formula_context_reference import git_metadata
from test_list_control_reference import adjacent_resources, shared_semver
from version import ROOT, version

FIXTURE = ROOT / 'Docs/ValidationCases/ConditionalComponentShapes.json'


def check(case, output, error):
    if error is not None:
        return ['Unexpected product error: ' + str(error)]
    if not isinstance(output, dict) or output.get('kind') != 'curveSeries' or output.get('dimension') != 2:
        return ['Expected the actual two-dimensional curve-series result']
    series = output.get('series', {})
    members = series.get('members', [])
    expected = case['expected']
    if not isinstance(members, list) or any(not isinstance(member, dict) for member in members):
        return ['Malformed curve members']
    issues = []
    if series.get('isList') is not True or [member.get('path') for member in members] != expected['paths']:
        issues.append('Component paths differ from the independently derived source structure')
    if len(members) != len(expected['members']):
        return issues + ['Missing or extra plotted components']
    if not members:
        if series.get('evaluationCount') != 0:
            issues.append('A wholly empty literal result must not evaluate an unselected branch')
        return issues
    for member, rule in zip(members, expected['members']):
        label = str(rule['path'])
        if member.get('componentError') is not None:
            issues.append(label + ': component error ' + str(member['componentError']))
            continue
        geometry = member.get('geometry')
        if not isinstance(geometry, dict) or not isinstance(geometry.get('segments'), list):
            issues.append(label + ': no real curve geometry')
            continue
        points = [point for segment in geometry['segments'] for point in segment]
        if len(points) < 3:
            issues.append(label + ': insufficient returned coordinates')
            continue
        signs = set()
        for point in points:
            try:
                x, y = point['x'], point['y']
                if isinstance(x, bool) or isinstance(y, bool) or not math.isfinite(x) or not math.isfinite(y):
                    raise ValueError('coordinates must be finite numbers')
                signs.add(-1 if x < 0 else 1)
                slope = rule['negativeSlope'] if x < 0 else rule['nonnegativeSlope']
                target = float(Fraction.from_float(float(x)) * slope)
                if y != target:
                    issues.append(label + ': coordinate does not equal correctly rounded analytic line value')
                    break
            except (ValueError, KeyError, TypeError, OverflowError) as exc:
                issues.append(label + ': malformed point: ' + str(exc))
                break
        if signs != {-1, 1}:
            issues.append(label + ': the requested range did not exercise both condition regions')
    return issues


def main(fixture_path=FIXTURE, default_output=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir', type=Path, default=ROOT / '.build/debug')
    parser.add_argument('--output', type=Path, default=default_output or ROOT / 'artifacts/list-control-shape/ReferenceResults.json')
    parser.add_argument('--baseline', action='store_true')
    parser.add_argument('--binary-provenance', type=Path)
    args = parser.parse_args()
    binaries, output = args.binary_dir.resolve(), args.output.resolve()
    receipt = {'schemaVersion': 1, 'startedAt': datetime.now(timezone.utc).isoformat(),
               'sourceCommit': git_metadata('rev-parse', 'HEAD'), 'sourceFingerprint': source_fingerprint(),
               'worktreeChanges': git_metadata('status', '--porcelain').splitlines(),
               'platform': platform.platform(), 'baselineOnly': args.baseline,
               'fixtureSHA256': digest(fixture_path), 'binaryDirectory': str(binaries),
               'binarySHA256': {}, 'transcripts': {}, 'results': [], 'verificationIssues': [],
               'scope': 'Fixed source-derived component paths and independent binary64 line coordinates; not full plotting, native UI or release acceptance.'}
    try:
        fixture = json.loads(fixture_path.read_text())
        cases = fixture['cases']
        if fixture.get('schemaVersion') != 1 or not cases or len({case['id'] for case in cases}) != len(cases):
            raise ValueError('Invalid or duplicate fixed fixtures')
        receipt['caseCount'] = len(cases)
        receipt['binarySHA256'] = {name: digest(binaries / name) for name in ['axiom', 'axiom-mcp']}
        receipt['adjacentResourceSHA256'] = adjacent_resources(binaries)
        if args.binary_provenance:
            provenance = args.binary_provenance.resolve()
            receipt['binaryProvenance'] = {'path': str(provenance), 'sha256': digest(provenance),
                                           'contents': json.loads(provenance.read_text())}
        requests = [('version', {'operation': 'version', 'arguments': {}})] + [(case['id'], case['request']) for case in cases]
        receipt['transcripts']['cli'] = run([str(binaries / 'axiom'), 'serve'], ''.join(json.dumps(request) + '\n' for _, request in requests))
        messages = [{'jsonrpc': '2.0', 'id': 'initialize', 'method': 'initialize', 'params': {
            'protocolVersion': PROTOCOL, 'capabilities': {}, 'clientInfo': {'name': 'axiom-list-shape-reference', 'version': '1'}}},
            {'jsonrpc': '2.0', 'method': 'notifications/initialized'}]
        messages += [{'jsonrpc': '2.0', 'id': key, 'method': 'tools/call', 'params': {'name': request['operation'], 'arguments': request['arguments']}}
                     for key, request in requests]
        receipt['transcripts']['mcp'] = run([str(binaries / 'axiom-mcp')], ''.join(json.dumps(message) + '\n' for message in messages))
        cli, issues = decoded_lines(receipt['transcripts']['cli'], 'CLI'); receipt['verificationIssues'] += issues
        mcp, issues = decoded_lines(receipt['transcripts']['mcp'], 'MCP'); receipt['verificationIssues'] += issues
        by_id = {reply.get('id'): reply for reply in mcp if isinstance(reply, dict)}
        if len(cli) != len(requests) or len(mcp) != len(requests) + 1 or set(by_id) != {'initialize'} | {key for key, _ in requests}:
            raise ValueError('Incomplete or duplicate protocol responses')
        init = by_id['initialize'].get('result', {})
        cli_version, error, issues = unpack_cli(cli[0]); receipt['verificationIssues'] += issues
        mcp_version, rpc_error, issues = unpack_mcp(by_id['version']); receipt['verificationIssues'] += issues
        if error is not None or rpc_error is not None or cli_version != mcp_version:
            raise ValueError('Executable version responses differ')
        semver = shared_semver(cli_version)
        if init.get('protocolVersion') != PROTOCOL or init.get('serverInfo', {}).get('version') != semver:
            raise ValueError('MCP initialization identity differs')
        receipt['executableVersion'] = cli_version
        expected = version()
        if not args.baseline and (semver != expected['semver'] or cli_version['build'] != expected['build']):
            raise ValueError('Actual binary version differs from checkout')
        for index, case in enumerate(cases, 1):
            first, first_error, first_issues = unpack_cli(cli[index])
            second, second_error, second_issues = unpack_mcp(by_id[case['id']])
            first_issues += check(case, first, first_error)
            second_issues += check(case, second, second_error)
            if first != second or first_error != second_error:
                second_issues.append('CLI/MCP decoded outcomes differ')
            receipt['results'].append({'id': case['id'], 'request': case['request'], 'expected': case['expected'],
                'analyticReference': case['analyticReference'], 'cli': cli[index], 'mcp': by_id[case['id']],
                'cliPassed': not first_issues, 'mcpPassed': not second_issues, 'cliIssues': first_issues, 'mcpIssues': second_issues})
    except Exception as exc:
        receipt['verificationIssues'].append(type(exc).__name__ + ': ' + str(exc))
    receipt['sourceFingerprintAfter'] = source_fingerprint()
    receipt['binarySHA256After'] = {name: digest(binaries / name) for name in receipt['binarySHA256']}
    if receipt['sourceFingerprintAfter'] != receipt['sourceFingerprint'] or receipt['binarySHA256After'] != receipt['binarySHA256']:
        receipt['verificationIssues'].append('Source or binaries changed during verification')
    receipt['failedCases'] = [case['id'] for case in receipt['results'] if not case['cliPassed'] or not case['mcpPassed']]
    receipt['passed'] = not receipt['verificationIssues'] and not receipt['failedCases'] and len(receipt['results']) == receipt.get('caseCount')
    receipt['finishedAt'] = datetime.now(timezone.utc).isoformat()
    output.parent.mkdir(parents=True, exist_ok=True); output.write_text(json.dumps(receipt, indent=2) + '\n')
    print(json.dumps({'passed': receipt['passed'], 'cases': len(receipt['results']), 'failedCases': receipt['failedCases'],
                      'verificationIssues': receipt['verificationIssues'], 'receipt': str(output)}))
    return 0 if receipt['passed'] else 1


if __name__ == '__main__':
    sys.exit(main())
