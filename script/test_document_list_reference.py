#!/usr/bin/env python3
"""Check real document listing types through CLI and MCP without changing fixtures."""
import argparse
from datetime import datetime, timezone
import json
from pathlib import Path
import platform
import stat
import subprocess
import tempfile
import uuid

from release_gate import source_fingerprint
from test_exact_geometry_reference import PROTOCOL, decoded_lines, digest, run, unpack_cli, unpack_mcp
from test_formula_context_reference import git_metadata
from test_list_control_reference import adjacent_resources
from version import ROOT, version

FIXTURE = ROOT / 'Tests/Fixtures/document-list-reference.json'


def unpack_list_reply(reply):
    """MCP wraps a non-object result, while its text remains the original array."""
    if not isinstance(reply, dict) or reply.get('jsonrpc') != '2.0' or 'error' in reply:
        return None, None, ['Missing list tool result or unexpected JSON-RPC error']
    tool = reply.get('result')
    if not isinstance(tool, dict) or type(tool.get('isError')) is not bool:
        return None, None, ['Missing list success/error classification']
    if tool['isError']:
        return unpack_mcp(reply)
    structured = tool.get('structuredContent')
    issues = []
    if not isinstance(structured, dict) or set(structured) != {'result'} or not isinstance(structured['result'], list):
        return None, None, ['Expected exactly one structured list result']
    output = structured['result']
    content = tool.get('content')
    if not isinstance(content, list) or len(content) != 1 or not isinstance(content[0], dict) or content[0].get('type') != 'text':
        issues.append('Expected one MCP list text response')
    else:
        try:
            if json.loads(content[0]['text']) != output:
                issues.append('MCP list text and structured response disagree')
        except (ValueError, TypeError, KeyError):
            issues.append('MCP list text is not valid JSON')
    return output, None, issues


def invoke(binary, protocol, cases, root):
    if protocol == 'CLI':
        messages = [case['request'] for case in cases]
        command = [binary / 'axiom', '--root', str(root), 'serve']
    else:
        messages = [
            {'jsonrpc': '2.0', 'id': 'initialize', 'method': 'initialize', 'params': {
                'protocolVersion': PROTOCOL, 'capabilities': {},
                'clientInfo': {'name': 'axiom-document-list-reference', 'version': '1'}}},
            {'jsonrpc': '2.0', 'method': 'notifications/initialized'},
        ]
        messages += [{'jsonrpc': '2.0', 'id': case['id'], 'method': 'tools/call', 'params': {
            'name': case['request']['operation'], 'arguments': case['request']['arguments']}} for case in cases]
        command = [binary / 'axiom-mcp', '--root', str(root)]
    record = run(command, ''.join(json.dumps(message, ensure_ascii=False) + '\n' for message in messages))
    replies, issues = decoded_lines(record, protocol)
    if protocol == 'CLI':
        if len(replies) != len(cases):
            issues.append('Incomplete CLI document replies')
        selected = {case['id']: replies[index] for index, case in enumerate(cases) if index < len(replies)}
    else:
        selected = {reply.get('id'): reply for reply in replies if isinstance(reply, dict)}
        if len(selected) != len(cases) + 1 or len(replies) != len(selected):
            issues.append('Incomplete or duplicate MCP document replies')
        if selected.get('initialize', {}).get('result', {}).get('protocolVersion') != PROTOCOL:
            issues.append('MCP protocol mismatch')
    results = {}
    for case in cases:
        reply = selected.get(case['id'])
        if protocol == 'CLI':
            output, error, detail = unpack_cli(reply)
        elif case['request']['operation'] == 'document.list':
            output, error, detail = unpack_list_reply(reply)
        else:
            output, error, detail = unpack_mcp(reply)
        results[case['id']] = (reply, output, error, issues + detail)
    return results, record, issues


def inventory(root):
    """Keep file bytes and link destinations; do not traverse directory symlinks."""
    result = {}
    for path in sorted(root.rglob('*')):
        mode = path.lstat().st_mode
        entry = {'kind': ('link' if stat.S_ISLNK(mode) else 'directory' if stat.S_ISDIR(mode)
                          else 'file' if stat.S_ISREG(mode) else 'other')}
        if stat.S_ISLNK(mode):
            entry['destination'] = str(path.readlink())
        elif stat.S_ISREG(mode):
            entry.update(bytes=path.stat().st_size, sha256=digest(path))
        result[str(path.relative_to(root))] = entry
    return result


def verify_protocol(binary, protocol, fixture):
    cases, executions, issues = [], [], []
    created = {}
    with tempfile.TemporaryDirectory(prefix='axiom-document-list-' + protocol.lower() + '-') as directory:
        root = Path(directory).resolve()
        create_cases = [
            {'id': item['id'], 'request': {'operation': 'document.create', 'arguments': {
                'path': str(root / item['path']), 'title': item['title']}}}
            for item in fixture['documents']
        ]
        results, record, problems = invoke(binary, protocol, create_cases, root)
        executions.append(record); issues.extend(problems)
        for item, case in zip(fixture['documents'], create_cases):
            reply, output, error, problems = results[item['id']]
            problems = list(problems)
            try:
                if error is not None: raise ValueError('Unexpected create error: ' + str(error))
                if not isinstance(output, dict) or output.get('title') != item['title']:
                    raise ValueError('Created document title differs')
                uuid.UUID(output['revision'])
                if json.loads((root / item['path']).read_text()) != output:
                    raise ValueError('Actual saved document differs from the create result')
                created[item['id']] = output
            except (OSError, ValueError, TypeError, KeyError) as failure:
                problems.append(str(failure))
            cases.append({**case, 'rawReply': reply, 'output': output, 'error': error,
                          'passed': not problems, 'issues': problems})
        try:
            for name in fixture['directories']:
                (root / name).mkdir(parents=True, exist_ok=True)
            for name, content in fixture['ordinaryFiles'].items():
                (root / name).write_text(content)
            for name, target in fixture['symbolicLinks'].items():
                (root / name).symlink_to(root / target)
            before = inventory(root)
        except OSError as failure:
            issues.append('Filesystem control setup failed: ' + str(failure))
            before = {}
        check_cases = [
            {'id': item['id'], 'request': {'operation': item['operation'], 'arguments': {
                'path': str(root / item['path'])}}}
            for item in fixture['checks']
        ]
        results, record, problems = invoke(binary, protocol, check_cases, root)
        executions.append(record); issues.extend(problems)
        for item, case in zip(fixture['checks'], check_cases):
            reply, output, error, problems = results[item['id']]
            problems = list(problems)
            expected = (sorted(str(root / path) for path in item['expected'])
                        if item['operation'] == 'document.list' else created.get(item['created']))
            if error is not None:
                problems.append('Unexpected read-only operation error: ' + str(error))
            if expected is None or output != expected:
                problems.append('Actual result differs from the fixed file list or original saved document')
            cases.append({**case, 'expected': expected, 'rawReply': reply, 'output': output,
                          'error': error, 'passed': not problems, 'issues': problems})
        after = inventory(root)
        if before != after:
            issues.append('List/open operations changed fixture file bytes, entries, or link destinations')
        return {'protocol': protocol, 'caseCount': len(cases),
                'passedCount': sum(case['passed'] for case in cases),
                'passed': not issues and all(case['passed'] for case in cases),
                'verificationIssues': issues, 'cases': cases, 'executions': executions,
                'fixtureRoot': str(root), 'filesystemBeforeReads': before, 'filesystemAfterReads': after}


def check_scoped_aliases(binary, protocol, *, select_link=False):
    """Real links in a private temporary tree, never a user's directory."""
    with tempfile.TemporaryDirectory(prefix='axiom-scope-') as folder:
        parent = Path(folder).resolve()
        root = parent / 'Workspace'
        child = root / 'Unit'
        child.mkdir(parents=True)
        for path in [parent/'outside.axiom', root/'inline.axiom', child/'lesson.axiom']:
            path.write_bytes((ROOT/'Examples/PreCalculus.axiom').read_bytes())
        (root/'inside.axiom').symlink_to('Unit/lesson.axiom')
        (root/'alias.axiom').symlink_to('inside.axiom')
        (root/'broken.axiom').symlink_to('missing.axiom')
        (root/'external.axiom').symlink_to('../outside.axiom')
        (root/'directory.axiom').symlink_to('Unit', target_is_directory=True)
        selected = root
        if select_link:
            selected = parent / '课程 #1 %'
            selected.symlink_to(root.name, target_is_directory=True)
        before = inventory(parent)
        top = [selected/'alias.axiom', selected/'inline.axiom', selected/'inside.axiom']
        expected = {'recursive': sorted(str(p) for p in top + [selected/'Unit/lesson.axiom']),
                    'direct': sorted(str(p) for p in top)}
        queries = [{'id': name, 'request': {'operation': 'document.list', 'arguments': {
            'path': '.', 'recursive': name == 'recursive'}}} for name in expected]
        rows, execution, issues = invoke(binary, protocol, queries, selected)
        after = inventory(parent)
        if after != before:
            issues.append('Listing changed a document or link')
        for key, target in expected.items():
            _, value, error, details = rows[key]
            if error is not None or details or value != target:
                issues.append('Unexpected scoped file listing: ' + key)
        return {'passed': not issues, 'verificationIssues': issues, 'expected': expected,
                'responses': rows, 'before': before, 'after': after, 'execution': execution}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir', type=Path, default=ROOT / '.build/debug')
    parser.add_argument('--output', type=Path, default=ROOT / 'artifacts/document-list/ReferenceResults.json')
    arguments = parser.parse_args()
    fixture = json.loads(FIXTURE.read_text())
    binary = arguments.binary_dir.resolve()
    receipt = {
        'schemaVersion': 1, 'recordedAtUTC': datetime.now(timezone.utc).isoformat(),
        'sourceCommit': git_metadata('rev-parse', 'HEAD'),
        'sourceFingerprint': source_fingerprint(), 'version': version(),
        'platform': platform.platform(),
        'swiftVersion': subprocess.check_output(['swift', '--version'], text=True).strip(),
        'fixtureSHA256': digest(FIXTURE),
        'verifierSHA256': digest(Path(__file__)),
        'binarySHA256': {name: digest(binary / name) for name in ('axiom', 'axiom-mcp')},
        'adjacentResources': adjacent_resources(binary),
        'caseCount': len(fixture['documents']) + len(fixture['checks']),
        'scope': fixture['scope'], 'nativeUIExecuted': False, 'results': [],
    }
    for protocol in ('CLI', 'MCP'):
        receipt['results'].append(verify_protocol(binary, protocol, fixture))
    receipt['cliPassed'] = receipt['results'][0]['passedCount']
    receipt['mcpPassed'] = receipt['results'][1]['passedCount']
    receipt['scopedAliases'] = {name: check_scoped_aliases(binary, name) for name in ('CLI', 'MCP')}
    receipt['selectedRootAliases'] = {
        name: check_scoped_aliases(binary, name, select_link=True) for name in ('CLI', 'MCP')}
    receipt['passed'] = (all(result['passed'] for result in receipt['results']) and
                         all(result['passed'] for result in receipt['scopedAliases'].values()) and
                         all(result['passed'] for result in receipt['selectedRootAliases'].values()))
    receipt['verificationIssues'] = [
        protocol['protocol'] + ': ' + issue
        for protocol in receipt['results'] for issue in protocol['verificationIssues']]
    receipt['verificationIssues'].extend(name + ': ' + item for name, group in receipt['scopedAliases'].items()
                                         for item in group['verificationIssues'])
    receipt['verificationIssues'].extend(name + ': ' + item for name, group in receipt['selectedRootAliases'].items()
                                         for item in group['verificationIssues'])
    arguments.output.parent.mkdir(parents=True, exist_ok=True)
    arguments.output.write_text(json.dumps(receipt, indent=2, ensure_ascii=False) + '\n')
    print(json.dumps({key: receipt[key] for key in (
        'sourceCommit', 'caseCount', 'cliPassed', 'mcpPassed', 'passed', 'verificationIssues')}, sort_keys=True))
    raise SystemExit(0 if receipt['passed'] else 1)


if __name__ == '__main__':
    main()
