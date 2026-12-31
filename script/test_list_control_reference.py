#!/usr/bin/env python3
"""Verify fixed list-control references through existing CLI and MCP binaries.

No Swift build, user-file mutation, expected-value injection or model execution
is performed. --baseline records an older executable without requiring its
reported version to equal the source checkout. Mathematical failures remain
failures, including in baseline mode.
"""
import argparse
from datetime import datetime, timezone
import json
from pathlib import Path
import platform
import sys
import time

from release_gate import source_fingerprint
from test_exact_geometry_reference import (
    PROTOCOL, check, decoded_lines, digest, run, unpack_cli, unpack_mcp,
)
from test_formula_context_reference import git_metadata
from version import ROOT, version

FIXTURE = ROOT / 'Docs/ValidationCases/ListControl.json'
OUTPUT = ROOT / 'artifacts/list-control-reference/ReferenceResults.json'


def adjacent_resources(binary_dir):
    files = []
    for stem in ['Axiom_AxiomVersion', 'Axiom_AxiomDocument']:
        for directory in binary_dir.glob(stem + '.*'):
            if directory.is_dir():
                files.extend(path for path in directory.rglob('*') if path.is_file())
    return {str(path.relative_to(binary_dir)): digest(path) for path in sorted(files)}


def shared_semver(value):
    if not isinstance(value, dict) or value.get('product') != 'Axiom':
        raise ValueError('Shared version operation did not return an Axiom release object')
    for field in ['major', 'minor', 'patch', 'build']:
        if type(value.get(field)) is not int or value[field] < (1 if field == 'build' else 0):
            raise ValueError('Shared version operation has an invalid ' + field)
    pre = value.get('prerelease')
    if not isinstance(pre, list) or not all(isinstance(part, str) and part for part in pre):
        raise ValueError('Shared version operation has invalid prerelease metadata')
    text = '.'.join(str(value[field]) for field in ['major', 'minor', 'patch'])
    return text + ('-' + '.'.join(pre) if pre else '')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir', type=Path, default=ROOT / '.build/debug')
    parser.add_argument('--output', type=Path, default=OUTPUT)
    parser.add_argument('--baseline', action='store_true',
                        help='Record an explicitly separate executable baseline; do not require the checkout version.')
    parser.add_argument('--binary-provenance', type=Path,
                        help='Optional existing JSON receipt explaining the supplied binary/resource snapshot.')
    args = parser.parse_args()
    binary_dir, output_path = args.binary_dir.resolve(), args.output.resolve()
    started, clock = datetime.now(timezone.utc).isoformat(), time.perf_counter()
    source_version = version()
    receipt = {
        'schemaVersion': 1, 'startedAt': started, 'baselineOnly': args.baseline,
        'sourceCommit': git_metadata('rev-parse', 'HEAD'),
        'sourceFingerprint': source_fingerprint(), 'sourceVersion': source_version,
        'worktreeChanges': git_metadata('status', '--porcelain').splitlines(),
        'fixture': str(FIXTURE.relative_to(ROOT)), 'fixtureSHA256': digest(FIXTURE),
        'system': platform.system(), 'architecture': platform.machine(),
        'binaryDirectory': str(binary_dir), 'binarySHA256': {},
        'adjacentResourceSHA256': {}, 'transcripts': {}, 'results': [],
        'verificationIssues': [], 'swiftWasRun': False,
        'scope': 'Fixed independent Boolean/rational and domain references through actual CLI/MCP. '
                 'Not a source-build attestation, full list plotting, native UI or Beta acceptance.',
    }
    try:
        fixture = json.loads(FIXTURE.read_text())
        cases = fixture['cases']
        if fixture['schemaVersion'] != 1 or not 24 <= len(cases) <= 32 or len({case['id'] for case in cases}) != len(cases):
            raise ValueError('Expected 24...32 uniquely identified fixed reference cases')
        for case in cases:
            if case['request']['operation'] != 'evaluate' or not isinstance(case['request']['arguments'].get('expression'), str):
                raise ValueError('This bounded checker accepts only explicit evaluate requests')
            if case['expected']['kind'] not in ['evaluation', 'error'] or not case.get('analyticReference'):
                raise ValueError('Each case needs a fixed outcome and independent reference')
        receipt['caseCount'] = len(cases)
        receipt['binarySHA256'] = {name: digest(binary_dir / name) for name in ['axiom', 'axiom-mcp']}
        receipt['adjacentResourceSHA256'] = adjacent_resources(binary_dir)
        if args.binary_provenance:
            provenance = args.binary_provenance.resolve()
            receipt['binaryProvenance'] = {'path': str(provenance), 'sha256': digest(provenance),
                                           'contents': json.loads(provenance.read_text())}

        execution = run([str(binary_dir / 'axiom'), '--version'])
        receipt['transcripts']['version'] = execution
        versions, issues = decoded_lines(execution, 'CLI version')
        receipt['verificationIssues'] += issues
        if len(versions) != 1 or not isinstance(versions[0], dict):
            raise ValueError('Expected one actual CLI version object')
        actual_version = versions[0]
        receipt['version'] = actual_version

        requests = [('version', {'operation': 'version', 'arguments': {}})]
        requests += [(case['id'], case['request']) for case in cases]
        receipt['transcripts']['cli'] = run([str(binary_dir / 'axiom'), 'serve'],
            ''.join(json.dumps(request, ensure_ascii=False) + '\n' for _, request in requests))
        messages = [
            {'jsonrpc': '2.0', 'id': 'initialize', 'method': 'initialize', 'params': {
                'protocolVersion': PROTOCOL, 'capabilities': {},
                'clientInfo': {'name': 'axiom-list-control-reference', 'version': '1'}}},
            {'jsonrpc': '2.0', 'method': 'notifications/initialized'},
        ]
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

        cli_version, error, issues = unpack_cli(cli[0] if cli else None)
        receipt['verificationIssues'] += issues
        if error is not None:
            raise ValueError('The actual CLI shared version operation failed')
        reported_semver = shared_semver(cli_version)
        mcp_version, error, issues = unpack_mcp(by_id.get('version'))
        receipt['verificationIssues'] += issues
        if error is not None or mcp_version != cli_version:
            receipt['verificationIssues'].append('CLI and MCP shared version objects differ')
        if actual_version.get('build') != str(cli_version['build']) or actual_version.get('version') != reported_semver:
            receipt['verificationIssues'].append('--version and the shared version operation disagree')
        initialized = by_id.get('initialize', {}).get('result', {})
        if initialized.get('protocolVersion') != PROTOCOL or initialized.get('serverInfo', {}).get('version') != reported_semver:
            receipt['verificationIssues'].append('MCP initialization protocol/server version differs')
        expected_release = {key: source_version[key] for key in ['major', 'minor', 'patch', 'prerelease', 'build', 'product']}
        receipt['sourceVersionMatchesExecutable'] = cli_version == expected_release
        if not args.baseline and not receipt['sourceVersionMatchesExecutable']:
            receipt['verificationIssues'].append('Executable version differs from this checkout; baseline recording requires --baseline')
        receipt['initialization'] = by_id.get('initialize')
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
            receipt['results'].append({
                'id': case['id'], 'request': case['request'], 'expected': case['expected'],
                'analyticReference': case['analyticReference'], 'cli': cli_reply, 'mcp': mcp_reply,
                'cliPassed': not cli_issues, 'mcpPassed': not mcp_issues,
                'cliIssues': cli_issues, 'mcpIssues': mcp_issues,
            })
        after = run([str(binary_dir / 'axiom'), '--version'])
        receipt['transcripts']['versionAfter'] = after
        after_versions, issues = decoded_lines(after, 'CLI version recheck')
        receipt['verificationIssues'] += issues
        if after_versions != [actual_version]:
            receipt['verificationIssues'].append('Actual runtime version resources changed during verification')
    except Exception as error:
        receipt['verificationIssues'].append(type(error).__name__ + ': ' + str(error))
    finally:
        try:
            receipt['sourceFingerprintAfter'] = source_fingerprint()
            receipt['fixtureSHA256After'] = digest(FIXTURE)
            receipt['binarySHA256After'] = {name: digest(binary_dir / name) for name in receipt['binarySHA256']}
            receipt['adjacentResourceSHA256After'] = adjacent_resources(binary_dir)
            if args.binary_provenance and 'binaryProvenance' in receipt:
                receipt['binaryProvenanceSHA256After'] = digest(args.binary_provenance.resolve())
                if receipt['binaryProvenanceSHA256After'] != receipt['binaryProvenance']['sha256']:
                    receipt['verificationIssues'].append('Binary provenance receipt changed during verification')
        except OSError as error:
            receipt['verificationIssues'].append('Could not recheck unchanged inputs: ' + str(error))
        for before, after in [('sourceFingerprint', 'sourceFingerprintAfter'), ('fixtureSHA256', 'fixtureSHA256After'),
                              ('binarySHA256', 'binarySHA256After'), ('adjacentResourceSHA256', 'adjacentResourceSHA256After')]:
            if receipt.get(before) != receipt.get(after):
                receipt['verificationIssues'].append(before + ' changed during verification')
        receipt['failedCases'] = [case['id'] for case in receipt['results'] if not case['cliPassed'] or not case['mcpPassed']]
        receipt['passedCases'] = len(receipt['results']) - len(receipt['failedCases'])
        receipt['passed'] = not receipt['verificationIssues'] and not receipt['failedCases'] and len(receipt['results']) == receipt.get('caseCount')
        receipt['sourceVersionGateSatisfied'] = not args.baseline and bool(receipt.get('sourceVersionMatchesExecutable'))
        finished = datetime.now(timezone.utc).isoformat()
        receipt.update(recordedAt=finished, finishedAt=finished, elapsedMilliseconds=(time.perf_counter() - clock) * 1000)
        output_path.parent.mkdir(parents=True, exist_ok=True)
        output_path.write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + '\n')
    if not receipt['passed']:
        print('List-control verification failed: ' + '; '.join(receipt['verificationIssues'] + receipt['failedCases']), file=sys.stderr)
        return 1
    print(f"{receipt['caseCount']} fixed list-control cases passed through actual CLI and MCP. Receipt: {output_path}")
    return 0


if __name__ == '__main__':
    sys.exit(main())
