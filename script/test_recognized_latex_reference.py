#!/usr/bin/env python3
"""Check unchanged recognized single-formula LaTeX through existing CLI/MCP binaries."""
import argparse
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import zipfile

from release_gate import source_fingerprint
from test_formula_context_reference import check_evaluation
from test_precision_reference import git_metadata
from version import ROOT, version

FIXTURE = ROOT/'Docs/ValidationCases/RecognizedLaTeX.json'


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir', type=Path, default=ROOT/'.build/debug')
    parser.add_argument('--output', type=Path,
                        default=ROOT/'artifacts/recognized-latex/ReferenceResults.json')
    args = parser.parse_args()
    fixture = json.loads(FIXTURE.read_text())
    archive_path = ROOT/fixture['sourceArchive']
    if digest(archive_path) != fixture['sourceArchiveSHA256']:
        raise RuntimeError('The original model-output archive changed')
    with zipfile.ZipFile(archive_path) as archive:
        names = [name for name in archive.namelist() if Path(name).name == 'result.json']
        if len(names) != 1:
            raise RuntimeError('Expected one original native probe result')
        original_bytes = archive.read(names[0])
    if hashlib.sha256(original_bytes).hexdigest() != fixture['sourceResultSHA256']:
        raise RuntimeError('The original native probe result changed')
    original = {item['caseID']: item for item in json.loads(original_bytes)['results']}
    all_fixtures = fixture['cases'] + fixture['excludedFromSingleExpressionEvaluation']
    if len({item['caseID'] for item in all_fixtures}) != len(all_fixtures) or set(original) != {item['caseID'] for item in all_fixtures}:
        raise RuntimeError('The reference must preserve all original probe inputs and exclusions')
    for item in all_fixtures:
        raw = item['rawLaTeX']
        source = original[item['caseID']]
        if any(item[key] != source[key] for key in ('rawLaTeX', 'rawUTF8SHA256', 'reference')) or hashlib.sha256(raw.encode()).hexdigest() != item['rawUTF8SHA256']:
            raise RuntimeError('The raw output or original reference was altered: ' + item['caseID'])
    for item in fixture['excludedFromSingleExpressionEvaluation']:
        if item['reference']['kind'] == 'single-formula':
            raise RuntimeError('A single-formula case was excluded')

    fingerprint = source_fingerprint()
    executable_version = json.loads(subprocess.check_output([str(args.binary_dir/'axiom'), '--version'], text=True))
    current_version = version()
    if executable_version['build'] != str(current_version['build']) or executable_version['version'] != current_version['semver']:
        raise RuntimeError('Existing executable version differs from the source; rebuild before this check')
    requests = []
    for item in fixture['cases']:
        if item['reference']['kind'] != 'single-formula':
            raise RuntimeError('Do not evaluate unconnected formulas or plain text as a single expression')
        expected = item['independentExpected']
        requests.append((item['caseID']+'::parse', {'operation': 'parse', 'arguments': {'expression': item['rawLaTeX']}}, expected['ast']))
        for index, (variables, value) in enumerate(expected['evaluations']):
            requests.append((item['caseID']+'::evaluate'+str(index),
                             {'operation': 'evaluate', 'arguments': {'expression': item['rawLaTeX'], 'variables': variables}}, value))
    cli = subprocess.run([str(args.binary_dir/'axiom'), 'serve'], cwd=ROOT,
                         input=''.join(json.dumps(request)+'\n' for _, request, _ in requests),
                         capture_output=True, text=True, timeout=60)
    messages = [{'jsonrpc': '2.0', 'id': 'initialize', 'method': 'initialize',
                 'params': {'protocolVersion': '2025-11-25', 'capabilities': {},
                            'clientInfo': {'name': 'axiom-recognized-latex-reference', 'version': '1'}}},
                {'jsonrpc': '2.0', 'method': 'notifications/initialized'}]
    messages += [{'jsonrpc': '2.0', 'id': key, 'method': 'tools/call',
                  'params': {'name': request['operation'], 'arguments': request['arguments']}}
                 for key, request, _ in requests]
    mcp = subprocess.run([str(args.binary_dir/'axiom-mcp')], cwd=ROOT,
                         input=''.join(json.dumps(message)+'\n' for message in messages),
                         capture_output=True, text=True, timeout=60)
    if cli.returncode or mcp.returncode or cli.stderr or mcp.stderr:
        raise RuntimeError('CLI/MCP returned a failed or noisy transcript')
    cli_replies = [json.loads(line) for line in cli.stdout.splitlines()]
    rpc_replies = [json.loads(line) for line in mcp.stdout.splitlines()]
    mcp_replies = {reply['id']: reply for reply in rpc_replies}
    if len(cli_replies) != len(requests) or len(rpc_replies) != len(requests)+1 or set(mcp_replies) != {key for key, _, _ in requests}|{'initialize'}:
        raise RuntimeError('CLI/MCP omitted or duplicated a response')
    initialized = mcp_replies['initialize']['result']
    if initialized['protocolVersion'] != '2025-11-25' or initialized['serverInfo']['version'] != executable_version['version']:
        raise RuntimeError('MCP protocol or executable version mismatch')

    results = []
    for (key, request, expected), cli_reply in zip(requests, cli_replies):
        tool = mcp_replies[key]['result']
        structured = tool['structuredContent']
        error = tool.get('isError') is not False
        texts = [part['text'] for part in tool.get('content', []) if part.get('type') == 'text']
        text_matches = len(texts) == 1 and json.loads(texts[0]) == (structured.get('error') if error else structured)

        def issues(value, success):
            if not success:
                return ['operation_failed']
            if request['operation'] == 'parse':
                return [] if value == expected else ['AST differs from independent exact structure']
            return check_evaluation(value, expected)

        cli_issues = issues(cli_reply.get('result'), cli_reply.get('ok') is True)
        mcp_issues = issues(structured, not error)
        if not text_matches:
            mcp_issues.append('MCP text and structured result disagree')
        results.append({'id': key, 'request': request, 'expected': expected,
                        'cli': {'response': cli_reply, 'passed': not cli_issues, 'issues': cli_issues},
                        'mcp': {'response': mcp_replies[key], 'passed': not mcp_issues, 'issues': mcp_issues,
                                'textMatchesStructured': text_matches}})
    if source_fingerprint() != fingerprint:
        raise RuntimeError('Source changed during verification; rerun against a stable checkout')
    failed = [item['id'] for item in results if not item['cli']['passed'] or not item['mcp']['passed']]
    receipt = {
        'schemaVersion': 1, 'recordedAt': datetime.now(timezone.utc).isoformat(),
        'sourceCommit': git_metadata('rev-parse', 'HEAD').strip(),
        'sourceFingerprint': fingerprint,
        'worktreeChanges': git_metadata('status', '--porcelain').splitlines(),
        'executionMode': 'existing-binaries-no-build', 'executableVersion': executable_version,
        'binarySHA256': {name: digest(args.binary_dir/name) for name in ('axiom', 'axiom-mcp')},
        'fixture': str(FIXTURE.relative_to(ROOT)), 'fixtureSHA256': digest(FIXTURE),
        'sourceArchive': fixture['sourceArchive'], 'sourceArchiveSHA256': digest(archive_path),
        'sourceResultSHA256': fixture['sourceResultSHA256'], 'rawOutputChanged': False,
        'singleFormulaCases': len(fixture['cases']),
        'excludedNonSingleCases': len(fixture['excludedFromSingleExpressionEvaluation']),
        'requestsPerProtocol': len(requests), 'cliPassed': sum(item['cli']['passed'] for item in results),
        'mcpPassed': sum(item['mcp']['passed'] for item in results), 'failedCases': failed, 'results': results,
        'scope': 'Four unchanged printed single-formula model outputs only. Exact AST/value references '
                 'are independent of the parser. Plain text and unconnected formulas were not evaluated '
                 'as a single expression. No handwriting, general recognition accuracy or native UI acceptance.',
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(receipt, indent=2, ensure_ascii=False)+'\n')
    if failed:
        print('Recognized LaTeX reference failures: '+', '.join(failed), file=sys.stderr)
        return 1
    print(f'{len(fixture["cases"])} unchanged single-formula outputs and {len(requests)} parse/value requests passed through each CLI/MCP.')
    return 0


if __name__ == '__main__':
    sys.exit(main())
