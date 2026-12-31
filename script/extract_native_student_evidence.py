#!/usr/bin/env python3
"""Copy and bind byte-preserved evidence exported by the real student XCUITest.

This module transports an XCTest attachment; it neither runs the UI nor creates
a replacement workspace. Only bytes already present in the selected attachment
are materialized. A valid transport never changes a failed/running UI result.
"""
import base64
import hashlib
import json
import re
from pathlib import Path, PurePosixPath

TEST_IDENTIFIER = 'StudentWorkflowUITests/testTypedCurvesIntersectionsSaveAndReopen()'
TEST_NAME = 'testTypedCurvesIntersectionsSaveAndReopen'
ATTACHMENT_NAME = 'AxiomStudentUIEvidence'
DOCUMENT_PATH = 'Documents/StudentWorkflow.axiom'
MAX_FILE_BYTES = 32 * 1024 * 1024
MAX_TOTAL_BYTES = 64 * 1024 * 1024
# The JSON includes base64 plus short metadata. This is not a decoded-file limit.
MAX_ATTACHMENT_BYTES = 96 * 1024 * 1024
STEMS = (
    '00-empty-workspace', '01-entered-curves-and-intersections',
    '02-canvas-before-save', '03-system-save-panel', '04-system-open-panel',
    '05-reopened-curves-and-intersections', '06-canvas-after-reopen',
    '99-final-ui-state', 'failure',
)
ALLOWED_FILES = frozenset(('UIResults.json', DOCUMENT_PATH)) | frozenset(
    stem + suffix for stem in STEMS for suffix in ('.png', '-accessibility.txt'))


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def parse_json(data):
    def unique_object(pairs):
        value = {}
        for key, item in pairs:
            require(key not in value, 'Duplicate JSON key in XCTest evidence: ' + key)
            value[key] = item
        return value
    try:
        return json.loads(data, object_pairs_hook=unique_object)
    except (UnicodeDecodeError, ValueError) as error:
        raise RuntimeError('Invalid JSON in XCTest evidence') from error


def absolute_path(value, label):
    require(isinstance(value, str) and '\x00' not in value,
            label + ' is not a path string')
    path = PurePosixPath(value)
    require(path.is_absolute() and '..' not in path.parts,
            label + ' must be an absolute path without parent traversal')
    return str(path)


def read_attachment(attachments, name_prefix, maximum_bytes=MAX_ATTACHMENT_BYTES, *,
                    expected_test_identifier=TEST_IDENTIFIER):
    """Locate exactly one named attachment under the executing XCTest."""
    require(not Path(attachments).is_symlink(), 'Attachment directory is a symbolic link')
    attachments = Path(attachments).resolve()
    manifest_path = attachments / 'manifest.json'
    require(manifest_path.is_file() and not manifest_path.is_symlink(),
            'Missing regular xcresult attachment manifest')
    require(manifest_path.stat().st_size <= 8 * 1024 * 1024, 'Oversized attachment manifest')
    manifest_bytes = manifest_path.read_bytes()
    manifest = parse_json(manifest_bytes)
    require(isinstance(manifest, list), 'Unexpected xcresult attachment manifest')
    candidates = []
    for group in manifest:
        require(isinstance(group, dict), 'Invalid xcresult test group')
        entries = group.get('attachments', [])
        require(isinstance(entries, list), 'Invalid xcresult attachment list')
        for entry in entries:
            require(isinstance(entry, dict), 'Invalid xcresult attachment entry')
            # xcresulttool appends an occurrence number and UUID to the name.
            # The original archive identity and test group remain independent checks.
            name = entry.get('suggestedHumanReadableName')
            generated = (isinstance(name, str) and re.fullmatch(
                re.escape(name_prefix)
                + r'_[0-9]+_[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\.json',
                name) is not None)
            if name in (name_prefix, name_prefix + '.json') or generated:
                candidates.append((group, entry))
    require(len(candidates) == 1, 'Expected exactly one student evidence attachment')
    group, entry = candidates[0]
    require(group.get('testIdentifier') == expected_test_identifier,
            'Student evidence belongs to a different XCTest')
    exported_name = entry.get('exportedFileName')
    require(isinstance(exported_name, str) and exported_name not in ('', '.', '..')
            and '/' not in exported_name and '\\' not in exported_name
            and '\x00' not in exported_name,
            'Invalid exported attachment filename')
    attachment_path = attachments / exported_name
    require(attachment_path.is_file() and not attachment_path.is_symlink(),
            'Missing regular exported evidence attachment')
    require(0 < attachment_path.stat().st_size <= maximum_bytes,
            'Evidence attachment exceeds its bounded transport size')
    return manifest_bytes, exported_name, attachment_path.read_bytes()


def read_exported_evidence(attachments, expected_app=None):
    """Read the original Build 65 archive that also transported document bytes."""
    manifest_bytes, exported_name, attachment_bytes = read_attachment(attachments, ATTACHMENT_NAME)
    archive = parse_json(attachment_bytes)
    require(isinstance(archive, dict) and archive.get('schemaVersion') == 1
            and archive.get('kind') == 'axiom-native-ui-evidence'
            and archive.get('testIdentifier') == TEST_IDENTIFIER,
            'Unexpected student evidence archive identity')
    original_directory = absolute_path(archive.get('evidenceDirectory'),
                                       'Original XCTest evidence directory')
    entries = archive.get('files')
    require(isinstance(entries, list) and 0 < len(entries) <= len(ALLOWED_FILES),
            'The evidence archive has no bounded file list')
    files = {}
    file_records = []
    total = 0
    for item in entries:
        require(isinstance(item, dict), 'Invalid archived file record')
        name = item.get('path')
        require(isinstance(name, str) and name in ALLOWED_FILES,
                'Unexpected evidence file path: ' + str(name))
        require(name not in files, 'Duplicate evidence file path: ' + name)
        size = item.get('bytes')
        require(type(size) is int and 0 <= size <= MAX_FILE_BYTES,
                'Invalid evidence byte count for ' + name)
        encoded = item.get('base64')
        require(isinstance(encoded, str) and len(encoded) <= ((MAX_FILE_BYTES + 2) // 3) * 4,
                'Invalid bounded base64 payload for ' + name)
        try:
            data = base64.b64decode(encoded, validate=True)
        except (ValueError, UnicodeEncodeError) as error:
            raise RuntimeError('Invalid base64 evidence payload for ' + name) from error
        require(len(data) == size and item.get('sha256') == sha256(data),
                'Archived evidence bytes or SHA256 differ for ' + name)
        total += size
        require(total <= MAX_TOTAL_BYTES, 'Combined evidence exceeds its byte limit')
        files[name] = data
        file_records.append({'path': name, 'bytes': size, 'sha256': sha256(data)})
    require('UIResults.json' in files, 'No original UI receipt in XCTest evidence')
    ui = parse_json(files['UIResults.json'])
    require(isinstance(ui, dict) and ui.get('schemaVersion') == 1
            and ui.get('test') == TEST_NAME
            and ui.get('status') in ('running', 'failed', 'passed')
            and type(ui.get('nativeUIExecuted')) is bool,
            'Invalid original student UI receipt')
    original_document = absolute_path(ui.get('documentPath'), 'Original UI document')
    require(original_document == original_directory + '/' + DOCUMENT_PATH,
            'UI document path is not inside its original evidence directory')
    app_path = absolute_path(ui.get('appPath'), 'Original UI application')
    if expected_app is not None:
        require(app_path == absolute_path(str(expected_app), 'Expected UI application'),
                'XCTest receipt identifies a different packaged application')
    document = files.get(DOCUMENT_PATH)
    if document is not None:
        for key in ('savedDocumentSHA256', 'reopenedDocumentSHA256'):
            if key in ui:
                require(ui[key] == sha256(document),
                        'Archived UI document differs from ' + key)
    if ui['status'] == 'passed':
        require(ui['nativeUIExecuted'] is True and document is not None
                and ui.get('savedDocumentSHA256') == sha256(document)
                and ui.get('reopenedDocumentSHA256') == sha256(document),
                'A passed UI receipt must bind both saved and reopened bytes')
    for key in ('beforeSaveCanvas', 'afterReopenCanvas'):
        if key in ui:
            canvas = ui[key]
            require(isinstance(canvas, dict) and canvas.get('png') in files
                    and canvas['png'].endswith('.png')
                    and sha256(files[canvas['png']]) == canvas.get('pngSHA256'),
                    'Archived Canvas bytes differ from ' + key)
    record = {
        'schemaVersion': 1, 'transport': 'XCTAttachment',
        'transportValidated': True, 'nativeUIStatus': ui['status'],
        'scope': 'Byte-preserved XCTest evidence export only; this is not a native UI acceptance result.',
        'testIdentifier': TEST_IDENTIFIER,
        'manifest': 'Attachments/manifest.json', 'manifestSHA256': sha256(manifest_bytes),
        'attachment': 'Attachments/' + exported_name,
        'attachmentSHA256': sha256(attachment_bytes),
        'originalEvidenceDirectory': original_directory,
        'originalDocumentPath': original_document,
        'uiReceiptSHA256': sha256(files['UIResults.json']),
        'files': sorted(file_records, key=lambda item: item['path']),
    }
    return files, ui, record


def extract_exported_evidence(attachments, output, expected_app=None):
    """Materialize exact attachment bytes, after checking every destination."""
    files, _, record = read_exported_evidence(attachments, expected_app)
    output = Path(output).resolve()
    require(output.is_dir(), 'The native runner must create its evidence output directory')
    destinations = {}
    for name in files:
        destination = output / name
        require(not destination.exists() and not destination.is_symlink(),
                'Refusing to replace existing evidence: ' + name)
        require(destination.parent.resolve().is_relative_to(output),
                'Evidence output parent escapes the runner directory')
        destinations[name] = destination
    metadata_path = output / 'UIEvidenceTransport.json'
    require(not metadata_path.exists() and not metadata_path.is_symlink(),
            'Refusing to replace existing transport evidence')
    for name, destination in destinations.items():
        destination.parent.mkdir(parents=True, exist_ok=True)
        with destination.open('xb') as stream:
            stream.write(files[name])
    with metadata_path.open('x') as stream:
        json.dump(record, stream, ensure_ascii=False, indent=2)
        stream.write('\n')
    return record


def verify_ui_document_binding(document_path, ui_path, ui):
    """Bind either the original UI file or its exact xcresult-exported copy."""
    document_path, ui_path = Path(document_path).resolve(), Path(ui_path).resolve()
    original = absolute_path(ui.get('documentPath'), 'Original UI document')
    if Path(original).resolve() == document_path:
        return {'mode': 'original-ui-save-path', 'originalDocumentPath': original}
    require(document_path == ui_path.parent / DOCUMENT_PATH,
            'Exported UI document is not beside its exported receipt')
    files, archived_ui, record = read_exported_evidence(
        ui_path.parent / 'Attachments', expected_app=ui.get('appPath'))
    require(archived_ui == ui and files['UIResults.json'] == ui_path.read_bytes(),
            'UI receipt differs from its original XCTest attachment bytes')
    require(DOCUMENT_PATH in files and files[DOCUMENT_PATH] == document_path.read_bytes(),
            'Document differs from the UI-created bytes in its XCTest attachment')
    return {'mode': 'xcresult-exported-ui-file',
            'originalDocumentPath': record['originalDocumentPath'],
            'manifestSHA256': record['manifestSHA256'],
            'attachmentSHA256': record['attachmentSHA256'],
            'uiReceiptSHA256': record['uiReceiptSHA256'],
            'documentSHA256': sha256(files[DOCUMENT_PATH]),
            'productDocumentCreatedByExporter': False}
