#!/usr/bin/env python3
"""Check exact geometry and ordering references through existing CLI/MCP binaries.

This verification script never builds Swift or supplies a computed answer to
the product. The fixture contains independent elementary and IEEE references.
"""
import argparse
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import platform
import subprocess
import sys
import time

from release_gate import source_fingerprint
from test_formula_context_reference import check_value as check_scalar_value, git_metadata
from version import ROOT, version

FIXTURE = ROOT / 'Docs/ValidationCases/ExactGeometryAndOrdering.json'
OUTPUT = ROOT / 'artifacts/exact-geometry/ReferenceResults.json'
PROTOCOL = '2025-11-25'


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def run(command, stdin=None):
    started = datetime.now(timezone.utc).isoformat()
    clock = time.perf_counter()
    record = {'command': [str(x) for x in command], 'stdin': stdin, 'startedAt': started}
    try:
        result = subprocess.run(command, cwd=ROOT, input=stdin, text=True,
                                capture_output=True, timeout=180, check=False)
        record.update(exitCode=result.returncode, stdout=result.stdout, stderr=result.stderr)
    except subprocess.TimeoutExpired as error:
        def text(value):
            return value.decode('utf-8', errors='replace') if isinstance(value, bytes) else value or ''
        record.update(timeoutSeconds=180, stdout=text(error.stdout), stderr=text(error.stderr))
    except OSError as error:
        record.update(executionError=str(error), stdout='', stderr='')
    record.update(finishedAt=datetime.now(timezone.utc).isoformat(),
                  elapsedMilliseconds=(time.perf_counter() - clock) * 1000)
    return record


def decoded_lines(record, protocol):
    issues = []
    if record.get('exitCode') != 0:
        issues.append(protocol + ' process failed, timed out, or could not start')
    if record.get('stderr'):
        issues.append(protocol + ' wrote diagnostics to stderr')
    try:
        replies = [json.loads(line) for line in record.get('stdout', '').splitlines()]
    except (ValueError, TypeError) as error:
        return [], issues + [protocol + ' returned malformed JSON: ' + str(error)]
    return replies, issues


def check_value(actual, expected):
    """Extend the established scalar checker with public point/Boolean tags."""
    if not isinstance(actual, dict) or len(actual) != 1:
        return ['Missing or malformed typed mathematical value']
    try:
        if 'point' in expected:
            coordinates = actual['point']['_0']['coordinates']
            reference = expected['point']
            if not isinstance(coordinates, list) or len(coordinates) != len(reference):
                return ['Point dimension differs']
            return [f'point[{index}]: {issue}'
                    for index, (coordinate, target) in enumerate(zip(coordinates, reference))
                    for issue in check_value(coordinate, target)]
        if 'boolean' in expected:
            value = actual['boolean']['_0']
            return [] if type(value) is bool and value is expected['boolean'] else ['Boolean truth value differs']
        if 'list' in expected:
            values, references = actual['list']['_0'], expected['list']
            if not isinstance(values, list) or len(values) != len(references):
                return ['List cardinality differs']
            return [f'list[{index}]: {issue}'
                    for index, (value, reference) in enumerate(zip(values, references))
                    for issue in check_value(value, reference)]
        return check_scalar_value(actual, expected)
    except (ValueError, TypeError, KeyError, IndexError) as error:
        return ['Malformed typed value: ' + str(error)]


def check(case, output, error):
    expected = case['expected']
    if expected['kind'] == 'error':
        if not isinstance(error, dict) or error.get('code') != expected['code']:
            return ['Expected the explicit error ' + expected['code']]
        message = error.get('message')
        if not isinstance(message, str) or not message:
            return ['Expected a nonempty diagnostic message']
        return ['Missing diagnostic distinction: ' + fragment
                for fragment in expected.get('messageContains', []) if fragment.lower() not in message.lower()]
    if error is not None:
        return ['Unexpected mathematical operation error: ' + str(error)]
    if not isinstance(output, dict) or 'value' not in output:
        return ['Missing structured evaluation result']
    issues = check_value(output['value'], expected['value'])
    if output.get('exact') is not expected['exact']:
        issues.append('Exactness metadata differs from the retained input/output types')
    if not isinstance(output.get('text'), str):
        issues.append('Missing display text')
    return issues


def unpack_cli(reply):
    if not isinstance(reply, dict) or type(reply.get('ok')) is not bool:
        return None, None, ['Missing CLI serve envelope']
    if reply['ok']:
        if 'result' not in reply or 'error' in reply:
            return None, None, ['Malformed CLI success envelope']
        return reply['result'], None, []
    if not isinstance(reply.get('error'), dict) or 'result' in reply:
        return None, None, ['Malformed CLI error envelope']
    return None, reply['error'], []


def unpack_mcp(reply, *, numeric_scalar=False):
    if not isinstance(reply, dict) or reply.get('jsonrpc') != '2.0' or 'error' in reply:
        return None, None, ['Missing tool result or unexpected JSON-RPC transport error']
    tool = reply.get('result')
    if not isinstance(tool, dict) or type(tool.get('isError')) is not bool:
        return None, None, ['Missing MCP tool success/error classification']
    structured = tool.get('structuredContent')
    if not isinstance(structured, dict):
        return None, None, ['MCP structuredContent must be an object']
    # Only fixtures that explicitly declare a numeric scalar may use the
    # result envelope. Never infer the operation contract from a response.
    if numeric_scalar and not tool['isError']:
        if set(structured) != {'result'} or type(structured['result']) not in (int, float):
            return None, None, ['Expected exactly one numeric MCP result']
        structured = structured['result']
    error = structured.get('error') if tool['isError'] else None
    output = None if tool['isError'] else structured
    issues = []
    if tool['isError'] and (set(structured) != {'error'} or not isinstance(error, dict)):
        issues.append('Malformed MCP operation-error payload')
    content = tool.get('content')
    if not isinstance(content, list) or len(content) != 1 or not isinstance(content[0], dict) or content[0].get('type') != 'text':
        issues.append('Expected one raw MCP text response')
    else:
        try:
            if json.loads(content[0]['text']) != (error if tool['isError'] else output):
                issues.append('MCP text and structured response disagree')
        except (ValueError, TypeError, KeyError):
            issues.append('MCP text response is not valid JSON')
    return output, error, issues


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir', type=Path, default=ROOT / '.build/debug')
    parser.add_argument('--output', type=Path, default=OUTPUT)
    args = parser.parse_args()
    binary_dir = args.binary_dir.resolve()
    output_path = args.output.resolve()
    started = datetime.now(timezone.utc).isoformat()
    clock = time.perf_counter()
    receipt = {'schemaVersion': 1, 'startedAt': started,
               'sourceCommit': git_metadata('rev-parse', 'HEAD'),
               'sourceFingerprint': source_fingerprint(),
               'worktreeChanges': git_metadata('status', '--porcelain').splitlines(),
               'fixture': str(FIXTURE.relative_to(ROOT)), 'fixtureSHA256': digest(FIXTURE),
               'system': platform.system(), 'architecture': platform.machine(),
               'binaryDirectory': str(binary_dir), 'binarySHA256': {},
               'transcripts': {}, 'results': [], 'verificationIssues': [],
               'scope': 'Fixed independent mathematics through real local CLI/MCP; not full geometry, native UI, or first-Beta acceptance.'}
    try:
        fixture = json.loads(FIXTURE.read_text())
        cases = fixture['cases']
        if fixture['schemaVersion'] != 1 or not cases or len({x['id'] for x in cases}) != len(cases):
            raise ValueError('Invalid or duplicate independent fixture cases')
        if any(x['request']['operation'] != 'evaluate' for x in cases):
            raise ValueError('This bounded checker requires evaluate-operation result objects')
        receipt['caseCount'] = len(cases)
        receipt['binarySHA256'] = {name: digest(binary_dir / name) for name in ['axiom', 'axiom-mcp']}
        expected_version = version()
        version_execution = run([str(binary_dir / 'axiom'), '--version'])
        receipt['transcripts']['version'] = version_execution
        version_replies, issues = decoded_lines(version_execution, 'CLI version')
        receipt['verificationIssues'] += issues
        if len(version_replies) != 1 or not isinstance(version_replies[0], dict):
            raise ValueError('Expected exactly one CLI version object')
        actual_version = version_replies[0]
        receipt['version'] = actual_version
        if actual_version.get('build') != str(expected_version['build']) or actual_version.get('version') != expected_version['semver']:
            raise ValueError('Executable version does not match current source; build before verification')

        version_request = {'operation': 'version', 'arguments': {}}
        requests = [('version', version_request)] + [(x['id'], x['request']) for x in cases]
        cli_input = ''.join(json.dumps(request, ensure_ascii=False) + '\n' for _, request in requests)
        receipt['transcripts']['cli'] = run([str(binary_dir / 'axiom'), 'serve'], cli_input)
        messages = [{'jsonrpc': '2.0', 'id': 'initialize', 'method': 'initialize', 'params': {
            'protocolVersion': PROTOCOL, 'capabilities': {},
            'clientInfo': {'name': 'axiom-exact-geometry-reference', 'version': '1'}}},
            {'jsonrpc': '2.0', 'method': 'notifications/initialized'}]
        messages += [{'jsonrpc': '2.0', 'id': key, 'method': 'tools/call',
                      'params': {'name': request['operation'], 'arguments': request['arguments']}}
                     for key, request in requests]
        receipt['transcripts']['mcp'] = run([str(binary_dir / 'axiom-mcp')],
            ''.join(json.dumps(message, ensure_ascii=False) + '\n' for message in messages))
        cli, issues = decoded_lines(receipt['transcripts']['cli'], 'CLI')
        receipt['verificationIssues'] += issues
        rpc, issues = decoded_lines(receipt['transcripts']['mcp'], 'MCP')
        receipt['verificationIssues'] += issues
        by_id = {}
        for reply in rpc:
            key = reply.get('id') if isinstance(reply, dict) else None
            if not isinstance(key, str) or key in by_id:
                receipt['verificationIssues'].append('MCP returned a missing or duplicate response identifier')
            else:
                by_id[key] = reply
        if len(cli) != len(requests) or len(rpc) != len(messages) - 1 or set(by_id) != {'initialize'} | {key for key, _ in requests}:
            receipt['verificationIssues'].append('Incomplete, extra, or duplicate protocol responses')
        initialized = by_id.get('initialize', {}).get('result', {})
        if initialized.get('protocolVersion') != PROTOCOL or initialized.get('serverInfo', {}).get('version') != expected_version['semver']:
            receipt['verificationIssues'].append('MCP initialization protocol/server version differs')
        receipt['initialization'] = by_id.get('initialize')
        expected_release = {key: expected_version[key] for key in ['major', 'minor', 'patch', 'prerelease', 'build', 'product']}
        cli_version, error, issues = unpack_cli(cli[0] if cli else None)
        receipt['verificationIssues'] += issues
        if error is not None or cli_version != expected_release:
            receipt['verificationIssues'].append('CLI shared version operation differs from current source')
        mcp_version, error, issues = unpack_mcp(by_id.get('version'))
        receipt['verificationIssues'] += issues
        if error is not None or mcp_version != expected_release:
            receipt['verificationIssues'].append('MCP shared version operation differs from current source')
        receipt['versionResponses'] = {'cli': cli[0] if cli else None, 'mcp': by_id.get('version')}

        for index, case in enumerate(cases, start=1):
            cli_reply = cli[index] if index < len(cli) else None
            mcp_reply = by_id.get(case['id'])
            cli_output, cli_error, cli_issues = unpack_cli(cli_reply)
            mcp_output, mcp_error, mcp_issues = unpack_mcp(mcp_reply)
            cli_issues += check(case, cli_output, cli_error)
            mcp_issues += check(case, mcp_output, mcp_error)
            if cli_output != mcp_output or cli_error != mcp_error:
                mcp_issues.append('CLI and MCP decoded mathematical outcomes differ')
            receipt['results'].append({'id': case['id'], 'request': case['request'],
                'expected': case['expected'], 'analyticReference': case['analyticReference'],
                'cli': cli_reply, 'mcp': mcp_reply,
                'cliPassed': not cli_issues, 'mcpPassed': not mcp_issues,
                'cliIssues': cli_issues, 'mcpIssues': mcp_issues})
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
        receipt['failedCases'] = [x['id'] for x in receipt['results'] if not x['cliPassed'] or not x['mcpPassed']]
        receipt['passed'] = not receipt['verificationIssues'] and not receipt['failedCases'] and len(receipt['results']) == receipt.get('caseCount')
        finished = datetime.now(timezone.utc).isoformat()
        receipt.update(recordedAt=finished, finishedAt=finished, elapsedMilliseconds=(time.perf_counter() - clock) * 1000)
        output_path.parent.mkdir(parents=True, exist_ok=True)
        output_path.write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + '\n')
    if not receipt['passed']:
        print('Exact geometry/ordering verification failed: ' + '; '.join(receipt['verificationIssues'] + receipt['failedCases']), file=sys.stderr)
        return 1
    print(f"{receipt['caseCount']} independent exact geometry/ordering cases passed through actual CLI and MCP. Receipt: {output_path}")
    return 0


if __name__ == '__main__':
    sys.exit(main())
