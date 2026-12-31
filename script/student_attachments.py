"""Export the actual XCUITest attachment without granting the runner repository write access."""
import base64
import hashlib
import json
from pathlib import Path

TEST = 'StudentWorkflowUITests/testTypedCurvesIntersectionsSaveAndReopen()'
FORMAT = 'io.github.airanluo-dot.Axiom.student-evidence'
STEPS = {'00-empty-workspace', '01-entered-curves-and-intersections', '02-canvas-before-save',
         '03-location', '04-location', '03-system-save-panel', '04-system-open-panel', '05-reopened-curves-and-intersections',
         '06-canvas-after-reopen', '99-final-ui-state', 'failure'}
ALLOWED = {'UIResults.json', '00-open-panel-accessibility.txt'} | {
    name+suffix for name in STEPS for suffix in ('.png', '-accessibility.txt')}
MAX_BYTES = 128 * 1024 * 1024


def check(condition, message):
    if not condition:
        raise ValueError(message)


def read_envelope(directory):
    manifest = json.loads((directory/'manifest.json').read_text())
    selected = [a for case in manifest if case.get('testIdentifier') == TEST
                for a in case.get('attachments', [])
                if a.get('suggestedHumanReadableName', '').startswith('AxiomStudentEvidence')]
    check(len(selected) == 1, 'Expected exactly one attachment for the executed student test')
    filename = selected[0]['exportedFileName']
    check(Path(filename).name == filename, 'Invalid exported attachment path')
    location = directory/filename
    check(not location.is_symlink() and location.is_file() and 0 < location.stat().st_size <= MAX_BYTES,
          'Missing or oversized student attachment')
    raw = location.read_bytes()
    packet = json.loads(raw)
    check(packet.get('format') == FORMAT and packet.get('version') == 1,
          'Unexpected student evidence format')
    entries = packet.get('files')
    check(isinstance(entries, list) and 1 <= len(entries) <= len(ALLOWED), 'Unexpected file count')
    files = {}
    for item in entries:
        name = item['name']
        check(name in ALLOWED and name not in files, 'Unexpected or duplicate student evidence path')
        data = base64.b64decode(item['base64'], validate=True)
        check(data and hashlib.sha256(data).hexdigest() == item['sha256'], 'Attachment digest mismatch')
        if name.endswith('.png'):
            check(data.startswith(b'\x89PNG\r\n\x1a\n'), 'Invalid screenshot signature')
        elif name.endswith('.txt'):
            data.decode('utf-8')
        else:
            check(json.loads(data).get('test') == TEST.split('/')[1].removesuffix('()'), 'Wrong test in receipt')
        files[name] = data
    check('UIResults.json' in files, 'Missing UI receipt')
    return files, {'filename':filename, 'sha256':hashlib.sha256(raw).hexdigest(),
                   'files':{k:hashlib.sha256(v).hexdigest() for k,v in files.items()}}


def export_evidence(output):
    """Only diagnostic files are permitted. Never create or replace a workspace."""
    files, ledger = read_envelope(output/'Attachments')
    for name in files:
        target = output/name
        check(not target.exists() and not target.is_symlink(), 'Prior evidence must be preserved')
    for name,data in files.items():
        with (output/name).open('xb') as stream:
            stream.write(data)
    return ledger
