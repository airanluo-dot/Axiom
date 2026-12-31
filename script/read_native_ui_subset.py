#!/usr/bin/env python3
"""Select real UI receipts, original XCTest packets and display captures from one CI archive."""
import hashlib
import io
import json
from pathlib import Path
import tempfile
import zipfile

from student_attachments import read_envelope
from statistical_attachments import read_envelope as read_statistics
from verify_native_finder_evidence import read_finder_envelope

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / 'artifacts/verified-ui-selection'


def sha(raw):
    return hashlib.sha256(raw).hexdigest()


def require(ok, message):
    if not ok:
        raise ValueError(message)


def select(data, plan, output):
    require(len(data) == plan['size_in_bytes'] and 'sha256:' + sha(data) == plan['digest'],
            'Original GitHub artifact identity differs')
    original_source = plan['name'].removeprefix('Axiom-native-evidence-')
    output.mkdir(parents=True, exist_ok=True)
    result = {'original': plan, 'sourceCommit': original_source, 'files': {}, 'packets': [],
              'scope': 'Byte-identical subset of original UI data. No product execution or modified screenshot.'}
    path = output / 'UI.zip'
    with zipfile.ZipFile(io.BytesIO(data)) as archive, tempfile.TemporaryDirectory() as tmp:
        names = archive.namelist()
        require(len(names) == len(set(names)) and sum(i.file_size for i in archive.infolist()) <= 512*1024**2,
                'Unexpected archive inventory')
        require(archive.testzip() is None, 'Original CRC failure')
        selected = set()
        for kind in ['student', 'finder']:
            prefix = 'artifacts/native-' + kind + '-ui/'
            folder = Path(tmp) / kind
            folder.mkdir()
            primary = prefix + 'Native' + kind.title() + 'UIResults.json'
            summary = json.loads(archive.read(primary))
            require(summary['sourceCommit'] == original_source, 'Native invocation source mismatch')
            require(summary['sourceFingerprint'] == plan['fingerprint'], 'Source fingerprint differs')
            require(summary.get('sourceWorktreeChanges') == [], 'Native source was modified')
            selected.add(primary)
            readers = [(read_finder_envelope, 'attachmentLedger')] if kind == 'finder' else [
                (read_envelope, 'attachmentLedger'), (read_statistics, 'statisticalAttachmentLedger')]
            for filename in ['manifest.json'] + [summary[key]['filename'] for _, key in readers]:
                require(filename == Path(filename).name, 'Attachment filename escaped the source')
                member = prefix + 'Attachments/' + filename
                (folder / filename).write_bytes(archive.read(member))
                selected.add(member)
            for reader, key in readers:
                files, ledger = reader(folder)
                require(ledger == summary[key], 'The original packet failed its ledger')
                for filename, content in files.items():
                    member = prefix + filename
                    require(archive.read(member) == content, 'Original attachment mismatch')
                    selected.add(member)
                result['packets'].append({'kind': kind, 'key': key, 'sha256': ledger['sha256'],
                                          'members': len(files)})
            for n in names:
                if n.startswith(prefix) and not n.endswith('/'):
                    rel = Path(n[len(prefix):])
                    require(not rel.is_absolute() and '..' not in rel.parts, 'Unexpected relative path')
                    if (len(rel.parts) == 1 and rel.suffix in ('.json','.txt','.png')) or (
                            rel.parts[0] == 'Documents' and rel.suffix == '.axiom'):
                        selected.add(n)
        with zipfile.ZipFile(path, 'w', zipfile.ZIP_DEFLATED, compresslevel=9) as dest:
            for name in sorted(selected):
                raw = archive.read(name)
                result['files'][name] = {'bytes':len(raw), 'sha256':sha(raw)}
                dest.writestr(name, raw)
    result.update(verified=True, subsetSHA256=sha(path.read_bytes()), subsetBytes=path.stat().st_size)
    (output/'Receipt.json').write_text(json.dumps(result, indent=2, ensure_ascii=False)+'\n')
    print(original_source, len(selected), path.stat().st_size, result['subsetSHA256'])


def main():
    from read_build67_ci_evidence import request
    plan = json.loads((ROOT / 'script/native_ui_readback.json').read_text())
    artifact = plan['id']
    if type(artifact) is not int or artifact <= 0:
        raise ValueError('Invalid original artifact identifier')
    actual = request('actions/artifacts/' + str(artifact))
    require(not actual['expired'] and all(actual[k] == plan[k] for k in ('id','size_in_bytes','digest','name')),
            'The original artifact has expired or differs')
    require(all(actual['workflow_run'][k] == plan['workflow_run'][k] for k in ('id','head_sha')),
            'Unexpected workflow source')
    data = request('actions/artifacts/' + str(artifact) + '/zip', binary=True)
    select(data, plan, OUTPUT)


if __name__ == '__main__':
    main()
