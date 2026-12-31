#!/usr/bin/env python3
"""Exercise actual shared file organization using only temporary synthetic documents."""
import argparse
from copy import deepcopy
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import platform
import shutil
import stat
import subprocess
import tempfile
import uuid

from release_gate import source_fingerprint
from test_document_list_reference import invoke, inventory
from test_exact_geometry_reference import digest
from test_formula_context_reference import git_metadata
from test_list_control_reference import adjacent_resources
from version import ROOT, version

FIXTURE = ROOT / 'Tests/Fixtures/document-file-reference.json'


def file_state(path):
    if path.is_symlink():
        return {'kind': 'symbolicLink', 'destination': str(path.readlink())}
    if path.is_file():
        return {'kind': 'file', 'bytes': path.stat().st_size, 'sha256': digest(path)}
    if path.is_dir():
        return {'kind': 'directory'}
    return {'kind': 'missing'}


def entries(root, recursive):
    """Independent POSIX directory/type reference; never follow directory links."""
    values = []
    def visit(directory):
        with os.scandir(directory) as scanned:
            for entry in scanned:
                if entry.name.startswith('.'):
                    continue
                path = Path(entry.path)
                mode = entry.stat(follow_symlinks=False).st_mode
                kind = ('symbolicLink' if stat.S_ISLNK(mode) else 'directory' if stat.S_ISDIR(mode)
                        else 'file' if stat.S_ISREG(mode) else 'other')
                values.append({'path': str(path), 'name': entry.name, 'kind': kind})
                if recursive and kind == 'directory':
                    visit(path)
    visit(root)
    return sorted(values, key=lambda item: item['path'])


def resolve(value, root, outside, documents):
    if isinstance(value, dict):
        return {key: resolve(item, root, outside, documents) for key, item in value.items()}
    if isinstance(value, list):
        return [resolve(item, root, outside, documents) for item in value]
    if not isinstance(value, str):
        return value
    if value == '$sourceRevision':
        return documents['source']['revision']
    if value == '$trashRevision':
        return documents['trash']['revision']
    if value.startswith('$root'):
        return str(root) + value[len('$root'):]
    if value.startswith('$outside'):
        return str(outside) + value[len('$outside'):]
    return value


def require_error(error, output, tokens):
    if output is not None or not isinstance(error, dict) or error.get('code') != 'operation_error':
        raise ValueError('Expected the actual structured operation error without a success result')
    message = error.get('message', '').lower()
    if message.startswith('unknown operation:'):
        raise ValueError('The requested shared operation is not implemented')
    if not isinstance(message, str) or any(token.lower() not in message for token in tokens):
        raise ValueError('Error did not identify the fixed failure condition: ' + str(error))


def verified_synthetic_trash_state(target, original_bytes):
    """Read only the returned regular file; never follow a replacement leaf link."""
    if not target.is_absolute():
        raise ValueError('Returned real Trash destination must be an absolute path')
    descriptor = os.open(target, os.O_RDONLY | os.O_NONBLOCK | os.O_NOFOLLOW)
    try:
        opened = os.fstat(descriptor)
        if not stat.S_ISREG(opened.st_mode):
            raise ValueError('Returned real Trash destination is not a regular file')
        with os.fdopen(descriptor, 'rb', closefd=False) as stream:
            data = stream.read(len(original_bytes) + 1)
    finally:
        os.close(descriptor)
    current = target.lstat()
    identity = (opened.st_dev, opened.st_ino)
    if not stat.S_ISREG(current.st_mode) or identity != (current.st_dev, current.st_ino):
        raise ValueError('Returned real Trash destination changed while verifying the fixture')
    if data != original_bytes or opened.st_size != len(original_bytes) or current.st_size != len(original_bytes):
        raise ValueError('Returned real Trash destination does not preserve original bytes')
    return {'device': opened.st_dev, 'inode': opened.st_ino, 'bytes': len(data),
            'sha256': hashlib.sha256(data).hexdigest()}


def register_synthetic_trash_fixture(output, source, original_bytes, cleanup):
    """Register our verified returned file before later receipt assertions can fail."""
    if os.path.lexists(source):
        raise ValueError('Native Trash did not remove the original path')
    target = Path(output['path'])
    verified = verified_synthetic_trash_state(target, original_bytes)
    cleanup.append({'target': target, 'source': source, 'originalBytes': original_bytes,
                    'verified': verified})
    return target, verified


def restore_synthetic_trash_fixtures(cleanup):
    """Restore only registered original bytes; changed files remain untouched."""
    records, issues = [], []
    for fixture in cleanup:
        target, source = fixture['target'], fixture['source']
        detail = {'from': str(target), 'to': str(source), 'restored': False,
                  'purpose': 'Restore only this synthetic Trash fixture for temporary-directory cleanup.',
                  'verifiedDestination': fixture['verified']}
        try:
            if os.path.lexists(source):
                raise ValueError('Refusing to overwrite a path during fixture cleanup')
            current = verified_synthetic_trash_state(target, fixture['originalBytes'])
            if current != fixture['verified']:
                raise ValueError('Refusing to restore a replaced synthetic Trash fixture')
            shutil.move(str(target), str(source))
            restored = verified_synthetic_trash_state(source, fixture['originalBytes'])
            if os.path.lexists(target) or restored['sha256'] != fixture['verified']['sha256']:
                raise ValueError('Synthetic Trash cleanup did not preserve bytes')
            detail['restored'] = True
        except (OSError, ValueError) as failure:
            detail['error'] = str(failure)
            issues.append('Synthetic Trash fixture cleanup: ' + str(failure))
        records.append(detail)
    return records, issues


def check(case, output, error, root, outside, documents, original, before, cleanup):
    expected = case['expect']
    kind = expected['kind']
    observed = {}
    if kind == 'error':
        require_error(error, output, expected['tokens'])
        for path in expected.get('unchanged', []):
            if file_state(root / path) != before[path]:
                raise ValueError('A rejected operation changed protected path ' + path)
        for path in expected.get('absent', []):
            if os.path.lexists(root / path):
                raise ValueError('A rejected operation created ' + path)
        for path in expected.get('outsideAbsent', []):
            if os.path.lexists(outside / path):
                raise ValueError('An outside-root operation created ' + path)
        for path in expected.get('directoriesRemain', []):
            if not (root / path).is_dir():
                raise ValueError('A rejected operation removed directory ' + path)
        return observed
    if kind in ('trash', 'trash-stale'):
        source = root / 'trash.axiom'
        if platform.system() != 'Darwin':
            require_error(error, output, ['macos', 'trash'])
            if source.read_bytes() != original['trash']:
                raise ValueError('Unsupported Linux Trash changed document bytes')
            return {'nativeTrashExecuted': False, 'unsupportedPlatformVerified': True}
        if kind == 'trash-stale':
            require_error(error, output, ['revision'])
            if source.read_bytes() != original['trash']:
                raise ValueError('Rejected stale Trash changed document bytes')
            return observed
        if error is not None or not isinstance(output, dict) or output.get('trashed') is not True:
            raise ValueError('Native Trash did not report actual success: ' + str(error))
        target, verified = register_synthetic_trash_fixture(output, source, original['trash'], cleanup)
        if output.get('source') != str(source):
            raise ValueError('Native Trash did not remove the original path')
        if output.get('document') != documents['trash']:
            raise ValueError('Native Trash changed document identity or revision')
        return {'nativeTrashExecuted': True, 'resultingItemURL': str(target), 'sha256': verified['sha256']}
    if error is not None:
        raise ValueError('Unexpected operation error: ' + str(error))
    if kind == 'create':
        key = expected['key']
        if not isinstance(output, dict) or output.get('title') != expected['title']:
            raise ValueError('Document create did not return the fixed title')
        uuid.UUID(output['revision'])
        data = (root / (key + '.axiom')).read_bytes()
        if json.loads(data) != output:
            raise ValueError('Actual saved create bytes differ from its structured result')
        documents[key], original[key] = output, data
        return {'sha256': hashlib.sha256(data).hexdigest()}
    if kind == 'open':
        if output != documents[expected['key']]:
            raise ValueError('Reopened document changed fields, identity or revision')
        return observed
    if kind == 'directory':
        path = root / expected['path']
        if not path.is_dir() or path.is_symlink() or output.get('path') != str(path) or output.get('created') is not True:
            raise ValueError('Directory was not actually created at the reported path')
        return observed
    if kind in ('copy', 'move'):
        source, destination = root / expected['source'], root / expected['destination']
        if output.get('source') != str(source) or output.get('path') != str(destination):
            raise ValueError('File operation reported the wrong actual paths')
        if output.get('document') != documents[expected['key']]:
            raise ValueError('File operation changed document identity or revision')
        if not destination.is_file() or destination.read_bytes() != original[expected['key']]:
            raise ValueError('File operation failed the byte-for-byte copy/move reference')
        if kind == 'move':
            if os.path.lexists(source):
                raise ValueError('Successful move retained its old path')
        elif source.read_bytes() != original[expected['key']]:
            raise ValueError('Copy changed the source bytes')
        return {'destinationSHA256': digest(destination), 'identityPreserved': True}
    if kind == 'list':
        expected_entries = entries(root, expected['recursive'])
        if not isinstance(output, dict) or output.get('path') != str(root) or output.get('recursive') is not expected['recursive']:
            raise ValueError('Typed directory list has an incorrect root or recursion mode')
        values = output.get('entries')
        if not isinstance(values, list) or not all(isinstance(item, dict) for item in values):
            raise ValueError('Missing typed directory entries')
        projected = [{key: item.get(key) for key in ('path', 'name', 'kind')} for item in values]
        if projected != expected_entries:
            raise ValueError('Typed paths, types, sorting, hidden rules or link traversal differ from actual filesystem')
        return {'expectedEntries': expected_entries}
    raise ValueError('Unknown fixed verifier expectation ' + kind)


def verify_protocol(binary, protocol, fixture):
    records, executions, issues, documents, original, cleanup = [], [], [], {}, {}, []
    setup = None
    with tempfile.TemporaryDirectory(prefix='axiom-file-management-' + protocol.lower() + '-') as directory:
        parent = Path(directory).resolve()
        root, outside = parent / 'workspace', parent / 'outside'
        root.mkdir(); outside.mkdir()
        (outside / 'sentinel.txt').write_text('Synthetic outside-root sentinel.\n')
        try:
            for definition in fixture['cases']:
                if definition['id'] == 'open-original-format':
                    # Valid outside editing changes only serialization, so a later
                    # successful copy cannot pass by silently re-encoding JSON.
                    original['source'] = ('\n \n' + json.dumps(documents['source'], ensure_ascii=False,
                                                              separators=(',', ':')) + '\n').encode('utf-8')
                    (root / 'source.axiom').write_bytes(original['source'])
                    (root / '.hidden').mkdir()
                    (root / '.hidden' / 'hidden.axiom').write_bytes(original['source'])
                    (root / '.hidden.axiom').write_bytes(original['source'])
                    (root / 'notes.txt').write_text('Ordinary test notes.\n')
                    (root / 'alias.axiom').symlink_to(root / 'source.axiom')
                    (root / 'linked-lessons').symlink_to(root / 'lessons.axiom')
                    (root / 'dangling.axiom').symlink_to(root / 'missing-target.axiom')
                    setup = {'description': 'Independent valid noncanonical JSON formatting, hidden entries, file/directory/dangling links.',
                             'sourceSHA256': hashlib.sha256(original['source']).hexdigest(),
                             'filesystem': inventory(root)}
                case = deepcopy(definition)
                case['request'] = resolve(case['request'], root, outside, documents)
                guarded = case['expect'].get('unchanged', [])
                before = {path: file_state(root / path) for path in guarded}
                filesystem_before = inventory(root)
                result, execution, problems = invoke(binary, protocol, [case], root)
                executions.append(execution); issues.extend(problems)
                reply, output, error, problems = result[case['id']]
                problems = list(problems)
                observed = {}
                try:
                    observed = check(case, output, error, root, outside, documents, original, before, cleanup)
                except (OSError, ValueError, TypeError, KeyError, AttributeError) as failure:
                    problems.append(str(failure))
                records.append({**case, 'rawReply': reply, 'output': output, 'error': error,
                                'passed': not problems, 'issues': problems, 'observed': observed,
                                'filesystemBefore': filesystem_before, 'filesystemAfter': inventory(root)})
        except (OSError, ValueError, TypeError, KeyError) as failure:
            issues.append('Required actual fixture creation/setup failed: ' + str(failure))
        finally:
            cleanup_records, cleanup_issues = restore_synthetic_trash_fixtures(cleanup)
            issues.extend(cleanup_issues)
        if len(records) != fixture['caseCount']:
            issues.append('Not all original operation requests executed')
        return {'protocol': protocol, 'expectedCaseCount': fixture['caseCount'], 'caseCount': len(records),
                'passedCount': sum(record['passed'] for record in records),
                'passed': not issues and all(record['passed'] for record in records),
                'verificationIssues': issues, 'cases': records, 'executions': executions,
                'fixtureSetup': setup, 'trashCleanup': cleanup_records,
                'nativeTrashExecuted': any(record['observed'].get('nativeTrashExecuted') for record in records)}


def check_destination_links(binary, protocol):
    with tempfile.TemporaryDirectory(prefix='axiom-names-') as temp:
        root = Path(temp).resolve()
        cases = []
        original = (ROOT / 'Examples/PreCalculus.axiom').read_bytes()
        revision = json.loads(original)['revision']
        for index, operation in enumerate(['document.copy', 'document.move', 'directory.create']):
            source = root / f'{index}-source.axiom'
            source.write_bytes(original)
            alias = root / f'{index}-destination.axiom'
            alias.symlink_to(f'{index}-absent.axiom')
            args = {'path': alias.name} if operation == 'directory.create' else {
                'path': source.name, 'destination': alias.name, 'expectedRevision': revision}
            cases.append({'id': operation, 'request': {'operation': operation, 'arguments': args}})
        before = inventory(root)
        results, execution, issues = invoke(binary, protocol, cases, root)
        for case in cases:
            _, output, error, problems = results[case['id']]
            issues.extend(problems)
            try:
                require_error(error, output, ['already exists'])
            except ValueError as exc:
                issues.append(case['id'] + ': ' + str(exc))
        after = inventory(root)
        if before != after:
            issues.append('An existing or dangling destination changed the directory')
        return dict(protocol=protocol, passed=not issues, execution=execution,
                    before=before, after=after, verificationIssues=issues)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir', type=Path, default=ROOT / '.build/debug')
    parser.add_argument('--output', type=Path, default=ROOT / 'artifacts/file-management/ReferenceResults.json')
    arguments = parser.parse_args()
    fixture = json.loads(FIXTURE.read_text())
    if fixture['caseCount'] != len(fixture['cases']):
        raise SystemExit('Fixed fixture count differs')
    binary = arguments.binary_dir.resolve()
    receipt = {'schemaVersion': 1, 'recordedAtUTC': datetime.now(timezone.utc).isoformat(),
               'sourceCommit': git_metadata('rev-parse', 'HEAD'), 'sourceFingerprint': source_fingerprint(),
               'version': version(), 'platform': platform.platform(),
               'swiftVersion': subprocess.check_output(['swift', '--version'], text=True).strip(),
               'fixtureSHA256': digest(FIXTURE), 'verifierSHA256': digest(Path(__file__)),
               'binarySHA256': {name: digest(binary / name) for name in ('axiom', 'axiom-mcp')},
               'adjacentResources': adjacent_resources(binary), 'caseCount': fixture['caseCount'],
               'scope': fixture['scope'], 'nativeUIExecuted': False, 'results': []}
    for protocol in ('CLI', 'MCP'):
        receipt['results'].append(verify_protocol(binary, protocol, fixture))
    receipt['cliPassed'], receipt['mcpPassed'] = [result['passedCount'] for result in receipt['results']]
    receipt['passed'] = all(result['passed'] for result in receipt['results'])
    aliases = receipt['destinationLinks'] = [check_destination_links(binary, name) for name in ('CLI', 'MCP')]
    receipt['passed'] = receipt['passed'] and all(item['passed'] for item in aliases)
    receipt['nativeTrashExecuted'] = all(result['nativeTrashExecuted'] for result in receipt['results'])
    receipt['verificationIssues'] = [result['protocol'] + ': ' + issue
                                    for result in receipt['results'] + aliases for issue in result['verificationIssues']]
    arguments.output.parent.mkdir(parents=True, exist_ok=True)
    arguments.output.write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + '\n')
    print(json.dumps({key: receipt[key] for key in ('sourceCommit', 'caseCount', 'cliPassed', 'mcpPassed',
                                                  'passed', 'nativeTrashExecuted', 'verificationIssues')}, sort_keys=True))
    raise SystemExit(0 if receipt['passed'] else 1)


if __name__ == '__main__':
    main()
