#!/usr/bin/env python3
"""Preserve existing test evidence in recoverable workflow log frames.

This is a read-only observer of the configured existing input files. Its exit status describes
emission, never whether native tests passed. Missing or malformed results remain
explicit, and their available original bytes are never filtered or rewritten.
"""
import argparse
import base64
from collections import Counter
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
INPUTS = ('native-tests.xml', 'native-tests-swift-testing.xml', 'NativeMethods.json')
PORTABLE_INPUTS = ('portable-tests.xml', 'portable-tests-swift-testing.xml',
                   'protocol/ReferenceSuiteResults.json')
STUDENT_INPUTS = (
    'NativeStudentUIResults.json', 'UIResults.json', 'StatisticalUIResults.json',
    'StatisticalSettingsUIResults.json', 'PointCoordinateCopy.json',
    'ReadbackResults.json', 'StatisticalReadbackResults.json', 'AutosaveResults.json',
    'Logs/test-without-building.log', 'Logs/xcresult-summary.log',
    'Logs/read-only-cli-mcp.log',
)
PREFIX = 'AXIOM_NATIVE_TEST_EVIDENCE_'
CHUNK_CHARACTERS = 4096


def message(kind, value):
    print(PREFIX + kind + ' ' + json.dumps(value, ensure_ascii=True, separators=(',', ':')),
          flush=True)


def source_identity():
    result = {'sourceCommit': None, 'sourceFingerprint': None,
              'githubSHA': os.environ.get('GITHUB_SHA'),
              'githubRunID': os.environ.get('GITHUB_RUN_ID'),
              'githubRunAttempt': os.environ.get('GITHUB_RUN_ATTEMPT'),
              'githubJob': os.environ.get('GITHUB_JOB'), 'errors': []}
    try:
        command = ['git', '-c', f'safe.directory={ROOT}', 'rev-parse', 'HEAD']
        result['sourceCommit'] = subprocess.check_output(command, cwd=ROOT, text=True,
                                                        stderr=subprocess.PIPE).strip()
    except (OSError, subprocess.SubprocessError) as error:
        result['errors'].append({'field': 'sourceCommit', 'error': str(error)})
    try:
        from release_gate import source_fingerprint
        result['sourceFingerprint'] = source_fingerprint()
    except Exception as error:
        result['errors'].append({'field': 'sourceFingerprint', 'error': str(error)})
    result['githubSHAMatchesCommit'] = (
        result['githubSHA'] == result['sourceCommit']
        if result['githubSHA'] and result['sourceCommit'] else None)
    return result


def xml_observations(raw):
    report = ET.fromstring(raw)
    cases = list(report.iter('testcase'))
    identities = Counter((case.get('classname'), case.get('name')) for case in cases)
    return {
        'testcases': len(cases),
        'failures': sum(1 for _ in report.iter('failure')),
        'errors': sum(1 for _ in report.iter('error')),
        'skipped': sum(1 for _ in report.iter('skipped')),
        'uniqueIdentities': len(identities),
        'missingIdentityFields': sum(not key[0] or not key[1] for key in
                                     ((case.get('classname'), case.get('name')) for case in cases)),
        'duplicateIdentities': [
            {'classname': key[0], 'name': key[1], 'occurrences': count}
            for key, count in identities.items() if count > 1],
        'reportedSuiteAttributes': [dict(suite.attrib) for suite in report.iter('testsuite')],
        'countSemantics': 'Observed elements; failures/errors may exceed failed test methods. '
                          'No passing result or native acceptance is inferred.',
    }


def capture(path):
    entry = {'path': path.name, 'status': None, 'bytes': None, 'sha256': None}
    try:
        raw = path.read_bytes()
    except FileNotFoundError:
        entry['status'] = 'missing'
        return entry, None
    except OSError as error:
        entry.update(status='read-error', error=str(error))
        return entry, None
    entry.update(status='present', bytes=len(raw), sha256=hashlib.sha256(raw).hexdigest())
    try:
        if path.suffix == '.xml':
            entry['observations'] = xml_observations(raw)
            entry['parseStatus'] = 'parsed'
        elif path.suffix == '.json':
            entry['observations'] = {'originalJSON': json.loads(raw)}
            entry['parseStatus'] = 'parsed'
        else:
            entry['observations'] = {'format': 'original command log; no test outcome inferred'}
            entry['parseStatus'] = 'raw-log'
    except (ValueError, UnicodeError, ET.ParseError) as error:
        entry.update(parseStatus='malformed', parseError=str(error))
    return entry, raw


def emit_file(entry, raw, identity):
    payload = base64.b64encode(raw).decode('ascii') if raw is not None else ''
    count = (len(payload) + CHUNK_CHARACTERS - 1) // CHUNK_CHARACTERS
    record = {
        'schemaVersion': 1, 'path': entry['path'], 'status': entry['status'],
        'bytes': entry['bytes'], 'sha256': entry['sha256'], 'encoding': 'base64',
        'base64Characters': len(payload), 'chunks': count,
        'sourceCommit': identity['sourceCommit'],
        'sourceFingerprint': identity['sourceFingerprint'],
    }
    if 'error' in entry:
        record['error'] = entry['error']
    message('BEGIN', record)
    for index in range(count):
        message('DATA', {'path': entry['path'], 'index': index,
                         'data': payload[index * CHUNK_CHARACTERS:(index + 1) * CHUNK_CHARACTERS]})
    message('END', record)
    return {'chunks': count, 'base64Characters': len(payload),
            'chunkCharacters': CHUNK_CHARACTERS, 'markers': PREFIX + 'BEGIN/DATA/END'}


def write_receipt(path, receipt):
    # Atomic replacement cannot follow an existing diagnostic-file symlink and
    # accidentally overwrite one of the observed input files.
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = None
    try:
        with tempfile.NamedTemporaryFile(mode='w', encoding='utf-8', dir=path.parent,
                                         prefix='.native-test-evidence-', delete=False) as stream:
            temporary = Path(stream.name)
            json.dump(receipt, stream, indent=2, ensure_ascii=True)
            stream.write('\n')
        os.replace(temporary, path)
    finally:
        if temporary is not None:
            temporary.unlink(missing_ok=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--artifacts', type=Path, default=ROOT / 'artifacts')
    parser.add_argument('--test-step-outcome', default='unknown')
    parser.add_argument('--profile', choices=('mathematical', 'student-ui', 'portable'), default='mathematical')
    options = parser.parse_args()
    identity = source_identity()
    receipt = {
        'schemaVersion': 1, 'recordedAtUTC': datetime.now(timezone.utc).isoformat(),
        **identity, 'testStepOutcome': options.test_step_outcome,
        'profile': options.profile, 'files': [],
        'scope': 'Original existing result/command-log bytes and observed XML counts only. '
                 'Missing files, parsing errors and native failures are not converted into passes.',
        'testExecution': False,
    }
    inputs = {'mathematical': INPUTS, 'student-ui': STUDENT_INPUTS,
              'portable': PORTABLE_INPUTS}[options.profile]
    for name in inputs:
        entry, raw = capture(options.artifacts / name)
        entry['path'] = name
        entry['logEnvelope'] = emit_file(entry, raw, identity)
        receipt['files'].append(entry)
    output = options.artifacts / 'NativeTestEvidence.json'
    write_receipt(output, receipt)
    message('SUMMARY', receipt)
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
