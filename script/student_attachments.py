"""Export the actual XCUITest attachment without granting the runner repository write access."""
import base64
import hashlib
from pathlib import Path

from extract_native_student_evidence import (
    TEST_IDENTIFIER, TEST_NAME, MAX_FILE_BYTES, MAX_TOTAL_BYTES,
    parse_json, read_attachment,
)

TEST = TEST_IDENTIFIER
FORMAT = 'io.github.airanluo-dot.Axiom.student-evidence'
STEPS = {'00-empty-workspace', '01-entered-curves-and-intersections', '02-canvas-before-save',
         '03-location', '04-location', '03-system-save-panel', '04-system-open-panel', '05-reopened-curves-and-intersections',
         '06-canvas-after-reopen', '07-new-window', '07-independent-window-after-redo',
         '07-location', '07-system-save-panel', '08-original-after-independent-window',
         '09-point-before-drag', '09-point-coordinate-selection', '10-point-after-drag', '11-point-after-keyboard',
         '12-point-after-redo', '13-location', '13-system-save-panel',
         '13-autosave-initial', '13-autosave-disabled', '13-autosave-restored',
         '14-location', '14-system-open-panel', '15-point-after-reopen',
         '99-final-ui-state', 'failure'}
ALLOWED = {'UIResults.json', 'AutosaveResults.json', 'PointCoordinateCopy.json', '00-open-panel-accessibility.txt'} | {
    name+suffix for name in STEPS for suffix in ('.png', '-accessibility.txt')}
MAX_BYTES = 128 * 1024 * 1024


def check(condition, message):
    if not condition:
        raise ValueError(message)


def read_envelope(directory):
    try:
        manifest, filename, raw = read_attachment(directory, 'AxiomStudentEvidence', MAX_BYTES)
        packet = parse_json(raw)
    except RuntimeError as exc:
        raise ValueError(str(exc)) from exc
    check(isinstance(packet, dict) and packet.get('format') == FORMAT
          and type(packet.get('version')) is int and packet['version'] == 1,
          'Unexpected student evidence format')
    entries = packet.get('files')
    check(isinstance(entries, list) and 1 <= len(entries) <= len(ALLOWED), 'Unexpected file count')
    files = {}
    total = 0
    for item in entries:
        check(isinstance(item, dict) and set(item) == {'name', 'base64', 'sha256'}
              and all(isinstance(value, str) for value in item.values()), 'Malformed evidence record')
        name = item['name']
        check(name in ALLOWED and name not in files, 'Unexpected or duplicate student evidence path')
        check(len(item['base64']) <= ((MAX_FILE_BYTES + 2) // 3) * 4, 'Oversized encoded file')
        data = base64.b64decode(item['base64'], validate=True)
        total += len(data)
        check(len(data) <= MAX_FILE_BYTES and total <= MAX_TOTAL_BYTES, 'Oversized UI evidence')
        check(data and hashlib.sha256(data).hexdigest() == item['sha256'], 'Attachment digest mismatch')
        if name.endswith('.png'):
            check(data.startswith(b'\x89PNG\r\n\x1a\n'), 'Invalid screenshot signature')
        elif name.endswith('.txt'):
            data.decode('utf-8')
        else:
            try:
                ui = parse_json(data)
            except RuntimeError as exc:
                raise ValueError(str(exc)) from exc
            check(isinstance(ui, dict) and ui.get('test') == TEST_NAME, 'Wrong test in receipt')
        files[name] = data
    check('UIResults.json' in files, 'Missing UI receipt')
    return files, {'manifestSHA256':hashlib.sha256(manifest).hexdigest(), 'filename':filename, 'sha256':hashlib.sha256(raw).hexdigest(),
                   'files':{k:hashlib.sha256(v).hexdigest() for k,v in files.items()}}


def export_evidence(output, expected_app=None):
    """Only diagnostic files are permitted. Never create or replace a workspace."""
    files, ledger = read_envelope(output/'Attachments')
    if expected_app is not None:
        ui = parse_json(files['UIResults.json'])
        check(ui.get('schemaVersion') == 2 and ui.get('status') in ('running', 'failed', 'passed')
              and type(ui.get('nativeUIExecuted')) is bool, 'Malformed original UI receipt')
        check(ui.get('appPath') == str(Path(expected_app).resolve()), 'Receipt belongs to a different app')
        document = output.resolve()/'Documents/StudentWorkflow.axiom'
        check(ui.get('documentPath') == str(document), 'Receipt belongs to a different document path')
        # Only the app can save this file. The attachment contains diagnostics.
        if ui['status'] == 'passed':
            check(document.is_file() and not document.is_symlink(), 'Missing UI-saved workspace')
            actual = hashlib.sha256(document.read_bytes()).hexdigest()
            check(ui['nativeUIExecuted'] and ui.get('savedDocumentSHA256') == actual
                  and ui.get('reopenedDocumentSHA256') == actual, 'Saved/reopened document differs')
        for key in ('beforeSaveCanvas', 'afterReopenCanvas'):
            if key in ui or ui['status'] == 'passed':
                canvas = ui.get(key)
                check(isinstance(canvas, dict) and canvas.get('png') in files
                      and canvas['png'].endswith('.png')
                      and ledger['files'][canvas['png']] == canvas.get('pngSHA256'),
                      'Canvas bytes differ from ' + key)
        point = ui.get('pointInteraction', {})
        binding = point.get('autosave') if isinstance(point, dict) else None
        if binding is not None:
            check(isinstance(binding, dict) and binding.get('status') == 'passed'
                  and binding.get('evidence') == 'AutosaveResults.json'
                  and 'AutosaveResults.json' in files
                  and ledger['files']['AutosaveResults.json'] == binding.get('evidenceSHA256'),
                  'Autosave receipt differs from the retained XCTest attachment')
        copy_binding = point.get('coordinateCopy') if isinstance(point, dict) else None
        if copy_binding is not None:
            check(isinstance(copy_binding, dict) and copy_binding.get('status') == 'passed'
                  and copy_binding.get('evidence') == 'PointCoordinateCopy.json'
                  and 'PointCoordinateCopy.json' in files
                  and ledger['files']['PointCoordinateCopy.json'] == copy_binding.get('evidenceSHA256'),
                  'Point coordinate copy receipt differs from the actual XCTest attachment')
        if 'PointCoordinateCopy.json' in files:
            copy = parse_json(files['PointCoordinateCopy.json'])
            check(copy.get('kind') == 'axiom-native-point-coordinate-copy'
                  and type(copy.get('schemaVersion')) is int and copy['schemaVersion'] == 1
                  and copy.get('status') in ('failed', 'passed') and copy.get('nativeUIExecuted') is True
                  and copy.get('fieldIdentifier') == 'workspace.analysis.point',
                  'Malformed original point coordinate copy evidence')
        # Older native receipts did not claim autosave. Transport remains
        # backward compatible; the current runner separately requires it.
        if 'AutosaveResults.json' in files:
            autosave = parse_json(files['AutosaveResults.json'])
            check(autosave.get('kind') == 'axiom-native-autosave'
                  and type(autosave.get('schemaVersion')) is int and autosave['schemaVersion'] == 1
                  and autosave.get('status') in ('running', 'awaiting-reopen', 'failed', 'passed')
                  and autosave.get('documentPath') == str(output.resolve()/'Documents/DraggedPoint.axiom'),
                  'Malformed or unrelated autosave diagnostic attachment')
    for name in files:
        target = output/name
        check(not target.exists() and not target.is_symlink(), 'Prior evidence must be preserved')
    for name,data in files.items():
        with (output/name).open('xb') as stream:
            stream.write(data)
    return ledger
