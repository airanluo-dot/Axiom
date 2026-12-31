#!/usr/bin/env python3
"""Read a UI-saved student workspace through actual CLI and MCP processes.

This verifier never creates or edits a workspace. The only permitted product
operations are document.open, analyze, plot2d and plot.interaction. Without a genuine matching
UIResults.json this is solely a shared readback check, not native UI evidence.
"""
import argparse
import base64
import copy
from datetime import datetime, timezone
from fractions import Fraction
import hashlib
import json
import math
from pathlib import Path
import platform
import struct
import subprocess
import sys
import time

from test_student_workflow import EXPRESSIONS, check_intersections
from extract_native_student_evidence import TEST_NAME, parse_json, verify_ui_document_binding

ROOT = Path(__file__).resolve().parents[1]
BOUNDS = {'xMin': -10, 'xMax': 10, 'yMin': -10, 'yMax': 10}
READ_ONLY_OPERATIONS = frozenset(('document.open', 'analyze', 'plot2d', 'plot.interaction'))
SAMPLING_DISCLAIMER = 'Finite adaptive samples cannot prove continuity or resolve all narrow features.'


def digest(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def source_metadata(source_root):
    def git(*arguments):
        return subprocess.check_output(['git', '-c', 'safe.directory='+str(source_root), *arguments],
                                       cwd=source_root, text=True).strip()
    return {'sourceRoot': str(source_root), 'sourceCommit': git('rev-parse', 'HEAD'),
            'sourceWorktreeChanges': git('status', '--porcelain').splitlines(),
            'sourceFingerprint': subprocess.check_output(
                [sys.executable, str(source_root/'script/release_gate.py'), '--fingerprint'],
                cwd=source_root, text=True).strip()}


def check_document(document):
    require(document.get('schemaVersion') == 1 and document.get('mode') == 'learning',
            'The UI-saved workspace schema or learning mode differs')
    blocks = document.get('blocks', [])
    require(len(blocks) == 2 and [block.get('source') for block in blocks] == EXPRESSIONS,
            'UI-saved Unicode sources/order differ from the typed workflow')
    require([block.get('title') for block in blocks] == ['学生抛物线', '学生直线'],
            'The two titles entered through the UI did not persist')
    require(all(block.get('kind') == 'plot2D' and block.get('enabled') is True for block in blocks),
            'The UI did not save two enabled graph blocks')
    require(len({block.get('id') for block in blocks}) == 2, 'Distinct UI blocks lost their identities')
    require({key: document.get('settings', {}).get(key) for key in BOUNDS} == BOUNDS,
            'Saved viewport differs from the Canvas pixel-reference viewport')
    require([block.get('style', {}).get('color') for block in blocks] == ['#0A84FF', '#FF9500'],
            'The two curve colors differ from the per-curve Canvas references')
    require(all(block.get('style', {}).get('lineWidth') == 2 and
                block.get('style', {}).get('opacity') == 1 and
                not block.get('style', {}).get('colorExpression') for block in blocks),
            'Saved stroke settings differ from the actual Canvas pixel-reference settings')


def check_curve(result, index):
    require(result.get('kind') == 'curve' and result.get('bounds') == BOUNDS,
            'Readback did not return the original default-viewport curve')
    curve = result.get('curve', {})
    segments = curve.get('segments', [])
    points = [point for segment in segments for point in segment]
    require(len(points) >= 17 and curve.get('evaluationCount', 0) > 0,
            'Readback returned no substantial sampled curve')
    require(not result.get('warnings') and curve.get('warnings') == [SAMPLING_DISCLAIMER],
            'The student curve reported an unexpected diagnostic (the fixed sampling limitation remains required)')
    for point in points:
        x, y = point.get('x'), point.get('y')
        require(type(x) in (int, float) and type(y) in (int, float) and math.isfinite(x) and math.isfinite(y),
                'A returned graph sample is not finite')
        require(BOUNDS['xMin'] <= x <= BOUNDS['xMax'], 'Graph sample is outside the saved x viewport')
        exact_x = Fraction.from_float(float(x))
        expected = (exact_x*exact_x-4)/2 if index == 0 else exact_x+2
        require(Fraction.from_float(float(y)) == expected,
                'A graph sample differs from independent exact substitution')
    require(min(point['x'] for point in points) == BOUNDS['xMin'] and
            max(point['x'] for point in points) == BOUNDS['xMax'], 'Curve omitted a saved x endpoint')
    return {'pointCount': len(points), 'segmentCount': len(segments),
            'allReturnedSamplesMatchIndependentEquationExactly': True,
            'preservedSamplingDisclaimer': SAMPLING_DISCLAIMER,
            'geometrySHA256': hashlib.sha256(json.dumps(curve, sort_keys=True, separators=(',', ':')).encode()).hexdigest()}


def check_completed_canvases(ui, directory, before_file):
    """Bind both original PNGs, visible probes and inspector output to the genuine saved file."""
    require(ui.get('nativeUIExecuted') is True and ui.get('savedDocumentSHA256') == before_file and
            ui.get('reopenedDocumentSHA256') == before_file, 'UI receipt does not bind the exact saved/reopened bytes')
    require(ui['expressions'] == EXPRESSIONS and ui['currentStep'] == 'complete' and ui['status'] == 'passed',
            'The UI did not complete the original typed student inputs')
    steps = ['new', 'type-two-formulas', 'draw-two-curves', 'show-exact-intersections', 'system-save-panel',
             'close', 'system-open-panel', 'read-both-editors', 'recheck-intersections-and-canvas', 'preserve-file-bytes']
    require(ui.get('schemaVersion') in (1, 2), 'Unknown student receipt schema')
    if ui['schemaVersion'] == 2:
        steps += ['independent-window', 'insert-undo-redo', 'save-second-document', 'preserve-original-window-and-file']
    require(ui['completedSteps'] == steps, 'Missing or reordered native student steps')
    labels = ['交点，横坐标 -2，纵坐标 0，已证明', '交点，横坐标 4，纵坐标 6，已证明']
    require(ui['intersectionLabelsBeforeSave'] == ui['intersectionLabelsAfterReopen'] == labels,
            'The two proved UI intersection labels changed')
    images = []
    captures = [(ui['beforeSaveCanvas'], '02-canvas-before-save.png'),
                (ui['afterReopenCanvas'], '06-canvas-after-reopen.png')]
    if ui['schemaVersion'] == 2:
        window = ui['independentWindow']
        require(window['originalIntersectionLabelsAfter'] == labels, 'The original inspector changed after a second window')
        captures.append((window['originalCanvasAfter'], '08-original-after-independent-window.png'))
    for canvas, name in captures:
        path = directory / name
        require(canvas['png'] == name and path.is_file() and not path.is_symlink()
                and digest(path) == canvas['pngSHA256'], 'Retained Canvas PNG differs from UI receipt')
        header = path.read_bytes()[:24]
        require(header[:16] == b'\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR', 'Missing PNG dimensions')
        width, height = struct.unpack('>II', header[16:24])
        require(width == canvas['pixelWidth'] and height == canvas['pixelHeight'],
                'PNG dimensions disagree with the captured canvas')
        x, y, w, h = canvas['canvasFrame']
        dx, dy, dw, dh = canvas['diagnosticFrame']
        require(w >= 180 and h >= 350 and dw > 0 and dh > 0 and y+h <= dy,
                'The visible Canvas is too small or covered by diagnostics')
        require(canvas['viewport'] == [-10, 10, -10, 10], 'Unexpected mathematical viewport')
        require(canvas['diagnostics'] == sorted(name + '：' + SAMPLING_DISCLAIMER for name in ('学生抛物线', '学生直线')),
                'The sampling limitations must remain visible for both original functions')
        images.append({'name': name, 'width': width, 'height': height, 'sha256': canvas['pngSHA256']})
        probes = canvas.get('probes', [])
        required = [('parabola', x, (x*x-4)/2) for x in [-3.5, -3, -1.5, -0.5, 0.5, 1.5, 2.5, 3.5]]
        required += [('line', x, x+2) for x in [-4, -3, 0.5, 2, 4.5, 6, 7]]
        required += [('background-control', x, y) for x, y in [(-8, 8), (-6, 6), (7, 3), (6, 0)]]
        require([(p['curve'], p['x'], p['y']) for p in probes] == required,
                'The Canvas probes must cover all coordinates on each original curve and background')
        for probe in probes:
            require(probe['expectedBlueStroke'] is probe['observedBlueStroke'] is (probe['curve'] == 'parabola')
                    and probe['expectedOrangeStroke'] is probe['observedOrangeStroke'] is (probe['curve'] == 'line'),
                    'The two independent Canvas color observations disagree with the selected curve')
    require(len({(image['width'], image['height']) for image in images}) == 1,
            'The saved and reopened canvas dimensions differ')
    require(ui['canvasPNGHashesEqual'] is (images[0]['sha256'] == images[1]['sha256']),
            'The reported image equality does not match the actual files')
    return images


def check_independent_window(ui, original, directory, before_file):
    window = ui['independentWindow']
    require(ui['studentFlowStatus'] == window['status'] == 'passed', 'Incomplete independent window')
    require(window['simultaneousDocumentWindows'] == 2 and window['originalTitle'] and window['independentTitle']
            and window['originalTitle'] != window['independentTitle'], 'Distinct document windows were not retained')
    require(window['computedSource'] == '2+3' and window['computedResult'] == '5'
            and window['sidebarCounts'] == [1, 2, 1, 2], 'Missing independent evaluation or edit history')
    require(window['newWindowCommand'] == 'command-n' and window['undoCommand'] == 'command-z'
            and window['redoCommand'] == 'command-shift-z', 'Missing native keyboard commands')
    require(window['originalDocumentSHA256After'] == before_file, 'Independent edits affected the original file')
    second = directory / 'IndependentWorkspace.axiom'
    require(str(second) == window['documentPath'] and second.is_file() and not second.is_symlink()
            and digest(second) == window['documentSHA256'], 'The second UI-saved file is missing or changed')
    data = json.loads(second.read_text())
    require(data['id'] != original['id'] and data['revision'] != original['revision'],
            'Two workspaces share an identity or revision')
    blocks = data['blocks']
    require([(b['kind'], b['source'], b['enabled']) for b in blocks] ==
            [('expression', '2+3', True), ('expression', '', True)], 'Saved independent block data changed')
    ids = {b['id'] for b in blocks}
    require(len(ids) == 2 and ids.isdisjoint(b['id'] for b in original['blocks'])
            and window['separateDocumentAndBlockIDs'] is True, 'Saved block identities overlap')
    return second, data, window['documentSHA256']



def check_point_interaction(ui, original, directory, before_file):
    """Check fixed UI commands, exact native file bytes and screen input bounds."""
    point = ui['pointInteraction']
    require(point['status'] == 'passed' and point['input'] == '(1,2)' and point['title'] == '交互点',
            'The point workflow did not use the original native input')
    require(point['commands'] == ['mouse-hover', 'mouse-drag', 'right-arrow-trace', 'option-right-arrow',
            'command-z', 'command-z', 'command-shift-z', 'command-shift-z',
            'system-save-panel', 'system-open-panel'], 'Missing native point interaction commands')
    require(point['viewport'] == [-10, 10, -10, 10] and point['mouseTarget'] == [3, 4],
            'The independent screen-coordinate target changed')
    frame = point['canvasFrame']
    require(len(frame) == 4 and all(type(x) in (int, float) and math.isfinite(x) for x in frame)
            and frame[2] >= 180 and frame[3] >= 180, 'Invalid actual point canvas frame')
    tolerance = [20/frame[2] + .00002, 20/frame[3] + .00002]
    require(point['screenPointTolerance'] == tolerance, 'Point drag input tolerance differs from one screen point')
    positions = {}
    for name in ('afterMouseDrag', 'afterKeyboardMove', 'afterUndo', 'afterRedo', 'afterReopen'):
        value = point[name]
        require(isinstance(value, list) and len(value) == 2 and all(
            type(x) in (int, float) and math.isfinite(x) for x in value), 'Invalid traced coordinates: '+name)
        positions[name] = value
    dragged, moved = positions['afterMouseDrag'], positions['afterKeyboardMove']
    require(all(abs(dragged[i] - [3,4][i]) <= tolerance[i] for i in range(2)),
            'Native drag did not reach the independent screen-coordinate destination')
    require(abs(moved[0] - dragged[0] - .2) <= .00004 and abs(moved[1] - dragged[1]) <= .00004,
            'Native keyboard movement did not apply one percent of the viewport')
    require(positions['afterUndo'] == [1,2] and positions['afterRedo'] == positions['afterReopen'] == moved,
            'Native Undo, Redo or reopen changed the point')
    sources = point['sources']
    require(sources['initial'] == '(1,2)' and sources['dragged'] != sources['initial']
            and sources['nudged'] not in (sources['initial'], sources['dragged']),
            'Point gestures did not independently edit the source')
    path = directory/'DraggedPoint.axiom'
    checksum = point['documentSHA256']
    require(str(path) == point['documentPath'] and path.is_file() and not path.is_symlink()
            and digest(path) == checksum == point['reopenedDocumentSHA256'],
            'The native point file is missing or changed')
    data = json.loads(path.read_text())
    blocks = data['blocks']
    require(data['id'] != original['id'] and len(blocks) == 1
            and blocks[0]['id'] not in {b['id'] for b in original['blocks']},
            'The point document reused the original document or graph identity')
    require(blocks[0]['kind'] == 'plot2D' and blocks[0]['source'] == sources['nudged']
            and blocks[0]['title'] == '交互点' and blocks[0]['enabled'] is True,
            'Native point source, role or enablement did not survive saving')
    require({k:data['settings'][k] for k in BOUNDS} == BOUNDS,
            'The drag panned the saved viewport instead of changing the point')
    require(point['originalDocumentSHA256After'] == before_file, 'Point gestures changed the original document')
    return path, data, checksum, moved



def check_point_copy(ui, directory):
    """Bind actual user text selection and Cmd-C to its retained XCTest step."""
    point = ui.get('pointInteraction')
    binding = point.get('coordinateCopy') if isinstance(point, dict) else None
    require(isinstance(binding, dict) and binding.get('status') == 'passed'
            and binding.get('evidence') == 'PointCoordinateCopy.json', 'Missing the actual coordinate-copy step')
    path = directory / binding['evidence']
    require(path.is_file() and not path.is_symlink() and digest(path) == binding.get('evidenceSHA256'),
            'Coordinate-copy receipt is not the original XCTest attachment')
    record = parse_json(path.read_bytes())
    require(isinstance(record, dict) and type(record.get('schemaVersion')) is int and record['schemaVersion'] == 1
            and record.get('kind') == 'axiom-native-point-coordinate-copy' and record.get('test') == TEST_NAME
            and record.get('nativeUIExecuted') is True and record.get('status') == 'passed',
            'The real coordinate-copy action did not pass')
    require(record.get('fieldIdentifier') == 'workspace.analysis.point'
            and record.get('fieldLabel') == '平面点，x 等于 1，y 等于 2'
            and record.get('fieldValue') == '(1, 2)' and record.get('copiedText') == '(1, 2)',
            'Actual copied text differs from the visible original point coordinates')
    raw = record['copiedText'].encode('utf-8')
    require(type(record.get('copiedBytes')) is int and record['copiedBytes'] == len(raw)
            and record.get('copiedSHA256') == hashlib.sha256(raw).hexdigest(),
            'Actual clipboard bytes differ from the copy evidence')
    require(record.get('testWrotePasteboard') is False
            and record.get('selectionMethod') == 'mouse-drag-across-visible-textfield'
            and record.get('copyCommand') == 'command-c',
            'Coordinate copying did not use only actual user selection and Cmd-C')
    before, after = record.get('pasteboardChangeCountBefore'), record.get('pasteboardChangeCountAfter')
    require(type(before) is int and type(after) is int and 0 <= before < after,
            'Cmd-C did not change the actual native pasteboard')
    frame = record.get('fieldFrame')
    require(isinstance(frame, list) and len(frame) == 4
            and all(type(v) in (int, float) and math.isfinite(v) for v in frame)
            and frame[2] > 20 and frame[3] > 8,
            'The real coordinate field has no selectable frame')
    require(record.get('selectionStartOffset') == [1, frame[3]/2]
            and record.get('selectionEndOffset') == [frame[2]-1, frame[3]/2],
            'The actual mouse selection did not span the visible coordinate field')
    issued, observed = record.get('copyIssuedUptime'), record.get('observedUptime')
    require(type(issued) in (int, float) and type(observed) in (int, float)
            and math.isfinite(issued) and math.isfinite(observed) and 0 <= issued <= observed,
            'Coordinate-copy evidence lacks actual ordered timestamps')
    require(record.get('selectionCapture') == '09-point-coordinate-selection', 'Missing actual coordinate selection capture')
    for suffix, key in (('.png', 'selectionPNG_SHA256'), ('-accessibility.txt', 'selectionAX_SHA256')):
        capture = directory / (record['selectionCapture'] + suffix)
        require(capture.is_file() and not capture.is_symlink() and capture.stat().st_size > 0
                and digest(capture) == record.get(key), 'The coordinate selection screenshot or AX tree changed')
    return {'status': 'passed', 'evidenceSHA256': digest(path), 'copiedText': record['copiedText'],
            'copiedSHA256': record['copiedSHA256'], 'pasteboardChangeCountBefore': before,
            'pasteboardChangeCountAfter': after, 'testWrotePasteboard': False}

def check_autosave_record(record, expected_path, final_bytes, first_hash, expected_source):
    """Validate retained bytes; never create a workspace from an attachment."""
    require(isinstance(record, dict) and type(record.get('schemaVersion')) is int
            and record['schemaVersion'] == 1 and record.get('kind') == 'axiom-native-autosave'
            and record.get('test') == TEST_NAME and record.get('status') == 'passed',
            'Missing completed native autosave evidence')
    require(record.get('documentPath') == str(expected_path)
            and record.get('currentStep') == 'reopened-without-manual-save'
            and record.get('manualSaveAfterInitial') is False
            and record.get('windowClosedBeforeRestored') is False
            and type(record.get('waitTimeoutSeconds')) is int and record['waitTimeoutSeconds'] == 90,
            'Autosave did not preserve the open-document/no-manual-save contract')
    control = record.get('control')
    require(isinstance(control, dict) and control.get('label') == '启用二维图像'
            and type(control.get('elementType')) is int and control['elementType'] >= 0,
            'Autosave did not operate the actual visible enablement control')
    events, observations = record.get('events'), record.get('observations')
    require(isinstance(events, list) and len(events) == 2 and
            all(isinstance(item, dict) for item in events), 'Missing or extra autosave UI events')
    for event, kind, enabled in zip(events, ('click-enabled-toggle', 'command-z'), (False, True)):
        require(event.get('kind') == kind and event.get('targetEnabled') is enabled,
                'Autosave edit/Undo events differ')
        for key in ('issuedUnixTime', 'issuedUptime'):
            value = event.get(key)
            require(type(value) in (int, float) and math.isfinite(value) and value > 0,
                    'Invalid actual autosave event time')
    require(isinstance(observations, list) and len(observations) == 4 and
            all(isinstance(item, dict) for item in observations),
            'Autosave requires initial, disabled, restored and reopened disk observations')
    contents, hashes, times, normalized = [], [], [], []
    stages = ('initial-save', 'disabled-autosave', 'restored-autosave', 'reopened')
    for item, stage, enabled in zip(observations, stages, (True, False, True, True)):
        require(item.get('stage') == stage and item.get('enabled') is enabled,
                'A native autosave disk state is missing or out of order')
        for key in ('observedUnixTime', 'observedUptime', 'fileModificationUnixTime'):
            value = item.get(key)
            require(type(value) in (int, float) and math.isfinite(value) and value > 0,
                    'Missing or invalid actual file/observation time')
        encoded = item.get('base64')
        require(isinstance(encoded, str) and 0 < len(encoded) <= ((1_048_576 + 2)//3)*4,
                'Missing or oversized raw autosave bytes')
        raw = base64.b64decode(encoded, validate=True)
        require(0 < len(raw) <= 1_048_576 and type(item.get('byteCount')) is int
                and len(raw) == item['byteCount'], 'Autosave byte count differs')
        checksum = hashlib.sha256(raw).hexdigest()
        require(checksum == item.get('sha256'), 'Autosave raw-byte digest differs')
        value = parse_json(raw)
        require(isinstance(value, dict), 'Autosaved document is not an object')
        blocks = value.get('blocks')
        require(isinstance(blocks, list) and len(blocks) == 1 and isinstance(blocks[0], dict)
                and blocks[0].get('enabled') is enabled and blocks[0].get('source') == expected_source
                and blocks[0].get('kind') == 'plot2D' and blocks[0].get('title') == '交互点',
                'Autosave changed the actual point source, role or enablement')
        for key, actual in (('documentID', value.get('id')), ('revision', value.get('revision')),
                            ('blockID', blocks[0].get('id')), ('source', blocks[0].get('source'))):
            require(isinstance(actual, str) and actual and item.get(key) == actual,
                    'Autosave metadata differs from its retained raw bytes: '+key)
        semantic = copy.deepcopy(value)
        del semantic['revision']
        semantic['blocks'][0]['enabled'] = True
        normalized.append(json.dumps(semantic, ensure_ascii=False, sort_keys=True, separators=(',', ':'), allow_nan=False))
        contents.append(raw)
        hashes.append(checksum)
        times.append(item['observedUptime'])
    require(all(value == normalized[0] for value in normalized),
            'Autosave changed another document field, identity, source or viewport')
    require(hashes[0] == first_hash and hashes[0] != hashes[1] and hashes[1] != hashes[2],
            'Enablement edit and native Undo were not separate actual disk changes')
    require(contents[2] == contents[3] == final_bytes,
            'Reopened/final file differs from the actual restored autosave bytes')
    require(times[0] <= events[0]['issuedUptime'] <= times[1] <= events[1]['issuedUptime']
            <= times[2] <= times[3], 'Autosave evidence predates the actual edit or Undo')
    return {'status': 'passed', 'documentPath': str(expected_path),
            'observationSHA256': dict(zip(stages, hashes)),
            'disabledObservedAfterEventSeconds': times[1]-events[0]['issuedUptime'],
            'restoredObservedAfterEventSeconds': times[2]-events[1]['issuedUptime'],
            'finalDocumentSHA256': hashes[3], 'allOtherDocumentFieldsPreserved': True,
            'physicalMacAcceptance': 'pending'}


def check_autosave(ui, directory, point_document):
    point = ui['pointInteraction']
    binding = point.get('autosave')
    require(isinstance(binding, dict) and binding.get('status') == 'passed'
            and binding.get('evidence') == 'AutosaveResults.json', 'Missing autosave evidence binding')
    path = directory/'AutosaveResults.json'
    require(path.is_file() and not path.is_symlink() and 0 < path.stat().st_size <= 8*1_048_576,
            'Missing or oversized autosave evidence attachment')
    raw = path.read_bytes()
    checksum = hashlib.sha256(raw).hexdigest()
    require(binding.get('evidenceSHA256') == checksum, 'Autosave attachment digest differs')
    point_path, _, point_hash, _ = point_document
    final_bytes = point_path.read_bytes()
    require(hashlib.sha256(final_bytes).hexdigest() == point_hash, 'The UI point file changed before autosave validation')
    result = check_autosave_record(parse_json(raw), point_path, final_bytes,
                                  point.get('firstSavedDocumentSHA256'), point['sources']['nudged'])
    result.update(evidence=path.name, evidenceSHA256=checksum)
    return result


def self_test_autosave():
    """Synthetic corruption controls only; no UI, helpers or workspace writes."""
    path, source = Path('/synthetic-autosave-controls/DraggedPoint.axiom'), '(3.2,4)'
    value = {'schemaVersion': 1, 'id': 'document-control', 'revision': 'initial-control',
             'mode': 'learning', 'settings': dict(BOUNDS), 'variables': {},
             'blocks': [{'id': 'block-control', 'kind': 'plot2D', 'title': '交互点',
                         'source': source, 'enabled': True}]}
    observations = []
    for index, (stage, enabled) in enumerate(zip(
            ('initial-save', 'disabled-autosave', 'restored-autosave', 'reopened'), (True, False, True, True))):
        document = copy.deepcopy(value)
        document['blocks'][0]['enabled'] = enabled
        if not enabled:
            document['revision'] = 'disabled-control'
        raw = json.dumps(document, ensure_ascii=False, sort_keys=True).encode()
        observations.append({'stage': stage, 'enabled': enabled, 'base64': base64.b64encode(raw).decode(),
            'sha256': hashlib.sha256(raw).hexdigest(), 'byteCount': len(raw),
            'documentID': document['id'], 'revision': document['revision'],
            'blockID': document['blocks'][0]['id'], 'source': source,
            'observedUnixTime': 2000+index*10, 'observedUptime': 100+index*10,
            'fileModificationUnixTime': 1900+index*10})
    record = {'schemaVersion': 1, 'kind': 'axiom-native-autosave', 'test': TEST_NAME,
        'status': 'passed', 'currentStep': 'reopened-without-manual-save', 'documentPath': str(path),
        'waitTimeoutSeconds': 90, 'manualSaveAfterInitial': False, 'windowClosedBeforeRestored': False,
        'control': {'label': '启用二维图像', 'elementType': 40}, 'observations': observations,
        'events': [{'kind': 'click-enabled-toggle', 'targetEnabled': False, 'issuedUnixTime': 2005, 'issuedUptime': 105},
                   {'kind': 'command-z', 'targetEnabled': True, 'issuedUnixTime': 2015, 'issuedUptime': 115}]}
    final_bytes = base64.b64decode(observations[-1]['base64'])
    first_hash = observations[0]['sha256']
    check_autosave_record(record, path, final_bytes, first_hash, source)
    controls = [{'id': 'valid-synthetic-record', 'passed': True}]
    mutations = [
        ('missing-disabled-observation', lambda r: r['observations'].pop(1)),
        ('duplicate-initial-state', lambda r: r['observations'].__setitem__(1, copy.deepcopy(r['observations'][0]))),
        ('wrong-byte-hash', lambda r: r['observations'][1].update(sha256='0'*64)),
        ('invalid-base64', lambda r: r['observations'][1].update(base64='%%%')),
        ('wrong-byte-count-type', lambda r: r['observations'][1].update(byteCount=True)),
        ('missing-file-time', lambda r: r['observations'][1].pop('fileModificationUnixTime')),
        ('nonfinite-observation-time', lambda r: r['observations'][1].update(observedUptime=float('inf'))),
        ('observation-before-toggle', lambda r: r['observations'][1].update(observedUptime=104)),
        ('extra-manual-save', lambda r: r.update(manualSaveAfterInitial=True)),
        ('closed-before-autosave', lambda r: r.update(windowClosedBeforeRestored=True)),
        ('incomplete-native-test', lambda r: r.update(status='awaiting-reopen')),
        ('wrong-document-path', lambda r: r.update(documentPath='/other/DraggedPoint.axiom')),
        ('wrong-test', lambda r: r.update(test='another-test')),
        ('extra-event', lambda r: r['events'].append(copy.deepcopy(r['events'][-1]))),
    ]
    for name, change in mutations:
        altered = copy.deepcopy(record)
        change(altered)
        try:
            check_autosave_record(altered, path, final_bytes, first_hash, source)
        except (RuntimeError, ValueError, TypeError):
            controls.append({'id': name, 'passed': True})
        else:
            raise RuntimeError('Invalid synthetic autosave evidence was accepted: '+name)
    for name, change in (
            ('rewritten-source', lambda d: d['blocks'][0].update(source='(9,9)')),
            ('changed-viewport', lambda d: d['settings'].update(xMax=20)),
            ('changed-block-identity', lambda d: d['blocks'][0].update(id='other-block'))):
        altered = copy.deepcopy(record)
        item = altered['observations'][1]
        document = parse_json(base64.b64decode(item['base64']))
        change(document)
        raw = json.dumps(document, ensure_ascii=False, sort_keys=True).encode()
        item.update(base64=base64.b64encode(raw).decode(), sha256=hashlib.sha256(raw).hexdigest(),
                    byteCount=len(raw), source=document['blocks'][0]['source'], blockID=document['blocks'][0]['id'])
        try:
            check_autosave_record(altered, path, final_bytes, first_hash, source)
        except RuntimeError:
            controls.append({'id': name, 'passed': True})
        else:
            raise RuntimeError('Altered document was accepted: '+name)
    for name, actual, initial_hash in (
            ('final-file-is-still-disabled', base64.b64decode(observations[1]['base64']), first_hash),
            ('unrelated-final-bytes', b'{}', first_hash),
            ('unbound-first-save', final_bytes, '0'*64)):
        try:
            check_autosave_record(record, path, actual, initial_hash, source)
        except RuntimeError:
            controls.append({'id': name, 'passed': True})
        else:
            raise RuntimeError('Unbound autosave file was accepted: '+name)
    print(json.dumps({'passed': True, 'syntheticControlsOnly': True, 'nativeUIExecuted': False,
                      'workspaceFilesWritten': 0, 'checks': controls}, ensure_ascii=False))
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('document', type=Path)
    parser.add_argument('--binary-dir', type=Path, required=True)
    parser.add_argument('--source-root', type=Path, default=ROOT)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--ui-receipt', type=Path)
    parser.add_argument('--require-autosave', action='store_true',
                        help='Require the new actual open-document edit/Undo autosave evidence')
    parser.add_argument('--require-point-copy', action='store_true',
                        help='Require actual visible coordinate selection and Cmd-C evidence')
    args = parser.parse_args()
    document_path, binaries = args.document.resolve(), args.binary_dir.resolve()
    source_root, output = args.source_root.resolve(), args.output.resolve()
    require(not output.exists(), 'Refusing to replace an existing readback result')
    require(document_path.is_file(), 'The UI must save a document before the readback check')
    output.parent.mkdir(parents=True, exist_ok=True)
    before_file = digest(document_path)
    receipt = {'schemaVersion': 1, 'createdUTC': datetime.now(timezone.utc).isoformat(),
               'environment': {'system': platform.system(), 'machine': platform.machine(), 'platform': platform.platform()},
               'documentPath': str(document_path), 'documentSHA256Before': before_file,
               'documentMutationOperations': [], 'commands': [], 'protocols': {}, 'verificationIssues': [],
               'nativeUIAcceptance': 'not-run-by-this-verifier', 'physicalMacAcceptance': 'pending'}

    def run(argv, stdin=None):
        command = {'argv': [str(value) for value in argv], 'stdin': stdin, 'cwd': str(document_path.parent)}
        receipt['commands'].append(command)
        start = time.monotonic()
        process = subprocess.Popen(command['argv'], cwd=document_path.parent,
                                   stdin=subprocess.PIPE if stdin is not None else subprocess.DEVNULL,
                                   stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        command['processID'] = process.pid
        try:
            stdout, stderr = process.communicate(stdin, timeout=120)
        except subprocess.TimeoutExpired:
            process.kill()
            stdout, stderr = process.communicate()
            command.update(timedOut=True, stdout=stdout, stderr=stderr, exitCode=process.returncode)
            raise
        command.update(stdout=stdout, stderr=stderr, exitCode=process.returncode,
                       elapsedSeconds=time.monotonic()-start)
        require(process.returncode == 0, 'Actual helper failed; see retained command output')
        return stdout

    def call(protocol, operation, arguments):
        require(operation in READ_ONLY_OPERATIONS, 'A document mutation is forbidden in this verifier')
        if protocol == 'CLI':
            return json.loads(run([binaries/'axiom', '--root', document_path.parent, 'request', '-'],
                                  json.dumps({'operation': operation, 'arguments': arguments}, ensure_ascii=False)))
        requests = [
            {'jsonrpc': '2.0', 'id': 'initialize', 'method': 'initialize', 'params': {
                'protocolVersion': '2025-11-25', 'capabilities': {},
                'clientInfo': {'name': 'axiom-native-ui-readback', 'version': '1'}}},
            {'jsonrpc': '2.0', 'method': 'notifications/initialized'},
            {'jsonrpc': '2.0', 'id': 'readback', 'method': 'tools/call',
             'params': {'name': operation, 'arguments': arguments}}]
        raw = run([binaries/'axiom-mcp', '--root', document_path.parent],
                  ''.join(json.dumps(request, ensure_ascii=False)+'\n' for request in requests))
        replies = [json.loads(line) for line in raw.splitlines()]
        require(len(replies) == 2 and {reply.get('id') for reply in replies} == {'initialize', 'readback'},
                'MCP response IDs differ')
        mapped = {reply['id']: reply for reply in replies}
        require(all('error' not in reply for reply in replies), 'MCP returned a JSON-RPC error')
        require(mapped['initialize']['result']['serverInfo']['version'] == receipt['actualVersion']['version'],
                'MCP version differs from CLI')
        tool = mapped['readback']['result']
        require(tool.get('isError') is False, 'MCP operation failed')
        structured = tool['structuredContent']
        texts = [item['text'] for item in tool.get('content', []) if item.get('type') == 'text']
        require(len(texts) == 1 and json.loads(texts[0]) == structured, 'MCP text/structured responses differ')
        return structured

    initial_source = None
    hashes = {}
    point_document = None
    autosave_verified = False
    point_copy_verified = False
    try:
        initial_source = source_metadata(source_root)
        receipt.update(initial_source)
        hashes = {name: digest(binaries/name) for name in ('axiom', 'axiom-mcp')}
        receipt.update(binaryDirectory=str(binaries), binarySHA256=hashes)
        actual_version = json.loads(run([binaries/'axiom', '--version']))
        receipt['actualVersion'] = actual_version
        configured = json.loads((source_root/'Sources/AxiomVersion/Resources/Version.json').read_text())
        receipt['configuredVersion'] = configured
        require(not actual_version.get('verificationIssues'), 'Actual binary version resources reported verification issues')
        require(str(actual_version['build']) == str(configured['build']), 'Binary build does not match the identified source checkout')
        expected_version = '.'.join(str(configured[key]) for key in ('major', 'minor', 'patch'))
        if configured.get('prerelease'):
            expected_version += '-' + '.'.join(configured['prerelease'])
        require(actual_version['version'] == expected_version, 'Binary release version differs from source')
        on_disk = json.loads(document_path.read_text())
        check_document(on_disk)
        independent = None
        if args.ui_receipt:
            ui_path = args.ui_receipt.resolve()
            ui = json.loads(ui_path.read_text())
            receipt['nativeUIReceipt'] = {'path': str(ui_path), 'sha256': digest(ui_path), 'status': ui.get('status')}
            receipt['nativeUIFileBinding'] = verify_ui_document_binding(document_path, ui_path, ui)
            if ui.get('status') == 'passed':
                receipt['verifiedCanvases'] = check_completed_canvases(ui, ui_path.parent, before_file)
                if ui['schemaVersion'] == 2:
                    independent = check_independent_window(ui, on_disk, document_path.parent, before_file)
                if 'pointInteraction' in ui:
                    point_document = check_point_interaction(ui, on_disk, document_path.parent, before_file)
                    if 'coordinateCopy' in ui['pointInteraction'] or args.require_point_copy:
                        try:
                            receipt['pointCopyEvidence'] = check_point_copy(ui, ui_path.parent)
                            point_copy_verified = True
                        except Exception as error:
                            receipt['verificationIssues'].append('Point coordinate copy: '+str(error))
                    if 'autosave' in ui['pointInteraction'] or args.require_autosave:
                        try:
                            receipt['autosaveFileEvidence'] = check_autosave(ui, ui_path.parent, point_document)
                            autosave_verified = True
                        except Exception as error:
                            receipt['verificationIssues'].append('Autosave: '+str(error))
                receipt['nativeUIAcceptance'] = 'reported-by-matching-ui-receipt; xcresult-required-by-runner'
        for protocol in ('CLI', 'MCP'):
            current = {'status': 'running'}
            receipt['protocols'][protocol] = current
            try:
                reopened = call(protocol, 'document.open', {'path': str(document_path)})
                current['document'] = reopened
                check_document(reopened)
                require(reopened == on_disk, protocol+' did not preserve the exact UI-saved document structure')
                require(digest(document_path) == before_file, protocol+' opening changed the file')
                current['analysis'] = call(protocol, 'analyze', {'document': reopened, 'expression': EXPRESSIONS[0],
                    'compareExpressions': [EXPRESSIONS[1]], 'lower': BOUNDS['xMin'], 'upper': BOUNDS['xMax']})
                current['intersectionCheck'] = check_intersections(current['analysis'])
                automatic = call(protocol, 'analyze', {'path': str(document_path), 'blockID': reopened['blocks'][0]['id']})
                current['automatic'] = automatic
                check_intersections(automatic)
                require(automatic['selection'] == {'revision': reopened['revision'], 'blockID': reopened['blocks'][0]['id'],
                        'comparisonIDs': [reopened['blocks'][1]['id']], 'omittedComparisonCount': 0},
                        'The selected UI graph did not discover the other active graph')
                require({k: v for k, v in automatic.items() if k != 'selection'} == current['analysis'],
                        'Automatic and explicit analysis of the UI document disagree')
                current['graphs'] = []
                for index, block in enumerate(reopened['blocks']):
                    graph = {'blockID': block['id'], 'source': block['source']}
                    current['graphs'].append(graph)
                    graph['result'] = call(protocol, 'plot2d', {'expression': block['source'], 'document': reopened,
                                                             'bounds': BOUNDS, 'samples': 64})
                    graph['check'] = check_curve(graph['result'], index)
                if independent:
                    other, expected, checksum = independent
                    second = call(protocol, 'document.open', {'path': str(other)})
                    require(second == expected and digest(other) == checksum, protocol + ' changed the independent document')
                    current['independentDocument'] = second
                    current['independentDocumentSHA256'] = checksum
                current['status'] = 'passed'
            except Exception as error:
                current.update(status='failed', error=str(error))
                receipt['verificationIssues'].append(protocol+': '+str(error))
        if point_document:
            point_path, point_data, point_hash, expected_trace = point_document
            receipt['pointProtocols'] = {}
            for protocol in ('CLI', 'MCP'):
                current = {'status': 'running'}
                receipt['pointProtocols'][protocol] = current
                try:
                    opened = call(protocol, 'document.open', {'path': str(point_path)})
                    require(opened == point_data and digest(point_path) == point_hash,
                            protocol+' did not preserve the UI-edited point file')
                    description = call(protocol, 'plot.interaction',
                                       {'path': str(point_path), 'blockID': opened['blocks'][0]['id']})
                    current.update(document=opened, interaction=description, documentSHA256=point_hash)
                    if autosave_verified:
                        current['autosaveFinalDocumentVerified'] = True
                    members = description['members']
                    require(description['blockID'] == opened['blocks'][0]['id'] and len(members) == 1
                            and members[0]['path'] == [] and members[0]['index'] == 1,
                            'The saved point changed its component identity')
                    coordinates = members[0]['point']
                    require(isinstance(coordinates, dict) and set(coordinates) == {'x','y'},
                            'The actual point interaction has no two-dimensional coordinates')
                    require(all(type(coordinates[key]) in (int,float) and math.isfinite(coordinates[key])
                                and abs(coordinates[key] - expected_trace[index]) <= .00002
                                for index,key in enumerate(('x','y'))),
                            'The saved point differs from its actual six-digit native coordinate trace')
                    require(members[0]['dragAxes'] == ['x','y'] and not members[0].get('diagnostic')
                            and members[0]['canClick'] is False, 'Reopened point lost its original drag behavior')
                    require(digest(point_path) == point_hash, 'Read-only point verification edited the document')
                    current['status'] = 'passed'
                except Exception as error:
                    current.update(status='failed', error=str(error))
                    receipt['verificationIssues'].append(protocol+' point: '+str(error))
            if all(receipt['pointProtocols'][p]['status'] == 'passed' for p in ('CLI','MCP')):
                require(receipt['pointProtocols']['CLI'] == receipt['pointProtocols']['MCP'],
                        'CLI and MCP disagree on the UI-edited point')
                receipt['pointCrossProtocolResultsEqual'] = True
                if autosave_verified:
                    receipt['autosaveCrossProtocolResultsEqual'] = True
        if all(receipt['protocols'].get(name, {}).get('status') == 'passed' for name in ('CLI', 'MCP')):
            cli, mcp = (receipt['protocols'][name] for name in ('CLI', 'MCP'))
            require(cli['analysis'] == mcp['analysis'] and cli['graphs'] == mcp['graphs'],
                    'Actual CLI/MCP analysis or original sampled geometry differs')
            receipt['crossProtocolResultsEqual'] = True
    except Exception as error:
        receipt['verificationIssues'].append(str(error))
    finally:
        try:
            if point_document:
                require(digest(point_document[0]) == point_document[2], 'Read-only verification mutated the native point document')
            receipt['documentSHA256After'] = digest(document_path)
            require(receipt['documentSHA256After'] == before_file, 'Read-only verification mutated the UI-saved document')
            require(all(digest(binaries/name) == expected for name, expected in hashes.items()), 'A helper changed during the check')
            if initial_source:
                final_source = source_metadata(source_root)
                require(final_source == initial_source, 'The identified source checkout changed during readback')
        except Exception as error:
            receipt['verificationIssues'].append(str(error))
        if args.require_point_copy and not point_copy_verified:
            receipt['verificationIssues'].append('The required actual coordinate-copy evidence did not pass')
        if args.require_autosave and not autosave_verified:
            receipt['verificationIssues'].append('The required native autosave evidence did not pass')
        receipt['passed'] = not receipt['verificationIssues'] and all(
            receipt['protocols'].get(name, {}).get('status') == 'passed' for name in ('CLI', 'MCP'))
        output.write_text(json.dumps(receipt, ensure_ascii=False, indent=2)+'\n')
    print(json.dumps({'passed': receipt['passed'], 'output': str(output),
                      'verificationIssues': receipt['verificationIssues']}, ensure_ascii=False))
    return 0 if receipt['passed'] else 1


if __name__ == '__main__':
    sys.exit(self_test_autosave() if sys.argv[1:] == ['--self-test-autosave'] else main())
