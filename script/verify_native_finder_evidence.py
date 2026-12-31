#!/usr/bin/env python3
"""Validate independently exported Finder UI evidence; never create a workspace."""
import base64
import hashlib
import math
import os
import re
from pathlib import Path
import stat
from urllib.parse import urlsplit, unquote

from extract_native_student_evidence import (
    MAX_FILE_BYTES, MAX_TOTAL_BYTES, parse_json, read_attachment, require,
)
from student_attachments import read_envelope as read_student_envelope
from test_student_workflow import EXPRESSIONS
from verify_native_student_document import check_document, digest

TEST_NAME = 'testRevealUIWrittenDocumentAndReopenFromFinder'
TEST_IDENTIFIER = 'FinderWorkflowUITests/' + TEST_NAME + '()'
FORMAT = 'io.github.airanluo-dot.Axiom.finder-evidence'
REQUIRED_STEMS = (
    '00-unsaved-menu', '01-setup-open-panel', '02-saved-reveal-menu',
    '03-finder-selection', '04-before-double-click',
    '05-reopened-axiom', '06-revealed-after-reopen',
)
ALLOWED_FILES = {'FinderUIResults.json'} | {
    name + suffix for name in REQUIRED_STEMS + ('98-after-double-click-finder', '99-final-app-state',)
    for suffix in ('.png', '-accessibility.txt')
}
COMPLETED_STEPS = [
    'unsaved-menu-control', 'setup-open-existing-ui-file', 'reveal-to-finder',
    'close-axiom-window', 'finder-double-click', 'read-opened-sources-and-intersections',
    'reveal-opened-document-again', 'preserve-original-file',
]
INTERSECTIONS = sorted(['交点，横坐标 -2，纵坐标 0，已证明', '交点，横坐标 4，纵坐标 6，已证明'])
TITLES = ['学生抛物线', '学生直线']
STUDENT_TEST = 'StudentWorkflowUITests/testTypedCurvesIntersectionsSaveAndReopen()'
STATISTICAL_TEST = 'StudentWorkflowUITests/testTypedStatisticalPlotsSaveAndReopen()'


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def regular_bytes(path, maximum=MAX_FILE_BYTES):
    path = Path(path)
    descriptor = os.open(path, os.O_RDONLY | os.O_NONBLOCK | os.O_NOFOLLOW)
    try:
        before = os.fstat(descriptor)
        require(stat.S_ISREG(before.st_mode) and 0 < before.st_size <= maximum,
                'Expected a bounded regular input file: ' + str(path))
        with os.fdopen(descriptor, 'rb', closefd=False) as stream:
            data = stream.read(maximum + 1)
        after = os.fstat(descriptor)
    finally:
        os.close(descriptor)
    current = path.lstat()
    require(stat.S_ISREG(current.st_mode) and
            (before.st_dev, before.st_ino, before.st_size, before.st_mtime_ns) ==
            (after.st_dev, after.st_ino, after.st_size, after.st_mtime_ns) ==
            (current.st_dev, current.st_ino, current.st_size, current.st_mtime_ns) and
            len(data) == before.st_size,
            'Input identity or bytes changed during the read')
    return data, before


def file_snapshot(path):
    path = Path(path).absolute()
    data, metadata = regular_bytes(path)
    document = parse_json(data)
    check_document(document)
    require(isinstance(document.get('id'), str) and isinstance(document.get('revision'), str),
            'The student document has no identity')
    return {
        'path': str(path), 'resolvedPath': str(path.resolve()),
        'device': str(metadata.st_dev), 'inode': str(metadata.st_ino),
        'bytes': len(data), 'sha256': sha256(data),
        'documentID': document['id'], 'revision': document['revision'],
    }


def require_original_student_case_passed(summary):
    require(isinstance(summary, dict) and summary.get('totalTestCount') == 2 and
            summary.get('skippedTests') == 0 and summary.get('expectedFailures') == 0,
            'The source student run must have executed both original tests without skips')
    passed, failed = summary.get('passedTests'), summary.get('failedTests')
    require(type(passed) is int and type(failed) is int and passed >= 1 and passed + failed == 2,
            'The original student case was not a completed pass')
    failures = summary.get('testFailures')
    require(isinstance(failures, list), 'Missing original native failure records')
    identifiers = {item.get('testIdentifierString') for item in failures if isinstance(item, dict)}
    require(len(failures) == sum(isinstance(item, dict) for item in failures) and
            ((failed == 0 and not failures) or
             (failed == 1 and identifiers == {STATISTICAL_TEST})),
            'The original student method failed, or its failure identity is unknown')


def validate_student_provenance(ui, native, readback, snapshot, ledger, app, current_source, binary_hashes):
    """Check original records independently from the read-only filesystem layer."""
    app = Path(app)
    require(ui.get('schemaVersion') == 2 and ui.get('test') ==
            'testTypedCurvesIntersectionsSaveAndReopen' and
            ui.get('status') == 'passed' and ui.get('nativeUIExecuted') is True and
            ui.get('appPath') == str(app) and ui.get('documentPath') == snapshot['path'],
            'The Finder input was not saved by the original completed student UI flow')
    require_original_student_case_passed(native.get('xcresultSummary'))
    require(native.get('appPath') == str(app) and native.get('attachmentLedger') == ledger,
            'The original native run does not bind this app and attachment')
    for receipt in (native, readback):
        require(all(receipt.get(key) == current_source.get(key)
                    for key in ('sourceCommit', 'sourceFingerprint')) and
                bool(current_source.get('sourceCommit')) and bool(current_source.get('sourceFingerprint')),
                'The student input belongs to another source revision')
    require(ui.get('savedDocumentSHA256') == snapshot['sha256'] and
            ui.get('reopenedDocumentSHA256') == snapshot['sha256'] and
            readback.get('passed') is True and readback.get('documentPath') == snapshot['path'] and
            readback.get('documentSHA256Before') == snapshot['sha256'] and
            readback.get('documentSHA256After') == snapshot['sha256'],
            'The original UI save/reopen/helper byte binding failed')
    require(native.get('binarySHA256') == binary_hashes,
            'The packaged app or helpers differ from the actual student run')


def validate_existing_student_input(student_output, app, current_source):
    """Read genuine prior attachments and helper results without changing them."""
    student_output, app = Path(student_output).resolve(), Path(app).resolve()
    require(student_output.is_dir(), 'The original student output directory is missing')
    document = student_output / 'Documents/StudentWorkflow.axiom'
    ui_bytes, _ = regular_bytes(student_output / 'UIResults.json')
    native_bytes, _ = regular_bytes(student_output / 'NativeStudentUIResults.json')
    readback_bytes, _ = regular_bytes(student_output / 'ReadbackResults.json')
    ui, native, readback = map(parse_json, (ui_bytes, native_bytes, readback_bytes))
    original_files, ledger = read_student_envelope(student_output / 'Attachments')
    require(original_files.get('UIResults.json') == ui_bytes,
            'The original UI receipt differs from its genuine XCTest attachment')
    snapshot = file_snapshot(document)
    binaries = {
        'Axiom': app / 'Contents/MacOS/Axiom',
        'axiom': app / 'Contents/Helpers/axiom',
        'axiom-mcp': app / 'Contents/Helpers/axiom-mcp',
    }
    binary_hashes = {name: digest(path) for name, path in binaries.items()}
    validate_student_provenance(ui, native, readback, snapshot, ledger, app, current_source, binary_hashes)
    # Finder captures are confined to the synthetic student Documents folder.
    allowed = {'StudentWorkflow.axiom', 'IndependentWorkspace.axiom', 'DraggedPoint.axiom',
               'StatisticalWorkflow.axiom', 'ConfiguredStatisticalWorkflow.axiom', '.DS_Store'}
    for path in document.parent.iterdir():
        require(path.name in allowed and not path.is_symlink() and path.is_file(),
                'Refusing to expose unrelated directory contents in Finder evidence')
    return {
        'appPath': str(app), 'resolvedAppPath': str(app.resolve()),
        'executablePath': str(app / 'Contents/MacOS/Axiom'),
        'documentPath': str(document), 'fileURL': document.as_uri(), 'file': snapshot,
        'studentReceiptSHA256': sha256(ui_bytes), 'studentOutput': str(student_output),
        'sourceCommit': current_source['sourceCommit'],
        'sourceFingerprint': current_source['sourceFingerprint'],
        'binarySHA256': binary_hashes, 'originalAttachmentLedger': ledger,
        'inputHashes': {'UIResults.json': sha256(ui_bytes),
                        'NativeStudentUIResults.json': sha256(native_bytes),
                        'ReadbackResults.json': sha256(readback_bytes)},
    }

def read_finder_envelope(directory):
    manifest, filename, raw = read_attachment(
        directory, 'AxiomFinderEvidence', expected_test_identifier=TEST_IDENTIFIER)
    packet = parse_json(raw)
    require(isinstance(packet, dict) and packet.get('format') == FORMAT and
            type(packet.get('version')) is int and packet['version'] == 1,
            'Unexpected Finder evidence format')
    entries = packet.get('files')
    require(isinstance(entries, list) and 1 <= len(entries) <= len(ALLOWED_FILES),
            'Unexpected Finder evidence file count')
    files, total = {}, 0
    for item in entries:
        require(isinstance(item, dict) and set(item) == {'name', 'base64', 'sha256'} and
                all(isinstance(value, str) for value in item.values()), 'Malformed Finder evidence entry')
        name = item['name']
        require(name in ALLOWED_FILES and name not in files, 'Unexpected or duplicate Finder evidence path')
        require(len(item['base64']) <= ((MAX_FILE_BYTES + 2) // 3) * 4, 'Oversized Finder file encoding')
        try:
            data = base64.b64decode(item['base64'], validate=True)
        except (ValueError, UnicodeEncodeError) as error:
            raise RuntimeError('Invalid Finder evidence base64') from error
        total += len(data)
        require(data and len(data) <= MAX_FILE_BYTES and total <= MAX_TOTAL_BYTES and
                sha256(data) == item['sha256'], 'Finder evidence length or SHA256 mismatch')
        if name.endswith('.png'):
            require(data.startswith(b'\x89PNG\r\n\x1a\n'), 'Invalid Finder PNG transport signature')
        elif name.endswith('.txt'):
            data.decode('utf-8')
        else:
            receipt = parse_json(data)
            require(isinstance(receipt, dict) and receipt.get('test') == TEST_NAME and
                    receipt.get('status') in ('running', 'failed', 'passed'),
                    'Unexpected Finder receipt identity')
        files[name] = data
    require('FinderUIResults.json' in files, 'No original Finder UI receipt')
    return files, {
        'manifestSHA256': sha256(manifest), 'filename': filename, 'sha256': sha256(raw),
        'testIdentifier': TEST_IDENTIFIER, 'files': {name: sha256(data) for name, data in files.items()},
    }


def export_finder_evidence(output):
    """Transport diagnostic bytes only, preserving running and failed statuses."""
    output = Path(output)
    files, ledger = read_finder_envelope(output / 'Attachments')
    for name in files:
        require(not os.path.lexists(output / name), 'Existing Finder evidence must not be overwritten')
    for name, data in files.items():
        with (output / name).open('xb') as stream:
            stream.write(data)
    return files, ledger


def nonnegative_number(value):
    return type(value) in (int, float) and math.isfinite(value) and value >= 0



def click_target_identity(target, names):
    require(isinstance(target, dict) and target.get('hittable') is True and
            all(isinstance(target.get(key), str) for key in ('identifier', 'label', 'title')) and
            isinstance(target.get('frame'), list) and len(target['frame']) == 4 and
            all(type(n) in (int, float) and math.isfinite(n) for n in target['frame']) and
            target['frame'][2] > 0 and target['frame'][3] > 0 and
            any(target[key] in names for key in ('label', 'title', 'identifier')),
            'The actual bound Finder target was not a visible matching file element')
    return tuple(target[key] for key in ('identifier', 'label', 'title')) + tuple(target['frame'])

def validate_copied_file_url(selected, expected):
    """Bind the original Copy URI to the native-resolved file, without resolving it in Python.

    Darwin Finder may copy a file-reference URL rather than a path URL. Its
    opaque reference is accepted only with a same-run native path/reference
    round trip and the complete independent file identity and byte snapshot.
    """
    value = selected.get('fileURL')
    require(isinstance(value, str) and selected.get('standardizedFileURL') == expected['fileURL'],
            'Finder returned another standardized file URI')
    parts = urlsplit(value)
    require(parts.scheme == 'file' and parts.netloc == '' and not parts.query and not parts.fragment,
            'Finder URI is not a local file URL')
    encoded = value.encode('utf-8')
    require(type(selected.get('copiedURLStringBytes')) is int and
            selected['copiedURLStringBytes'] == len(encoded) and
            selected.get('copiedURLStringSHA256') == sha256(encoded) and
            selected.get('file') == expected['file'], 'Selected file identity or original bytes differ')
    path_form = value == expected['fileURL'] and unquote(parts.path) == expected['documentPath']
    if path_form and 'nativeURLResolution' not in selected:
        # Preserve the original exact-path receipt contract. Historical failed
        # reference receipts are never upgraded or given invented native fields.
        return
    resolution = selected.get('nativeURLResolution')
    require(isinstance(resolution, dict) and resolution.get('method') == 'CFURLCreateFilePathURL' and
            type(resolution.get('isFileReference')) is bool and
            resolution.get('resolvedFileURL') == expected['fileURL'] and
            resolution.get('file') == expected['file'],
            'The copied URI has no exact native path and file-identity binding')
    if path_form:
        require(resolution['isFileReference'] is False,
                'An exact path URI was misreported as a native file reference')
    else:
        require(re.fullmatch(r'file:///\.file/id=[0-9]+\.[0-9]+', value) is not None and
                resolution['isFileReference'] is True and
                resolution.get('roundTripMethod') == 'CFURLCreateFileReferenceURL' and
                resolution.get('roundTripFileReferenceURL') == value,
                'The copied reference differs from the native reference of the resolved input')


def validate_success(receipt, expected, files):
    """Validate bindings; actual native completion is independently required."""
    require(isinstance(receipt, dict) and type(receipt.get('schemaVersion')) is int and receipt['schemaVersion'] == 1 and
            receipt.get('kind') == 'axiom-native-finder-workflow' and
            receipt.get('test') == TEST_NAME and receipt.get('testIdentifier') == TEST_IDENTIFIER and
            receipt.get('status') == 'passed' and receipt.get('nativeUIExecuted') is True and
            receipt.get('currentStep') == 'complete',
            'The independent Finder UI method did not finish')
    require(receipt.get('appPath') == expected['appPath'] and
            receipt.get('documentPath') == expected['documentPath'] and
            receipt.get('studentReceiptSHA256') == expected['studentReceiptSHA256'] and
            receipt.get('inputOrigin') == 'existing-original-student-ui-save',
            'Finder evidence belongs to another app, file, or original UI receipt')
    for key in ('testWroteDocument', 'testWrotePasteboard', 'defaultAssociationModified'):
        require(receipt.get(key) is False, 'The Finder test must not manufacture input: ' + key)
    require(receipt.get('beforeFile') == expected['file'] and receipt.get('afterFile') == expected['file'],
            'The original file path, identity, revision or bytes differ')
    require(receipt.get('completedSteps') == COMPLETED_STEPS and
            receipt.get('setupOpenMethod') == 'command-o/system-open-panel/setup-only' and
            receipt.get('savedWindowClosed') is True,
            'A setup Open panel cannot replace the Finder double-click workflow')
    for key, enabled in (('unsavedMenu', False), ('savedMenu', True)):
        item = receipt.get(key)
        require(isinstance(item, dict) and item.get('exists') is True and
                item.get('enabled') is enabled and
                (item.get('identifier') == 'workspace.reveal-in-finder' or
                 item.get('label') == '在 Finder 中显示' or item.get('title') == '在 Finder 中显示'),
                'Missing original saved/unsaved native menu state')
    for key in ('initialApp', 'reopenedApp'):
        app = receipt.get(key)
        require(isinstance(app, dict) and app.get('bundleIdentifier') == 'io.github.airanluo-dot.Axiom' and
                app.get('bundlePath') == expected['appPath'] and
                app.get('resolvedBundlePath') == expected['resolvedAppPath'] and
                app.get('executablePath') == expected['executablePath'] and
                app.get('frontmost') is True and type(app.get('processID')) is int and app['processID'] > 0,
                'The actual foreground Axiom installation was not identified')
    actions = receipt.get('actions')
    expected_actions = [('reveal-to-finder', 'native-file-menu'), ('close-axiom-window', 'command-w'),
                        ('finder-double-click', 'doubleClick'), ('reveal-opened-document-again', 'native-file-menu')]
    require(isinstance(actions, list) and len(actions) == len(expected_actions),
            'Missing actual Finder event sequence')
    times = []
    for action, (stage, method) in zip(actions, expected_actions):
        require(isinstance(action, dict) and action.get('stage') == stage and action.get('method') == method and
                nonnegative_number(action.get('issuedUptime')), 'Wrong or untimed Finder event')
        times.append(action['issuedUptime'])
    require(times == sorted(times), 'Finder events are out of order')
    click = receipt.get('doubleClick')
    require(isinstance(click, dict) and click.get('method') == 'doubleClick' and
            click.get('finderForeground') is True and nonnegative_number(click.get('issuedUptime')),
            'No actual Finder double-click observation')
    names = {Path(expected['documentPath']).name, Path(expected['documentPath']).stem}
    target_identity = click_target_identity(click.get('target'), names)
    selections = receipt.get('selections')
    stages = ['revealed', 'before-double-click', 'reopened-document']
    require(isinstance(selections, list) and len(selections) == 3, 'All three independent file selections are required')
    for selected, stage in zip(selections, stages):
        require(isinstance(selected, dict) and selected.get('stage') == stage and
                selected.get('method') == 'finder-command-c-public.file-url' and
                selected.get('finderForeground') is True and selected.get('testWrotePasteboard') is False,
                'Finder did not supply this selection through its real Copy command')
        before, after = selected.get('pasteboardChangeCountBefore'), selected.get('pasteboardChangeCountAfter')
        require(type(before) is int and type(after) is int and before >= 0 and after > before and
                type(selected.get('itemCount')) is int and selected['itemCount'] == 1 and
                type(selected.get('fileURLCount')) is int and selected['fileURLCount'] == 1 and
                isinstance(selected.get('pasteboardTypes'), list) and
                'public.file-url' in selected['pasteboardTypes'], 'Stale, ambiguous or non-file Finder pasteboard')
        validate_copied_file_url(selected, expected)
        require(nonnegative_number(selected.get('copyIssuedUptime')) and
                nonnegative_number(selected.get('observedUptime')) and
                selected['observedUptime'] >= selected['copyIssuedUptime'], 'Untimed Finder selection')
        require(selected.get('selectionMethod') == 'singleClick-on-bound-finder-target' and
                nonnegative_number(selected.get('selectionIssuedUptime')) and
                nonnegative_number(selected.get('selectionCompletedUptime')) and
                selected['selectionIssuedUptime'] <= selected['selectionCompletedUptime'] <= selected['copyIssuedUptime'],
                'Finder Copy must follow the actual selection of this candidate')
        before_target = click_target_identity(selected.get('selectionTargetBefore'), names)
        confirmed_target = click_target_identity(selected.get('selectionTarget'), names)
        require(before_target == confirmed_target, 'The candidate changed during actual Finder Copy')
        if stage == 'before-double-click':
            require(confirmed_target == target_identity,
                    'A verified selection cannot authorize a different double-click target')
    require(times[0] <= selections[0]['selectionIssuedUptime'] <= selections[0]['observedUptime'] <= times[1] and
            times[1] <= selections[1]['selectionIssuedUptime'] <= selections[1]['observedUptime'] <= click['issuedUptime'] <= times[2] and
            times[2] <= times[3] <= selections[2]['selectionIssuedUptime'],
            'Selection evidence is not bound to the real reveal/close/double-click order')
    require(receipt.get('observedSources') == [{'title': title, 'source': source}
            for title, source in zip(TITLES, EXPRESSIONS)] and
            receipt.get('intersectionLabels') == INTERSECTIONS and
            receipt.get('canvasLabel') == '二维数学图像，2 个图形分量',
            'The actual Finder-reopened sources, intersections or graph components differ')
    for stem in REQUIRED_STEMS:
        require(stem + '.png' in files and stem + '-accessibility.txt' in files,
                'Missing original Finder screenshot or accessibility attachment: ' + stem)
    require(receipt.get('physicalMacAcceptance') == 'pending' and
            receipt.get('fullVisualReview') == 'pending',
            'Automated Finder diagnostics cannot grant physical or full visual acceptance')
    return {'bindingValidated': True, 'testIdentifier': TEST_IDENTIFIER,
            'nativeCaseCompletionRequiredSeparately': True, 'physicalMacAcceptance': 'pending'}


def check_native_summary(summary):
    expected = {'totalTestCount': 1, 'passedTests': 1, 'failedTests': 0, 'skippedTests': 0, 'expectedFailures': 0}
    require(isinstance(summary, dict) and all(type(summary.get(key)) is int and summary[key] == value
                                            for key, value in expected.items()) and
            summary.get('testFailures') == [], 'The independent native Finder case did not pass without skips')
    return expected
