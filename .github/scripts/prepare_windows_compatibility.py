#!/usr/bin/env python3
"""Materialize unchanged Build 85 checks with one identified capture helper.

This prepares test inputs only. It never builds or changes the installed MSI.
"""
import hashlib
import json
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[2]
TESTED = '10c6e06f08e0a13b44e702c32a72dfeb7b549093'
TREE = '6fbb1cb2efbc8173f79afe0e4de8898d651a2825'
WORK = ROOT / '.compat'
REPORT = WORK / 'reports'


def git(*arguments):
    return subprocess.check_output(['git', *arguments], cwd=ROOT)


def prepare():
    assert git('rev-parse', TESTED+'^{tree}').decode().strip() == TREE
    control = git('rev-parse', 'HEAD').decode().strip()
    files = git('ls-tree', '-r', '--name-only', TESTED, 'script').decode().splitlines()
    files = [p for p in files if p.endswith('.py')]
    files += ['Windows/Tests/Window.ps1', 'Windows/Tests/Interaction.ps1',
              'Windows/Tests/WindowCapture.ps1', 'Windows/Tests/interop.py',
              'Docs/ValidationCases/HandwritingFraction.strokes.json',
              'Sources/AxiomVersion/Resources/Version.json']
    records = []
    for relative in files:
        raw = git('show', TESTED+':'+relative)
        dest = WORK / 'tested' / relative
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(raw)
        saved = REPORT / 'source/tested' / relative
        saved.parent.mkdir(parents=True, exist_ok=True)
        saved.write_bytes(raw)
        records.append({'role': 'tested source', 'commit': TESTED, 'path': relative,
                        'bytes': len(raw), 'sha256': hashlib.sha256(raw).hexdigest()})
    for relative in ('.github/scripts/VerifiedWindowCapture.ps1',
                     '.github/scripts/InitializeHostedArmDesktop.ps1',
                     '.github/scripts/run_windows_compatibility.ps1',
                     '.github/scripts/prepare_windows_compatibility.py',
                     '.github/workflows/windows-compatibility.yml',
                     '.github/workflows/windows-arm-compatibility.yml'):
        raw = (ROOT / relative).read_bytes()
        # Git may check text out using CRLF. Save those actual executed bytes.
        committed = git('show', control+':'+relative)
        assert raw.replace(b'\r\n', b'\n') == committed.replace(b'\r\n', b'\n'), relative
        saved = REPORT / 'source/control' / relative
        saved.parent.mkdir(parents=True, exist_ok=True)
        saved.write_bytes(raw)
        records.append({'role': 'compatibility control', 'commit': control, 'path': relative,
                        'bytes': len(raw), 'sha256': hashlib.sha256(raw).hexdigest(),
                        'gitSHA256': hashlib.sha256(committed).hexdigest()})
        if relative.endswith('/VerifiedWindowCapture.ps1'):
            (WORK / 'tested/Windows/Tests/WindowCapture.ps1').write_bytes(raw)
    result = {'schemaVersion': 1, 'testedCommit': TESTED, 'testedTree': TREE,
              'controlCommit': control, 'controlTree': git('rev-parse', 'HEAD^{tree}').decode().strip(),
              'replacement': 'Only the temporary WindowCapture.ps1 uses the identified compatibility helper; '
                             'Window.ps1, Interaction.ps1 and interop.py are unchanged tested Git blobs.',
              'files': records}
    REPORT.mkdir(parents=True, exist_ok=True)
    (REPORT / 'TestSources.json').write_text(json.dumps(result, indent=2)+'\n', encoding='utf-8')
    print('Prepared unchanged Build 85 checks and recorded', len(records), 'source files')


if __name__ == '__main__':
    prepare()
