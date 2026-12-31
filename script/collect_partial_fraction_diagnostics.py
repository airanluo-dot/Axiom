#!/usr/bin/env python3
"""Preserve existing native partial-fraction observations; never execute product code."""
import base64
import hashlib
import io
import json
from pathlib import Path
import zipfile

from release_gate import source_fingerprint
from test_formula_context_reference import git_metadata
from version import ROOT

OUTPUT = ROOT / 'artifacts/native-partial-fractions'


def main():
    OUTPUT.mkdir(parents=True, exist_ok=True)
    source = git_metadata('rev-parse', 'HEAD')
    files = sorted(path for path in OUTPUT.rglob('*') if path.is_file() and path.name not in ('Evidence.zip', 'Archive.json'))
    required = ['SourceIdentity.json', 'ReferenceResults.json']
    receipt = {'schemaVersion': 1, 'sourceCommit': source, 'sourceFingerprint': source_fingerprint(),
               'missing': [name for name in required if not (OUTPUT / name).is_file()],
               'files': [], 'productExecuted': False,
               'scope': 'Original saved observations only; a successful collection does not mean mathematical verification passed.'}
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, 'w', compression=zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
        total = 0
        for path in files:
            raw = path.read_bytes()
            total += len(raw)
            if total > 96 * 1024 * 1024:
                raise ValueError('Original diagnostic files exceed the log archive budget; raw artifact files remain available')
            relative = str(path.relative_to(OUTPUT))
            receipt['files'].append({'path': relative, 'bytes': len(raw), 'sha256': hashlib.sha256(raw).hexdigest()})
            archive.writestr(relative, raw)
    raw = buffer.getvalue()
    receipt['archiveBytes'] = len(raw)
    receipt['archiveSHA256'] = hashlib.sha256(raw).hexdigest()
    (OUTPUT / 'Evidence.zip').write_bytes(raw)
    (OUTPUT / 'Archive.json').write_text(json.dumps(receipt, indent=2) + '\n')
    payload = base64.b64encode(raw).decode('ascii')
    meta = {'path': 'Evidence.zip', 'bytes': len(raw), 'sha256': receipt['archiveSHA256'],
            'base64Characters': len(payload), 'chunks': (len(payload) + 4095) // 4096,
            'sourceCommit': source, 'sourceFingerprint': receipt['sourceFingerprint']}
    print('AXIOM_PARTIAL_FRACTION_BEGIN ' + json.dumps(meta), flush=True)
    for start in range(0, len(payload), 4096):
        print('AXIOM_PARTIAL_FRACTION_DATA ' + json.dumps(
            {'path': 'Evidence.zip', 'index': start // 4096, 'data': payload[start:start + 4096]}), flush=True)
    print('AXIOM_PARTIAL_FRACTION_END ' + json.dumps(meta), flush=True)
    print('AXIOM_PARTIAL_FRACTION_ARCHIVE ' + json.dumps(receipt), flush=True)
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
