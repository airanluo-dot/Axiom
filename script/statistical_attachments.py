"""Bounded diagnostic transport for the independent statistical XCUITest.

This module never creates or replaces an .axiom workspace. Only the real app,
operated through the system save panel by XCTest, may create that file.
"""
import base64
import hashlib
from pathlib import Path

from extract_native_student_evidence import MAX_FILE_BYTES, MAX_TOTAL_BYTES, parse_json, read_attachment

TEST_NAME = 'testTypedStatisticalPlotsSaveAndReopen'
TEST_IDENTIFIER = 'StudentWorkflowUITests/' + TEST_NAME + '()'
FORMAT = 'io.github.airanluo-dot.Axiom.statistical-evidence'
RECEIPT = 'StatisticalUIResults.json'
MAX_BYTES = 128 * 1024 * 1024
STEPS = {'stat00-empty-workspace', 'stat01-input-1', 'stat01-input-2', 'stat01-input-3',
         'stat02-canvas-before-save', 'stat03-location', 'stat03-system-save-panel',
         'stat04-location', 'stat04-system-open-panel', 'stat05-reopened-1',
         'stat05-reopened-2', 'stat05-reopened-3', 'stat06-canvas-after-reopen',
         'stat99-final-ui-state', 'stat-failure'}
SETTINGS_RECEIPT = 'StatisticalSettingsUIResults.json'
SETTINGS_STEPS = {
    'settings07-save-as-menu', 'settings07-location', 'settings07-system-save-panel',
    'settings08-histogram', 'settings09-dotplot', 'settings10-box-drafts',
    'settings11-applied', 'settings11-canvas-applied', 'settings12-undo', 'settings12-canvas-undo',
    'settings13-redo', 'settings13-canvas-redo', 'settings14-location', 'settings14-system-open-panel',
    'settings15-reopened-1', 'settings15-reopened-2', 'settings15-reopened-3',
    'settings15-canvas-reopened', 'settings-failure'}
STEPS |= SETTINGS_STEPS
ALLOWED = {RECEIPT, SETTINGS_RECEIPT, 'stat00-open-panel-accessibility.txt'} | {
    name + suffix for name in STEPS for suffix in ('.png', '-accessibility.txt')}


def check(condition, message):
    if not condition:
        raise ValueError(message)


def read_envelope(directory):
    try:
        manifest, filename, raw = read_attachment(directory, 'AxiomStatisticalEvidence', MAX_BYTES,
                                                expected_test_identifier=TEST_IDENTIFIER)
        packet = parse_json(raw)
    except RuntimeError as exc:
        raise ValueError(str(exc)) from exc
    check(isinstance(packet, dict) and packet.get('format') == FORMAT
          and type(packet.get('version')) is int and packet['version'] == 1,
          'Unexpected statistical evidence format')
    entries = packet.get('files')
    check(isinstance(entries, list) and 1 <= len(entries) <= len(ALLOWED), 'Unexpected statistical file count')
    files, total = {}, 0
    for item in entries:
        check(isinstance(item, dict) and set(item) == {'name', 'base64', 'sha256'}
              and all(isinstance(value, str) for value in item.values()), 'Malformed statistical evidence record')
        name = item['name']
        check(name in ALLOWED and name not in files, 'Unexpected or duplicate statistical evidence path')
        check(len(item['base64']) <= ((MAX_FILE_BYTES + 2) // 3) * 4, 'Oversized encoded statistical file')
        data = base64.b64decode(item['base64'], validate=True)
        total += len(data)
        check(len(data) <= MAX_FILE_BYTES and total <= MAX_TOTAL_BYTES, 'Oversized statistical UI evidence')
        check(data and hashlib.sha256(data).hexdigest() == item['sha256'], 'Statistical attachment digest mismatch')
        if name.endswith('.png'):
            check(data.startswith(b'\x89PNG\r\n\x1a\n'), 'Invalid statistical screenshot signature')
        elif name.endswith('.txt'):
            data.decode('utf-8')
        else:
            value = parse_json(data)
            check(isinstance(value, dict) and value.get('test') == TEST_NAME, 'Wrong test in statistical receipt')
        files[name] = data
    check(RECEIPT in files, 'Missing statistical UI receipt')
    return files, {'testIdentifier': TEST_IDENTIFIER,
                   'manifestSHA256': hashlib.sha256(manifest).hexdigest(),
                   'filename': filename, 'sha256': hashlib.sha256(raw).hexdigest(),
                   'files': {name: hashlib.sha256(data).hexdigest() for name, data in files.items()}}


def export_evidence(output, expected_app=None):
    """Export diagnostics only; bind passing receipts to an existing UI file."""
    files, ledger = read_envelope(output / 'Attachments')
    if expected_app is not None:
        ui = parse_json(files[RECEIPT])
        check(type(ui.get('schemaVersion')) is int and ui['schemaVersion'] == 1
              and ui.get('status') in ('running', 'failed', 'passed')
              and type(ui.get('nativeUIExecuted')) is bool, 'Malformed original statistical UI receipt')
        check(ui.get('appPath') == str(Path(expected_app).resolve()), 'Statistical receipt belongs to another app')
        document = output.resolve() / 'Documents/StatisticalWorkflow.axiom'
        check(ui.get('documentPath') == str(document), 'Statistical receipt belongs to another document')
        if ui['status'] == 'passed':
            check(document.is_file() and not document.is_symlink(), 'Missing UI-saved statistical workspace')
            raw = document.read_bytes()
            actual = hashlib.sha256(raw).hexdigest()
            check(ui['nativeUIExecuted'] and ui.get('savedDocumentSHA256') == actual
                  and ui.get('reopenedDocumentSHA256') == actual
                  and ui.get('savedDocumentBytes') == ui.get('reopenedDocumentBytes') == len(raw),
                  'Statistical save/reopen receipt differs from the actual document')
        for key in ('beforeSaveCanvas', 'afterReopenCanvas'):
            if key in ui or ui['status'] == 'passed':
                canvas = ui.get(key)
                check(isinstance(canvas, dict) and canvas.get('png') in files
                      and canvas['png'].endswith('.png')
                      and ledger['files'][canvas['png']] == canvas.get('pngSHA256'),
                      'Statistical Canvas bytes differ from ' + key)
        if SETTINGS_RECEIPT in files:
            settings = parse_json(files[SETTINGS_RECEIPT])
            configured = output.resolve() / 'Documents/ConfiguredStatisticalWorkflow.axiom'
            check(type(settings.get('schemaVersion')) is int and settings['schemaVersion'] == 1
                  and settings.get('kind') == 'axiom-native-statistical-settings'
                  and settings.get('test') == TEST_NAME and type(settings.get('nativeUIExecuted')) is bool
                  and settings.get('status') in ('running', 'failed', 'passed'),
                  'Malformed statistical settings receipt')
            check(settings.get('appPath') == ui['appPath']
                  and settings.get('originalDocumentPath') == str(document)
                  and settings.get('configuredDocumentPath') == str(configured),
                  'Settings evidence belongs to another app or document')
            if settings['status'] == 'passed':
                check(configured.is_file() and not configured.is_symlink() and document.is_file()
                      and not document.is_symlink(), 'The UI did not save both statistical documents')
                configured_hash = hashlib.sha256(configured.read_bytes()).hexdigest()
                original_hash = hashlib.sha256(document.read_bytes()).hexdigest()
                check(settings.get('nativeUIExecuted') is True
                      and settings.get('configuredSavedSHA256') == settings.get('configuredReopenedSHA256') == configured_hash
                      and settings.get('originalDocumentSHA256') == settings.get('originalDocumentSHA256After') == original_hash,
                      'Settings receipt differs from the actual native files')
            for key in ('appliedCanvas', 'undoCanvas', 'redoCanvas', 'reopenedCanvas'):
                if key in settings or settings['status'] == 'passed':
                    canvas = settings.get(key)
                    check(isinstance(canvas, dict) and canvas.get('png') in files
                          and canvas['png'].endswith('.png')
                          and ledger['files'][canvas['png']] == canvas.get('pngSHA256'),
                          'Actual settings Canvas bytes differ from ' + key)
        if 'configurationWorkflow' in ui:
            binding = ui['configurationWorkflow']
            check(isinstance(binding, dict) and binding.get('status') == 'passed'
                  and binding.get('evidence') == SETTINGS_RECEIPT and SETTINGS_RECEIPT in files
                  and binding.get('evidenceSHA256') == ledger['files'][SETTINGS_RECEIPT],
                  'The parent statistical result is not bound to its original settings attachment')
            settings = parse_json(files[SETTINGS_RECEIPT])
            check(settings.get('status') == 'passed'
                  and binding.get('configuredDocumentPath') == settings.get('configuredDocumentPath')
                  and binding.get('configuredDocumentSHA256') == settings.get('configuredReopenedSHA256')
                  and binding.get('originalDocumentSHA256') == settings.get('originalDocumentSHA256After'),
                  'Settings and parent statistical file identities differ')
    for name in files:
        target = output / name
        check(not target.exists() and not target.is_symlink(), 'Prior statistical evidence must be preserved')
    for name, data in files.items():
        with (output / name).open('xb') as stream:
            stream.write(data)
    return ledger
