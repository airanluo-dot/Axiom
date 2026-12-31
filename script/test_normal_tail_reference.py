#!/usr/bin/env python3
"""Fixed independent normal-tail, inverse-CDF and z-test cases on real CLI/MCP."""
import argparse
from datetime import datetime, timezone
import json
import math
from pathlib import Path
import platform
import subprocess
import release_gate
from test_exact_geometry_reference import PROTOCOL, decoded_lines, digest, run, unpack_cli
from test_formula_context_reference import git_metadata
from test_list_control_reference import adjacent_resources
from version import ROOT, version

FIXTURE = ROOT / 'Docs/ValidationCases/NormalTailAccuracy.json'


def inspect_source(path):
    path = path.resolve()
    def git(*arguments):
        return subprocess.check_output(['git', '-c', 'safe.directory=' + str(path), *arguments], cwd=path, text=True).strip()
    original = release_gate.ROOT
    try:
        release_gate.ROOT = path
        fingerprint = release_gate.source_fingerprint()
    finally:
        release_gate.ROOT = original
    return {'path': str(path), 'head': git('rev-parse', 'HEAD'), 'fingerprint': fingerprint,
            'worktreeChanges': git('status', '--porcelain').splitlines()}


def unpack_tool(reply, scalar):
    try:
        if reply.get('jsonrpc') != '2.0' or 'error' in reply: raise ValueError('Unexpected transport response')
        tool = reply['result']
        if type(tool.get('isError')) is not bool: raise ValueError('Missing MCP error classification')
        structured = tool['structuredContent']
        if not isinstance(structured, dict): raise ValueError('MCP structuredContent is not an object')
        error = structured['error'] if tool['isError'] else None
        output = None if tool['isError'] else structured['result'] if scalar else structured
        content = tool['content']
        if len(content) != 1 or content[0]['type'] != 'text': raise ValueError('Expected one MCP text reply')
        if json.loads(content[0]['text']) != (error if tool['isError'] else output): raise ValueError('MCP text/structured reply differs')
        return output, error, []
    except (KeyError, TypeError, ValueError, IndexError) as error:
        return None, None, ['Malformed MCP reply: ' + str(error)]


def check(case, output, error):
    if case.get('expectedError'):
        return [] if isinstance(error, dict) and error.get('code') == case['expectedError'] else ['Expected the original finite-range/endpoint error']
    if error is not None: return ['Unexpected operation error: ' + str(error)]
    try:
        operation = case['request']['operation']
        actual = output['pValue'] if operation == 'statistics' else output['value']['real']['_0'] if operation == 'evaluate' else output
        if type(actual) not in (int, float) or not math.isfinite(actual): raise ValueError('Expected a finite numeric result')
        expected = float.fromhex(case['binary64Hex'])
        if expected == 0:
            return [] if actual == 0 else ['Expected genuine final binary64 underflow/zero']
        if actual == 0: return ['A representable nonzero result was lost']
        tolerance = abs(expected) * case['relativeTolerance']
        if abs(actual - expected) > tolerance:
            return [f'Actual {actual!r} differs from independent {expected!r}']
        return []
    except (KeyError, TypeError, ValueError, ArithmeticError) as failure:
        return [str(failure)]


def main(*, fixture_path=FIXTURE, default_output=ROOT / 'artifacts/normal-tail/ReferenceResults.json',
         checker=Path(__file__), suite='normal-tail', scope=__doc__):
    parser = argparse.ArgumentParser(description=scope)
    parser.add_argument('--binary-dir', type=Path, default=ROOT / '.build/debug')
    parser.add_argument('--output', type=Path, default=default_output)
    parser.add_argument('--baseline', action='store_true')
    parser.add_argument('--binary-source-root', type=Path)
    args = parser.parse_args(); binary = args.binary_dir.resolve()
    cases = json.loads(fixture_path.read_text())['cases']
    if not cases or len({case['id'] for case in cases}) != len(cases):
        raise ValueError('Empty reference suite or duplicate case IDs')
    receipt = {'schemaVersion': 1, 'startedAt': datetime.now(timezone.utc).isoformat(),
        'sourceCommit': git_metadata('rev-parse', 'HEAD'), 'sourceFingerprint': release_gate.source_fingerprint(),
        'worktreeChanges': git_metadata('status', '--porcelain').splitlines(),
        'system': platform.system(), 'architecture': platform.machine(), 'baselineOnly': args.baseline,
        'binarySHA256': {name: digest(binary / name) for name in ('axiom', 'axiom-mcp')},
        'adjacentResourceSHA256': adjacent_resources(binary), 'fixtureSHA256': digest(fixture_path),
        'fixture': str(fixture_path.relative_to(ROOT)), 'entryPointSHA256': digest(checker),
        'scriptSHA256': digest(Path(__file__)), 'caseCount': len(cases), 'results': [], 'transcripts': {}, 'verificationIssues': [],
        'scope': scope + ' These checks do not establish full statistics or native acceptance.'}
    if args.binary_source_root: receipt['separatelyInspectedBinarySource'] = inspect_source(args.binary_source_root)
    try:
        vr = run([binary / 'axiom', '--version']); receipt['transcripts']['version'] = vr
        versions, issues = decoded_lines(vr, 'version'); receipt['verificationIssues'] += issues
        if len(versions) != 1: raise ValueError('Expected one executable version')
        receipt['version'] = versions[0]
        if not args.baseline and (versions[0]['version'] != version()['semver'] or versions[0]['build'] != str(version()['build'])):
            raise ValueError('Built executable resources differ from this checkout version')
        cr = run([binary / 'axiom', 'serve'], ''.join(json.dumps(row['request']) + '\n' for row in cases))
        receipt['transcripts']['CLI'] = cr; cli, issues = decoded_lines(cr, 'CLI'); receipt['verificationIssues'] += issues
        messages = [{'jsonrpc': '2.0', 'id': 'initialize', 'method': 'initialize', 'params':
            {'protocolVersion': PROTOCOL, 'capabilities': {}, 'clientInfo': {'name': 'axiom-' + suite + '-reference', 'version': '1'}}},
            {'jsonrpc': '2.0', 'method': 'notifications/initialized'}]
        messages += [{'jsonrpc': '2.0', 'id': row['id'], 'method': 'tools/call', 'params':
            {'name': row['request']['operation'], 'arguments': row['request']['arguments']}} for row in cases]
        mr = run([binary / 'axiom-mcp'], ''.join(json.dumps(message) + '\n' for message in messages))
        receipt['transcripts']['MCP'] = mr; replies, issues = decoded_lines(mr, 'MCP'); receipt['verificationIssues'] += issues
        by_id = {reply.get('id'): reply for reply in replies}
        if len(cli) != len(cases) or len(replies) != len(cases) + 1 or len(replies) != len(by_id):
            raise ValueError('Missing or duplicate protocol replies')
        if by_id['initialize']['result']['protocolVersion'] != PROTOCOL: raise ValueError('MCP protocol mismatch')
        for case, cli_reply in zip(cases, cli):
            mcp_reply = by_id[case['id']]
            one, error_one, issues_one = unpack_cli(cli_reply)
            two, error_two, issues_two = unpack_tool(mcp_reply, case['request']['operation'] == 'distribution')
            issues_one += check(case, one, error_one); issues_two += check(case, two, error_two)
            if one != two or error_one != error_two: issues_two.append('Actual CLI/MCP outputs differ')
            receipt['results'].append({'id': case['id'], 'request': case['request'], 'reference': case,
                'CLI': {'reply': cli_reply, 'passed': not issues_one, 'issues': issues_one},
                'MCP': {'reply': mcp_reply, 'passed': not issues_two, 'issues': issues_two}})
    except (KeyError, TypeError, ValueError, ArithmeticError) as failure:
        receipt['verificationIssues'].append(str(failure))
    receipt['sourceFingerprintAfter'] = release_gate.source_fingerprint()
    if receipt['sourceFingerprintAfter'] != receipt['sourceFingerprint']: receipt['verificationIssues'].append('Source changed during verification')
    if args.binary_source_root:
        receipt['separatelyInspectedBinarySourceAfter'] = inspect_source(args.binary_source_root)
        if receipt['separatelyInspectedBinarySourceAfter']['fingerprint'] != receipt['separatelyInspectedBinarySource']['fingerprint']:
            receipt['verificationIssues'].append('Inspected binary source changed during verification')
    if {name: digest(binary / name) for name in ('axiom', 'axiom-mcp')} != receipt['binarySHA256']:
        receipt['verificationIssues'].append('An executable changed during verification')
    if adjacent_resources(binary) != receipt['adjacentResourceSHA256']: receipt['verificationIssues'].append('Executable resources changed during verification')
    if (digest(fixture_path) != receipt['fixtureSHA256'] or digest(Path(__file__)) != receipt['scriptSHA256']
            or digest(checker) != receipt['entryPointSHA256']):
        receipt['verificationIssues'].append('Fixed references or checker changed during verification')
    receipt['cliPassed'] = sum(row['CLI']['passed'] for row in receipt['results'])
    receipt['mcpPassed'] = sum(row['MCP']['passed'] for row in receipt['results'])
    receipt['passed'] = not receipt['verificationIssues'] and receipt['cliPassed'] == receipt['mcpPassed'] == len(cases)
    receipt['finishedAt'] = datetime.now(timezone.utc).isoformat()
    args.output.parent.mkdir(parents=True, exist_ok=True); args.output.write_text(json.dumps(receipt, indent=2, allow_nan=False) + '\n')
    print(json.dumps({key: receipt[key] for key in ('caseCount', 'cliPassed', 'mcpPassed', 'verificationIssues', 'passed')}))
    return 0 if receipt['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
