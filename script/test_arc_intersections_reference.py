#!/usr/bin/env python3
"""Check fixed closed-arc references through existing CLI and MCP executables.

This script never builds Swift. It sends only mathematical requests and saved
documents to the product; expected answers remain exclusively in this checker.
"""
import argparse
from datetime import datetime, timezone
import json
from pathlib import Path
import platform
import re
import sys
import time
import uuid

from release_gate import source_fingerprint
from test_exact_geometry_reference import (
    check as check_geometry, decoded_lines, digest, run, unpack_cli, unpack_mcp,
)
from test_formula_context_reference import git_metadata
from version import ROOT, version

FIXTURE = ROOT / 'Docs/ValidationCases/ArcIntersections.json'
OUTPUT = ROOT / 'artifacts/arc-intersections/ReferenceResults.json'
PROTOCOL = '2025-11-25'


def scalar_types(actual, expected):
    """Enforce type expectations in addition to the shared exact/ULP checks."""
    try:
        if 'numeric' in expected and expected.get('scalarType') == 'real':
            return [] if set(actual) == {'real'} else ['An approximate coordinate was relabeled as exact']
        if 'list' in expected:
            values, targets = actual['list']['_0'], expected['list']
        elif 'point' in expected:
            values, targets = actual['point']['_0']['coordinates'], expected['point']
        else:
            return []
        return [issue for value, target in zip(values, targets) for issue in scalar_types(value, target)]
    except (KeyError, TypeError, ValueError):
        return ['Malformed mathematical value while checking scalar types']


def check_action_document(case, output, error):
    if error is not None:
        return ['Unexpected document action error: ' + str(error)]
    if not isinstance(output, dict):
        return ['Missing editable document']
    original = case['request']['arguments']['document']
    expected = case['expected']
    issues = []
    for field in ['schemaVersion', 'id', 'title', 'mode', 'settings', 'variables']:
        if output.get(field) != original[field]:
            issues.append('An unrelated document field changed: ' + field)
    try:
        uuid.UUID(output['revision'])
        if output['revision'] == original['revision']:
            issues.append('The successful edit did not create a new revision')
    except (ValueError, TypeError, KeyError, AttributeError):
        issues.append('Missing document revision identifier')
    blocks = output.get('blocks')
    originals = {block['id']: block for block in original['blocks']}
    if not isinstance(blocks, list) or len(blocks) != len(originals) + 1 or any(not isinstance(block, dict) for block in blocks):
        return issues + ['The action must retain prior blocks and create exactly one editable value definition']
    if len({block.get('id') for block in blocks}) != len(blocks):
        issues.append('Document block identifiers are missing or duplicated')
    for identifier, previous in originals.items():
        retained = next((block for block in blocks if block.get('id') == identifier), None)
        if retained != previous:
            issues.append('A same-named user function was changed or removed during arc serialization')
    added = [block for block in blocks if block.get('id') not in originals]
    if len(added) != 1:
        return issues + ['The action did not return exactly one new arc definition']
    block = added[0]
    try:
        uuid.UUID(block['id'])
    except (ValueError, TypeError, KeyError, AttributeError):
        issues.append('Missing saved expression-block identifier')
    if block.get('kind') != 'expression' or block.get('enabled') is not True:
        issues.append('The arc was not saved as an enabled editable expression')
    source = block.get('source')
    if not isinstance(source, str) or not re.match(r'^\s*' + re.escape(expected['symbol']) + r'\s*=', source):
        return issues + ['The returned source does not bind the requested arc symbol']
    for fragment in expected['sourceContains']:
        if fragment.lower() not in source.lower():
            issues.append('The editable source lost its construction: ' + fragment)
    return issues


def check(case, output, error):
    if case['expected']['kind'] == 'action-document':
        return check_action_document(case, output, error)
    issues = check_geometry(case, output, error)
    if not issues and case['expected']['kind'] == 'evaluation':
        issues += scalar_types(output['value'], case['expected']['value'])
    return issues


def action_identity(output):
    """Compare semantic document contents while retaining both raw UUIDs."""
    if not isinstance(output, dict):
        return None
    result = {key: value for key, value in output.items() if key not in ['revision', 'blocks']}
    result['blocks'] = [{key: value for key, value in block.items() if key != 'id'}
                        for block in output.get('blocks', []) if isinstance(block, dict)]
    return result


def exchange(binary_dir, requests, label, receipt, expected_version):
    cli_input = ''.join(json.dumps(request, ensure_ascii=False) + '\n' for _, request in requests)
    cli_execution = run([str(binary_dir / 'axiom'), 'serve'], cli_input)
    messages = [{'jsonrpc': '2.0', 'id': 'initialize', 'method': 'initialize', 'params': {
        'protocolVersion': PROTOCOL, 'capabilities': {},
        'clientInfo': {'name': 'axiom-arc-reference', 'version': '1'}}},
        {'jsonrpc': '2.0', 'method': 'notifications/initialized'}]
    messages += [{'jsonrpc': '2.0', 'id': key, 'method': 'tools/call',
                  'params': {'name': request['operation'], 'arguments': request['arguments']}}
                 for key, request in requests]
    mcp_execution = run([str(binary_dir / 'axiom-mcp')],
                        ''.join(json.dumps(message, ensure_ascii=False) + '\n' for message in messages))
    receipt['transcripts'][label] = {'cli': cli_execution, 'mcp': mcp_execution}
    cli, issues = decoded_lines(cli_execution, label + ' CLI')
    receipt['verificationIssues'] += issues
    rpc, issues = decoded_lines(mcp_execution, label + ' MCP')
    receipt['verificationIssues'] += issues
    by_id = {}
    for reply in rpc:
        key = reply.get('id') if isinstance(reply, dict) else None
        if not isinstance(key, str) or key in by_id:
            receipt['verificationIssues'].append(label + ': missing or duplicate MCP response identifier')
        else:
            by_id[key] = reply
    if len(cli) != len(requests) or len(rpc) != len(requests) + 1 or set(by_id) != {'initialize'} | {key for key, _ in requests}:
        receipt['verificationIssues'].append(label + ': incomplete, extra or duplicate protocol responses')
    initialized = by_id.get('initialize', {}).get('result', {})
    if initialized.get('protocolVersion') != PROTOCOL or initialized.get('serverInfo', {}).get('version') != expected_version['semver']:
        receipt['verificationIssues'].append(label + ': MCP initialization protocol/server version differs')
    return {key: (cli[index] if index < len(cli) else None, by_id.get(key))
            for index, (key, _) in enumerate(requests)}


def record_case(case, replies):
    cli_reply, mcp_reply = replies
    cli_output, cli_error, cli_issues = unpack_cli(cli_reply)
    mcp_output, mcp_error, mcp_issues = unpack_mcp(mcp_reply)
    cli_issues += check(case, cli_output, cli_error)
    mcp_issues += check(case, mcp_output, mcp_error)
    if case['expected']['kind'] == 'action-document':
        match = action_identity(cli_output) == action_identity(mcp_output)
    else:
        match = cli_output == mcp_output
    if not match or cli_error != mcp_error:
        mcp_issues.append('CLI and MCP decoded mathematical/document outcomes differ')
    return {'id': case['id'], 'request': case['request'], 'expected': case['expected'],
            'analyticReference': case['analyticReference'], 'cli': cli_reply, 'mcp': mcp_reply,
            'cliPassed': not cli_issues, 'mcpPassed': not mcp_issues,
            'cliIssues': cli_issues, 'mcpIssues': mcp_issues}, cli_output, mcp_output


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir', type=Path, default=ROOT / '.build/debug')
    parser.add_argument('--output', type=Path, default=OUTPUT)
    parser.add_argument('--skip-build', action='store_true', help='Compatibility flag; this script always uses existing binaries')
    args = parser.parse_args()
    binary_dir, output_path = args.binary_dir.resolve(), args.output.resolve()
    clock = time.perf_counter()
    receipt = {'schemaVersion': 1, 'startedAt': datetime.now(timezone.utc).isoformat(),
               'sourceCommit': git_metadata('rev-parse', 'HEAD'), 'sourceFingerprint': source_fingerprint(),
               'worktreeChanges': git_metadata('status', '--porcelain').splitlines(),
               'fixture': str(FIXTURE.relative_to(ROOT)), 'fixtureSHA256': digest(FIXTURE),
               'system': platform.system(), 'architecture': platform.machine(),
               'binaryDirectory': str(binary_dir), 'binarySHA256': {}, 'transcripts': {},
               'results': [], 'roundTripResults': [], 'verificationIssues': [],
               'scope': 'Fixed independent circular-arc mathematics and editable-source round trips through actual CLI/MCP; not full geometry or first-Beta acceptance.'}
    try:
        fixture = json.loads(FIXTURE.read_text())
        cases = fixture['cases']
        if fixture['schemaVersion'] != 1 or not cases or len({case['id'] for case in cases}) != len(cases):
            raise ValueError('Invalid or duplicate independent fixture cases')
        if any(case['request']['operation'] not in ['evaluate', 'document.action'] or case['id'] in ['version', 'initialize'] for case in cases):
            raise ValueError('Unexpected fixture operation or reserved response identifier')
        receipt['caseCount'] = len(cases)
        receipt['expectedRoundTripCount'] = sum(2 * len(case['expected']['evaluations'])
            for case in cases if case['expected']['kind'] == 'action-document')
        receipt['binarySHA256'] = {name: digest(binary_dir / name) for name in ['axiom', 'axiom-mcp']}
        expected_version = version()
        execution = run([str(binary_dir / 'axiom'), '--version'])
        receipt['transcripts']['version'] = execution
        versions, issues = decoded_lines(execution, 'CLI version')
        receipt['verificationIssues'] += issues
        if len(versions) != 1 or not isinstance(versions[0], dict):
            raise ValueError('Expected exactly one executable version object')
        receipt['version'] = versions[0]
        if versions[0].get('build') != str(expected_version['build']) or versions[0].get('version') != expected_version['semver']:
            raise ValueError('Executable version does not match current source; use the coordinated build before verification')

        requests = [('version', {'operation': 'version', 'arguments': {}})] + [(case['id'], case['request']) for case in cases]
        responses = exchange(binary_dir, requests, 'primary', receipt, expected_version)
        expected_release = {key: expected_version[key] for key in ['major', 'minor', 'patch', 'prerelease', 'build', 'product']}
        receipt['versionResponses'] = {'cli': responses['version'][0], 'mcp': responses['version'][1]}
        for protocol, reply, unpack in [('CLI', responses['version'][0], unpack_cli), ('MCP', responses['version'][1], unpack_mcp)]:
            output, error, issues = unpack(reply)
            receipt['verificationIssues'] += issues
            if error is not None or output != expected_release:
                receipt['verificationIssues'].append(protocol + ' shared version operation differs from current source')

        roundtrips = []
        for case in cases:
            result, cli_output, mcp_output = record_case(case, responses[case['id']])
            receipt['results'].append(result)
            if case['expected']['kind'] != 'action-document':
                continue
            for origin, document in [('cli', cli_output), ('mcp', mcp_output)]:
                if not isinstance(document, dict):
                    continue
                for index, reference in enumerate(case['expected']['evaluations']):
                    # Transmit the document actually returned by that protocol.
                    # Do not repair source, swap IDs, or insert expected geometry.
                    roundtrips.append({'id': origin + '-' + case['id'] + '-' + str(index),
                        'request': {'operation': 'evaluate', 'arguments': {
                            'document': document, 'expression': reference['expression']}},
                        'expected': reference['expected'], 'analyticReference': case['analyticReference']})
        if roundtrips:
            responses = exchange(binary_dir, [(case['id'], case['request']) for case in roundtrips],
                                 'returned-document-round-trips', receipt, expected_version)
            for case in roundtrips:
                result, _, _ = record_case(case, responses[case['id']])
                receipt['roundTripResults'].append(result)
        if len(receipt['roundTripResults']) != receipt['expectedRoundTripCount']:
            receipt['verificationIssues'].append('Missing required evaluations of actual returned documents')
    except Exception as error:
        receipt['verificationIssues'].append(type(error).__name__ + ': ' + str(error))
    finally:
        try:
            receipt['sourceFingerprintAfter'] = source_fingerprint()
            receipt['fixtureSHA256After'] = digest(FIXTURE)
            receipt['binarySHA256After'] = {name: digest(binary_dir / name) for name in receipt['binarySHA256']}
        except OSError as error:
            receipt['verificationIssues'].append('Could not recheck unchanged inputs: ' + str(error))
            receipt.setdefault('sourceFingerprintAfter', None)
            receipt.setdefault('fixtureSHA256After', None)
            receipt.setdefault('binarySHA256After', {})
        if receipt['sourceFingerprintAfter'] != receipt['sourceFingerprint']:
            receipt['verificationIssues'].append('Source changed during verification')
        if receipt['fixtureSHA256After'] != receipt['fixtureSHA256'] or receipt['binarySHA256After'] != receipt['binarySHA256']:
            receipt['verificationIssues'].append('Fixture or executable changed during verification')
        receipt['failedCases'] = [result['id'] for result in receipt['results'] + receipt['roundTripResults']
                                  if not result['cliPassed'] or not result['mcpPassed']]
        receipt['roundTripCount'] = len(receipt['roundTripResults'])
        receipt['passed'] = not receipt['verificationIssues'] and not receipt['failedCases'] and len(receipt['results']) == receipt.get('caseCount')
        finished = datetime.now(timezone.utc).isoformat()
        receipt.update(recordedAt=finished, finishedAt=finished, elapsedMilliseconds=(time.perf_counter() - clock) * 1000)
        output_path.parent.mkdir(parents=True, exist_ok=True)
        output_path.write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + '\n')
    if not receipt['passed']:
        print('Closed-arc verification failed: ' + '; '.join(receipt['verificationIssues'] + receipt['failedCases']), file=sys.stderr)
        return 1
    print(f"{receipt['caseCount']} independent arc cases and {receipt['roundTripCount']} returned-document checks passed through actual CLI/MCP. Receipt: {output_path}")
    return 0


if __name__ == '__main__':
    sys.exit(main())
