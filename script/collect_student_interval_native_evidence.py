#!/usr/bin/env python3
"""Collect only the previously unexecuted direct Student interval ABI checks."""
import base64
import hashlib
import json
import os
from pathlib import Path
import sys
import zipfile

from release_gate import source_fingerprint
from test_exact_geometry_reference import digest
from test_formula_context_reference import git_metadata
from version import ROOT

OUT = ROOT / 'artifacts/student-interval'
SHARED_SOURCE = 'c6b647da7c874e363a241bd8b4f80d0afe310198'


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    issues = []
    result = {'schemaVersion': 1, 'phase': 'native-only', 'issues': issues,
              'swiftTestsExecuted': False, 'cliMcpExecuted': False, 'nativeMacExecuted': False,
              'priorSharedSource': SHARED_SOURCE,
              'priorSharedRun': 'https://github.com/airanluo-dot/Axiom/actions/runs/52999959451',
              'scope': 'Only direct C ABI checks after the receipt-path fix. Prior shared results retain their original source/run identity.'}
    try:
        result['sourceCommit'] = git_metadata('rev-parse', 'HEAD')
        result['sourceFingerprint'] = source_fingerprint()
        if not result['sourceCommit'] or result['sourceCommit'] != os.environ['GITHUB_SHA']:
            raise ValueError('Checkout differs from the triggering source')
        changes = git_metadata('diff', '--name-only', SHARED_SOURCE, '--', 'Sources', 'Package.swift',
                               'Package.resolved', 'Schema', 'ThirdParty').splitlines()
        result['productDifferencesFromSharedSource'] = changes
        if changes:
            raise ValueError('Native-only continuation changed already-tested product inputs')
        result['productSourceTree'] = git_metadata('rev-parse', 'HEAD:Sources')
        result['priorProductSourceTree'] = git_metadata('rev-parse', SHARED_SOURCE + ':Sources')
        if result['productSourceTree'] != result['priorProductSourceTree']:
            raise ValueError('Actual product trees differ')
        result['stepOutcomes'] = {key: os.environ.get('STUDENT_INTERVAL_' + key)
                                  for key in ('IDENTITY', 'DEPENDENCIES', 'NATIVE')}
        if any(value != 'success' for value in result['stepOutcomes'].values()):
            issues.append('A required native-only step did not succeed')
        native_path = OUT / 'NativeResults.json'
        native = json.loads(native_path.read_text())
        if (native.get('sourceCommit') != result['sourceCommit']
                or native.get('sourceFingerprint') != result['sourceFingerprint']):
            raise ValueError('Native checker source identity differs')
        if native.get('passed') is not True or native.get('verificationIssues') != []:
            issues.append('Native ABI reported failures')
        for key, count in (('results', 36), ('boundaries', 17), ('concurrent', 36)):
            rows = native.get(key, [])
            if len(rows) != count or any(row.get('passed') is not True for row in rows):
                issues.append('Incomplete or failing native group: ' + key)
        result['nativeABI'] = {'sha256': digest(native_path), 'librarySHA256': native.get('librarySHA256'),
            'loadedImages': native.get('loadedImages'),
            **{key: sum(row.get('passed') is True for row in native.get(key, []))
               for key in ('results', 'boundaries', 'concurrent')}}
        if git_metadata('status', '--porcelain'):
            issues.append('Worktree changed during native checks')
    except Exception as error:
        issues.append(type(error).__name__ + ': ' + str(error))
    result['passed'] = not issues
    (OUT / 'Results.json').write_text(json.dumps(result, indent=2) + '\n')
    paths = sorted(p for p in OUT.iterdir() if p.is_file() and p.name not in ('Evidence.zip', 'Archive.json'))
    archive = OUT / 'Evidence.zip'
    with zipfile.ZipFile(archive, 'w', compression=zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for path in paths:
            z.write(path, arcname=path.name)
    (OUT / 'Archive.json').write_text(json.dumps({'bytes': archive.stat().st_size, 'sha256': digest(archive),
        'members': [{'path': p.name, 'bytes': p.stat().st_size, 'sha256': digest(p)} for p in paths]}, indent=2) + '\n')
    names = ['SourceIdentity.json', 'Results.json', 'Archive.json']
    if archive.stat().st_size <= 2_000_000:
        names.append('Evidence.zip')
    else:
        print('STUDENT_INTERVAL_ARCHIVE_ARTIFACT_ONLY ' + str(archive.stat().st_size), flush=True)
    for name in names:
        path = OUT / name
        if not path.exists():
            print('STUDENT_INTERVAL_MISSING ' + name, flush=True)
            continue
        raw = path.read_bytes()
        encoded = base64.b64encode(raw).decode('ascii')
        print('STUDENT_INTERVAL_BEGIN ' + json.dumps({'path': name, 'bytes': len(raw),
              'sha256': hashlib.sha256(raw).hexdigest(), 'base64Bytes': len(encoded)}), flush=True)
        for offset in range(0, len(encoded), 12000):
            print('STUDENT_INTERVAL_CHUNK ' + json.dumps({'path': name, 'offset': offset,
                  'data': encoded[offset:offset + 12000]}), flush=True)
        print('STUDENT_INTERVAL_END ' + name, flush=True)
    print(json.dumps(result), flush=True)
    return 0 if result['passed'] else 1


if __name__ == '__main__':
    sys.exit(main())
