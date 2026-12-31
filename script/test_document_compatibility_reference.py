#!/usr/bin/env python3
"""Verify original workspace compatibility and reject unsupported versions without rewriting."""
import argparse
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import platform
import subprocess
import uuid

from release_gate import source_fingerprint
from test_formula_context_reference import ProtocolRunner, digest, git_metadata
from test_list_control_reference import adjacent_resources
from version import ROOT, version

FIXTURE = ROOT / 'Docs/ValidationCases/DocumentCompatibility.json'
OUTPUT = ROOT / 'artifacts/document-compatibility/ReferenceResults.json'
CASE_COUNT = 18


def require(condition, message):
    if not condition:
        raise ValueError(message)


def blob_sha(data):
    return hashlib.sha1(b'blob ' + str(len(data)).encode('ascii') + b'\0' + data).hexdigest()


def copy_json(value):
    return json.loads(json.dumps(value, ensure_ascii=False))


def failure(packet, protocol):
    raw = packet['rawResponse']
    if protocol == 'CLI':
        require(raw.get('ok') is False, 'CLI accepted a rejected document')
        detail = raw.get('error')
    else:
        tool = raw.get('result', {})
        require(tool.get('isError') is True, 'MCP accepted a rejected document')
        detail = tool.get('structuredContent', {}).get('error')
        texts = [part.get('text') for part in tool.get('content', []) if part.get('type') == 'text']
        require(len(texts) == 1 and json.loads(texts[0]) == detail,
                'MCP error text and structured error disagree')
    require(isinstance(detail, dict) and isinstance(detail.get('message'), str)
            and bool(detail.get('code')), 'The actual structured document error is missing')
    return detail


class Harness:
    def __init__(self, binary, actual, folder, fixture, original):
        self.runners = {p: ProtocolRunner(binary, p, actual, root=folder) for p in ('CLI', 'MCP')}
        self.folder, self.fixture, self.original = folder, fixture, original
        self.document = json.loads(original)
        self.rows = []
        self.current = None
        self.sequence = 0

    def request(self, protocol, role, operation, arguments, expected_error=False):
        self.sequence += 1
        key = protocol.lower() + '-' + str(self.sequence) + '-' + role
        packet = self.runners[protocol].exchange({key: dict(operation=operation, arguments=arguments)})[key]
        self.current['requests'].append(packet)
        if not expected_error:
            require(not packet['issues'], '; '.join(packet['issues']))
        return packet

    def case(self, spec, protocol):
        row = dict(id=spec['id'], protocol=protocol, passed=False, issues=[], requests=[])
        self.rows.append(row)
        self.current = row
        folder = self.folder / protocol.lower() / spec['id']
        folder.mkdir(parents=True)
        try:
            self.execute(spec, protocol, folder)
            row['passed'] = True
        except Exception as error:
            row['issues'].append(type(error).__name__ + ': ' + str(error))

    def execute(self, spec, protocol, folder):
        other = 'MCP' if protocol == 'CLI' else 'CLI'
        original_path = folder / 'original.axiom'
        original_path.write_bytes(self.original)
        if spec['kind'] == 'legacy-open':
            opened = self.request(protocol, 'open-original', 'document.open',
                                  dict(path=str(original_path)))['value']
            require(opened == self.document, 'Opening the historical document changed its complete model')
            require(original_path.read_bytes() == self.original, 'Opening rewrote the original file')
            return
        if spec['kind'] == 'legacy-save':
            target = folder / 'saved-copy.axiom'
            saved = self.request(protocol, 'save-copy', 'document.save',
                                 dict(path=str(target), document=self.document))['value']
            revision = saved.get('revision')
            require(isinstance(revision, str), 'Saved revision is missing')
            uuid.UUID(revision)
            require(revision != self.document['revision'], 'An explicit save did not renew its revision')
            expected = copy_json(self.document)
            expected['revision'] = revision
            require(saved == expected and json.loads(target.read_bytes()) == expected,
                    'Saving changed historical data other than its explicit save revision')
            reopened = self.request(other, 'cross-open-copy', 'document.open', dict(path=str(target)))['value']
            require(reopened == expected, 'The other helper reopened a different model')
            require(original_path.read_bytes() == self.original, 'Saving a copy changed the original bytes')
            return
        if spec['kind'] == 'legacy-roundtrip':
            target = folder / ('export.' + spec['format'])
            exported = self.request(protocol, 'export-legacy', 'export',
                                    dict(document=self.document, format=spec['format'], destination=str(target)))['value']
            require(exported.get('completeDocument') is True
                    and exported.get('editableMathematicalSource') is True,
                    'Editable export lost its complete-document declaration')
            require(exported.get('includedBlockIDs') == [b['id'] for b in self.document['blocks']],
                    'Historical block identities changed in export')
            require(exported.get('bytes') == target.stat().st_size, 'Reported export bytes differ')
            returned = self.request(other, 'cross-import-legacy', 'import',
                                    dict(path=str(target), format=spec['format']))['value']
            require(returned == self.document, 'Cross-protocol exchange changed the historical model')
            require(original_path.read_bytes() == self.original, 'Exchange changed the original bytes')
            return

        body = dict(schemaVersion=spec.get('version', 2), futurePayload={'preserve': '未知字段 😀'})
        target = folder / 'rejected.axiom'
        destination = folder / 'must-not-create.axiom'
        route = spec.get('route', 'open')
        if spec['kind'] == 'invalid-header':
            body = copy_json(self.document)
            if spec.get('missing'):
                del body['schemaVersion']
            else:
                body['schemaVersion'] = spec['value']
        elif spec['kind'] == 'unknown-field':
            body = copy_json(self.document)
            body['futurePayload'] = {'preserve': '未知字段 😀'}
        elif route == 'changed-shape':
            body = copy_json(self.document)
            body['schemaVersion'] = spec['version']
            body['blocks'] = {'newRepresentation': ['完整保留', 'source']}
            body['settings'] = 'future format layout'
        raw = (json.dumps(body, ensure_ascii=False, indent=3) + '\n\n').encode('utf-8')
        target.write_bytes(raw)
        before = digest(target)
        if route == 'inline':
            packet = self.request(protocol, 'reject-inline', 'document.evaluate',
                                  dict(document=body), expected_error=True)
        elif route == 'import':
            packet = self.request(protocol, 'reject-import', 'import',
                                  dict(path=str(target), format='json', destination=str(destination)), expected_error=True)
        elif route == 'save-new':
            packet = self.request(protocol, 'reject-new-save', 'document.save',
                                  dict(document=body, path=str(destination)), expected_error=True)
        elif route == 'save-existing':
            packet = self.request(protocol, 'reject-existing-save', 'document.save',
                                  dict(document=self.document, path=str(target),
                                       expectedRevision=self.document['revision']), expected_error=True)
        else:
            packet = self.request(protocol, 'reject-open', 'document.open',
                                  dict(path=str(target)), expected_error=True)
        error = failure(packet, protocol)
        require(target.read_bytes() == raw and digest(target) == before,
                'A rejected document was rewritten or lost bytes')
        require(not destination.exists(), 'Rejected input created an output document')
        require(original_path.read_bytes() == self.original, 'Rejected input changed the historical original')
        self.current['rejectedInput'] = dict(path=str(target.relative_to(self.folder)),
                                             bytes=len(raw), sha256=before, error=error)
        if spec['kind'] == 'unsupported':
            require(error['message'].startswith('Document schema ' + str(spec['version']) + ' '),
                    'Unsupported version was misreported as a current-format decoding error')
            require(error['code'] == 'unsupported_document_version' and error.get('foundVersion') == str(spec['version'])
                    and error.get('supportedVersion') == 1, 'The typed unsupported-version response differs')
            if spec['version'] < 1:
                require('newer' not in error['message'].lower(),
                        'An unsupported older version was incorrectly described as newer')
        elif spec['kind'] == 'unknown-field':
            require('Unknown workspace field at $.futurePayload' in error['message'],
                    'Known schema silently discarded an unknown field')
        else:
            require(error.get('code') == 'invalid_document_version' and error.get('field') == 'schemaVersion',
                    'Missing or invalid header did not reach the workspace decoder')
            require(not error['message'].startswith('Document schema '),
                    'A noninteger or missing version was coerced into a schema identity')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary-dir', type=Path, default=ROOT / '.build/debug')
    parser.add_argument('--output', type=Path, default=OUTPUT)
    args = parser.parse_args()
    binary, output = args.binary_dir.resolve(), args.output.resolve()
    fixture = json.loads(FIXTURE.read_text())
    require(fixture['caseCount'] == CASE_COUNT and len(fixture['cases']) == CASE_COUNT,
            'The fixed compatibility cases must not shrink')
    require(len({c['id'] for c in fixture['cases']}) == CASE_COUNT, 'Duplicate compatibility case identities')
    original_path = ROOT / fixture['historical']['fixturePath']
    original = original_path.read_bytes()
    require(len(original) == fixture['historical']['bytes']
            and blob_sha(original) == fixture['historical']['gitBlob'],
            'The historical document does not match its original committed Git blob')
    head, fingerprint = git_metadata('rev-parse', 'HEAD'), source_fingerprint()
    fixture_hash, script_hash, original_hash = digest(FIXTURE), digest(Path(__file__)), digest(original_path)
    binary_hashes = {name: digest(binary / name) for name in ('axiom', 'axiom-mcp')}
    resources = adjacent_resources(binary)
    call = subprocess.run([str(binary / 'axiom'), '--version'], cwd=ROOT,
                          capture_output=True, text=True, timeout=30)
    issues, harness, actual = [], None, {}
    folder = output.parent / 'runs' / uuid.uuid4().hex
    folder.mkdir(parents=True)
    try:
        require(call.returncode == 0 and not call.stderr.strip(), 'Actual version request failed')
        actual = json.loads(call.stdout)
        require(actual['version'] == version()['semver'] and actual['build'] == str(version()['build']),
                'Helpers and checked-out source versions differ')
        harness = Harness(binary, actual, folder, fixture, original)
        for protocol in ('CLI', 'MCP'):
            for spec in fixture['cases']:
                harness.case(spec, protocol)
    except Exception as error:
        issues.append(type(error).__name__ + ': ' + str(error))
    rows = harness.rows if harness else []
    if len(rows) != 2 * CASE_COUNT:
        issues.append('Not every fixed case ran through both actual helpers')
    if source_fingerprint() != fingerprint or git_metadata('rev-parse', 'HEAD') != head:
        issues.append('Source changed during the run')
    if digest(FIXTURE) != fixture_hash or digest(Path(__file__)) != script_hash or digest(original_path) != original_hash:
        issues.append('The historical bytes, fixed cases or checker changed during the run')
    if any(digest(binary / name) != sha for name, sha in binary_hashes.items()) or adjacent_resources(binary) != resources:
        issues.append('The actual helpers or their resources changed during the run')
    counts = {p: sum(r['passed'] for r in rows if r['protocol'] == p) for p in ('CLI', 'MCP')}
    files = [dict(path=str(p.relative_to(output.parent)), bytes=p.stat().st_size, sha256=digest(p))
             for p in sorted(folder.rglob('*')) if p.is_file()]
    receipt = dict(schemaVersion=1, recordedAt=datetime.now(timezone.utc).isoformat(),
                   sourceCommit=head, sourceFingerprint=fingerprint,
                   worktreeChanges=git_metadata('status', '--porcelain').splitlines(),
                   system=platform.system(), architecture=platform.machine(), actualVersion=actual,
                   historicalSource=fixture['historical'], historicalSHA256=original_hash,
                   fixtureSHA256=fixture_hash, scriptSHA256=script_hash,
                   binarySHA256=binary_hashes, adjacentResourceSHA256=resources,
                   caseCount=CASE_COUNT, cliPassed=counts['CLI'], mcpPassed=counts['MCP'],
                   verificationIssues=issues, passed=not issues and all(c == CASE_COUNT for c in counts.values()),
                   nativeUIExecuted=False, schemaMigrationExecuted=False,
                   limitations=fixture['limitations'], files=files, results=rows,
                   versionTranscript=dict(exitCode=call.returncode, stdout=call.stdout, stderr=call.stderr),
                   transcripts={p: r.transcripts for p, r in harness.runners.items()} if harness else {})
    output.write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + '\n')
    print(json.dumps({k: receipt[k] for k in ('sourceCommit', 'caseCount', 'cliPassed', 'mcpPassed', 'verificationIssues', 'passed')}))
    return 0 if receipt['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
