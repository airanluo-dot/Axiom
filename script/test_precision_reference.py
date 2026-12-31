#!/usr/bin/env python3
"""Run independent precision fixtures through the actual CLI and MCP binaries."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys
from release_gate import source_fingerprint

ROOT = Path(__file__).resolve().parents[1]
FIXTURE = ROOT / 'Docs/ValidationCases/HighPrecisionCancellation.json'


def git_metadata(*arguments):
    # Actions container steps may have a different UID from checkout. Trust
    # only this explicitly selected repository for these read-only queries;
    # do not change a global configuration or disable ownership checks elsewhere.
    return subprocess.check_output(['git', '-c', 'safe.directory='+str(ROOT), *arguments],
                                   cwd=ROOT, text=True)


def check(case, output, error):
    if 'expectedDecimal' in case:
        return error is None and output.get('decimal') == case['expectedDecimal'] and output.get('digits') == case['digits']
    return error is not None and error.get('code') == case['expectedError']


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--skip-build', action='store_true', help='Use already-built binaries from the current Swift build path')
    parser.add_argument('--binary-dir', type=Path, help='Test existing helpers in this directory without rebuilding')
    parser.add_argument('--output', type=Path, default=ROOT/'artifacts/precision/BoundaryReferenceResults.json')
    args = parser.parse_args()
    fingerprint = source_fingerprint()
    if not args.skip_build and args.binary_dir is None:
        for product in ('axiom', 'axiom-mcp'):
            subprocess.run(['swift', 'build', '--jobs', '2', '--product', product], cwd=ROOT, check=True)
    binary = args.binary_dir
    if binary is None:
        binary = Path(subprocess.check_output(['swift', 'build', '--show-bin-path'], cwd=ROOT, text=True).strip())
    binary = binary.resolve()
    products = ('axiom', 'axiom-mcp')
    if not all((binary / name).is_file() for name in products):
        raise RuntimeError('Both axiom and axiom-mcp are required in ' + str(binary))
    hashes = {name: hashlib.sha256((binary / name).read_bytes()).hexdigest() for name in products}
    fixture = json.loads(FIXTURE.read_text())
    if fixture['schemaVersion'] != 1 or fixture['angleMode'] != 'radians':
        raise RuntimeError('Unexpected precision reference schema or angle mode')
    cases = fixture['cases']
    if not cases or len({case['id'] for case in cases}) != len(cases):
        raise RuntimeError('Missing or duplicate precision reference cases')
    requests = [{'operation': 'evaluate', 'arguments': {'expression': case['expression'], 'digits': case['digits']}} for case in cases]

    cli = subprocess.run([str(binary/'axiom'), 'serve'], input=''.join(json.dumps(value)+'\n' for value in requests),
                         text=True, capture_output=True, timeout=180, check=True)
    cli_results = [json.loads(line) for line in cli.stdout.splitlines()]
    if len(cli_results) != len(cases) or cli.stderr.strip():
        raise RuntimeError('CLI returned an incomplete or noisy precision transcript')

    messages = [
        {'jsonrpc': '2.0', 'id': 'initialize', 'method': 'initialize',
         'params': {'protocolVersion': '2025-11-25', 'capabilities': {},
                    'clientInfo': {'name': 'axiom-precision-reference', 'version': '1'}}},
        {'jsonrpc': '2.0', 'method': 'notifications/initialized'},
    ]
    messages += [{'jsonrpc': '2.0', 'id': case['id'], 'method': 'tools/call',
                  'params': {'name': 'evaluate', 'arguments': request['arguments']}}
                 for case, request in zip(cases, requests)]
    mcp = subprocess.run([str(binary/'axiom-mcp')], input=''.join(json.dumps(value)+'\n' for value in messages),
                         text=True, capture_output=True, timeout=180, check=True)
    replies = [json.loads(line) for line in mcp.stdout.splitlines()]
    by_id = {reply['id']: reply for reply in replies}
    if len(replies) != len(cases)+1 or len(by_id) != len(replies) or mcp.stderr.strip():
        raise RuntimeError('MCP returned an incomplete or noisy precision transcript')
    if by_id['initialize']['result']['protocolVersion'] != '2025-11-25':
        raise RuntimeError('Unexpected MCP protocol version')

    results = []
    for case, cli_reply in zip(cases, cli_results):
        cli_output = cli_reply.get('result', {}) if cli_reply.get('ok') else {}
        cli_error = None if cli_reply.get('ok') else cli_reply.get('error', {})
        rpc = by_id[case['id']]
        tool = rpc.get('result', {})
        structured = tool.get('structuredContent', {})
        mcp_error = structured.get('error', {}) if tool.get('isError', True) else None
        mcp_output = {} if mcp_error is not None else structured
        text_blocks = [item['text'] for item in tool.get('content', []) if item.get('type') == 'text']
        text_matches = len(text_blocks) == 1 and json.loads(text_blocks[0]) == (mcp_error if mcp_error is not None else mcp_output)
        results.append({
            'id': case['id'], 'expression': case['expression'], 'digits': case['digits'],
            'cliPassed': check(case, cli_output, cli_error),
            'mcpPassed': check(case, mcp_output, mcp_error) and text_matches,
            'cli': cli_reply, 'mcpStructured': structured,
        })
    failed = [result['id'] for result in results if not result['cliPassed'] or not result['mcpPassed']]
    receipt = {
        'sourceCommit': git_metadata('rev-parse', 'HEAD').strip(),
        'sourceFingerprint': fingerprint,
        'binaryDirectory': str(binary), 'binarySHA256': hashes,
        'worktreeChanges': git_metadata('status', '--porcelain').splitlines(),
        'version': json.loads(subprocess.check_output([str(binary/'axiom'), '--version'], text=True)),
        'fixture': str(FIXTURE.relative_to(ROOT)),
        'fixtureSHA256': hashlib.sha256(FIXTURE.read_bytes()).hexdigest(), 'caseCount': len(cases),
        'cliPassed': sum(result['cliPassed'] for result in results),
        'mcpPassed': sum(result['mcpPassed'] for result in results),
        'failedCases': failed, 'results': results,
    }
    if fingerprint != source_fingerprint():
        raise RuntimeError('Source changed during executable precision verification; rerun against a stable checkout')
    if any(hashlib.sha256((binary / name).read_bytes()).hexdigest() != hashes[name] for name in products):
        raise RuntimeError('An executable changed during precision verification')
    output = args.output
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(receipt, indent=2)+'\n')
    if failed:
        print('Precision reference failures: '+', '.join(failed), file=sys.stderr)
        return 1
    print(f'{len(cases)} independent precision cases passed through CLI and MCP; exact values/error codes and text/structured output agree.')
    return 0


if __name__ == '__main__':
    sys.exit(main())
