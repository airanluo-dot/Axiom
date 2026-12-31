#!/usr/bin/env python3
"""Read a UI-saved student workspace through actual CLI and MCP processes.

This verifier never creates or edits a workspace. The only permitted product
operations are document.open, analyze, and plot2d. Without a genuine matching
UIResults.json this is solely a shared readback check, not native UI evidence.
"""
import argparse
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
from extract_native_student_evidence import verify_ui_document_binding

ROOT = Path(__file__).resolve().parents[1]
BOUNDS = {'xMin': -10, 'xMax': 10, 'yMin': -10, 'yMax': 10}
READ_ONLY_OPERATIONS = frozenset(('document.open', 'analyze', 'plot2d'))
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
    require(ui['completedSteps'] == steps, 'Missing or reordered native student steps')
    labels = ['交点，横坐标 -2，纵坐标 0，已证明', '交点，横坐标 4，纵坐标 6，已证明']
    require(ui['intersectionLabelsBeforeSave'] == ui['intersectionLabelsAfterReopen'] == labels,
            'The two proved UI intersection labels changed')
    images = []
    for key, name in [('beforeSaveCanvas', '02-canvas-before-save.png'),
                      ('afterReopenCanvas', '06-canvas-after-reopen.png')]:
        canvas = ui[key]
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
    require(images[0]['width'] == images[1]['width'] and images[0]['height'] == images[1]['height'],
            'The saved and reopened canvas dimensions differ')
    require(ui['canvasPNGHashesEqual'] is (images[0]['sha256'] == images[1]['sha256']),
            'The reported image equality does not match the actual files')
    return images


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('document', type=Path)
    parser.add_argument('--binary-dir', type=Path, required=True)
    parser.add_argument('--source-root', type=Path, default=ROOT)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--ui-receipt', type=Path)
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
        if args.ui_receipt:
            ui_path = args.ui_receipt.resolve()
            ui = json.loads(ui_path.read_text())
            receipt['nativeUIReceipt'] = {'path': str(ui_path), 'sha256': digest(ui_path), 'status': ui.get('status')}
            receipt['nativeUIFileBinding'] = verify_ui_document_binding(document_path, ui_path, ui)
            if ui.get('status') == 'passed':
                receipt['verifiedCanvases'] = check_completed_canvases(ui, ui_path.parent, before_file)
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
                current['status'] = 'passed'
            except Exception as error:
                current.update(status='failed', error=str(error))
                receipt['verificationIssues'].append(protocol+': '+str(error))
        if all(receipt['protocols'].get(name, {}).get('status') == 'passed' for name in ('CLI', 'MCP')):
            cli, mcp = (receipt['protocols'][name] for name in ('CLI', 'MCP'))
            require(cli['analysis'] == mcp['analysis'] and cli['graphs'] == mcp['graphs'],
                    'Actual CLI/MCP analysis or original sampled geometry differs')
            receipt['crossProtocolResultsEqual'] = True
    except Exception as error:
        receipt['verificationIssues'].append(str(error))
    finally:
        try:
            receipt['documentSHA256After'] = digest(document_path)
            require(receipt['documentSHA256After'] == before_file, 'Read-only verification mutated the UI-saved document')
            require(all(digest(binaries/name) == expected for name, expected in hashes.items()), 'A helper changed during the check')
            if initial_source:
                final_source = source_metadata(source_root)
                require(final_source == initial_source, 'The identified source checkout changed during readback')
        except Exception as error:
            receipt['verificationIssues'].append(str(error))
        receipt['passed'] = not receipt['verificationIssues'] and all(
            receipt['protocols'].get(name, {}).get('status') == 'passed' for name in ('CLI', 'MCP'))
        output.write_text(json.dumps(receipt, ensure_ascii=False, indent=2)+'\n')
    print(json.dumps({'passed': receipt['passed'], 'output': str(output),
                      'verificationIssues': receipt['verificationIssues']}, ensure_ascii=False))
    return 0 if receipt['passed'] else 1


if __name__ == '__main__':
    sys.exit(main())
