#!/usr/bin/env python3
"""Read only the statistical workspace saved by the actual native UI test.

The helper requests are limited to document.open and plot2d. The independent
Fraction-based chart/geometry reference is the existing verified reference
module. This script cannot create a workspace or award native UI acceptance
without the matching real XCTest attachment and the runner's xcresult gate.
"""
import argparse
from datetime import datetime, timezone
import hashlib
import json
import math
from pathlib import Path
import platform
import struct
import subprocess
import sys
import time

from extract_native_student_evidence import parse_json
from statistical_attachments import TEST_NAME, TEST_IDENTIFIER
from test_statistical_plot_expressions_reference import geometry
import native_statistical_settings_evidence as settings_evidence
from verify_native_student_document import digest, require, source_metadata

ROOT = Path(__file__).resolve().parents[1]
FIXTURE = ROOT / 'Docs/ValidationCases/NativeStatisticalWorkflow.json'
READ_ONLY_OPERATIONS = frozenset(('document.open', 'plot2d'))
COMPLETED_STEPS = ['new', 'type-three-statistical-expressions', 'inspect-three-summaries',
                   'probe-three-native-graphs', 'system-save-panel', 'close', 'system-open-panel',
                   'read-three-editors-and-summaries', 'reprobe-three-native-graphs', 'preserve-file-bytes']


def reference():
    value = parse_json(FIXTURE.read_bytes())
    require(value.get('test') == TEST_NAME and value.get('testIdentifier') == TEST_IDENTIFIER
            and len(value.get('graphs', [])) == 3 and len(value.get('probes', [])) == 41,
            'The complete fixed native statistical reference is missing')
    return value


def check_document(document, fixed):
    require(isinstance(document, dict) and document.get('schemaVersion') == 1
            and document.get('mode') == 'learning', 'Statistical workspace schema or mode differs')
    graphs, blocks = fixed['graphs'], document.get('blocks', [])
    require(len(blocks) == 3 and all(isinstance(block, dict) for block in blocks), 'Expected exactly three UI graph blocks')
    require([block.get('source') for block in blocks] == [item['source'] for item in graphs]
            and [block.get('title') for block in blocks] == [item['title'] for item in graphs],
            'The UI did not preserve all original statistical inputs and titles')
    require(all(block.get('kind') == 'plot2D' and block.get('enabled') is True for block in blocks),
            'The UI did not save three enabled 2D graph blocks')
    require(all(isinstance(block.get('id'), str) and block['id'] for block in blocks)
            and len({block['id'] for block in blocks}) == 3, 'Statistical graph identities collapsed')
    require({key: document.get('settings', {}).get(key) for key in fixed['viewport']} == fixed['viewport'],
            'Saved viewport differs from the actual Canvas reference')
    for block, expected in zip(blocks, graphs):
        style = block.get('style', {})
        require(style.get('color') == expected['color'] and style.get('lineWidth') == 2
                and style.get('opacity') == 1 and not style.get('colorExpression'),
                'Saved statistical colors or stroke settings differ from the pixel reference')
        require(block.get('statisticalPlot') is None,
                'The initial-render workflow unexpectedly changed persisted statistical settings')


def check_graph(result, expected, fixed):
    require(isinstance(result, dict) and result.get('kind') == 'statistical'
            and result.get('bounds') == fixed['viewport'] and 'series' not in result,
            'The saved graph did not use the shared single statistical descriptor route')
    value = result.get('statistical')
    require(isinstance(value, dict), 'The actual statistical geometry is absent')
    geometry(expected, value)
    require(value['region'].get('evaluationCount') == 0, 'Statistical marks were replaced by sampled function points')
    return {'kind': expected['kind'], 'sourceCount': len(expected['data']),
            'polygonCount': len(value['region']['polygons']),
            'segmentCount': len(value['region']['boundary']['segments']),
            'comparison': 'independent exact Fraction bins, half-sample quartiles and complete world geometry'}


def check_canvas(canvas, name, directory, fixed):
    require(isinstance(canvas, dict) and canvas.get('passed') is True and canvas.get('png') == name,
            'The statistical Canvas assertion did not pass')
    path = directory / name
    require(path.is_file() and not path.is_symlink() and digest(path) == canvas.get('pngSHA256'),
            'The retained statistical Canvas PNG differs from its actual UI receipt')
    raw = path.read_bytes()
    require(raw[:16] == b'\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR' and len(raw) >= 24, 'Missing statistical PNG dimensions')
    width, height = struct.unpack('>II', raw[16:24])
    require(type(canvas.get('pixelWidth')) is int and type(canvas.get('pixelHeight')) is int
            and (width, height) == (canvas['pixelWidth'], canvas['pixelHeight']),
            'Actual statistical PNG and recorded pixel dimensions disagree')
    frame = canvas.get('canvasFrame')
    require(isinstance(frame, list) and len(frame) == 4
            and all(type(value) in (int, float) and math.isfinite(value) for value in frame),
            'Missing finite actual statistical Canvas frame')
    require(frame[2] >= 320 and frame[3] >= 300 and width >= 320 and height >= 300,
            'Statistical Canvas is too small for the fixed probes')
    require(canvas.get('viewport') == [-10, 10, -10, 10] and canvas.get('diagnostics') == [],
            'Statistical viewport or rendering diagnostics changed')
    probes = canvas.get('probes')
    require(isinstance(probes, list) and len(probes) == 41, 'A statistical pixel probe was removed')
    radius = max(1, math.ceil(1.5 * width / frame[2]))
    for observed, expected in zip(probes, fixed['probes']):
        require(isinstance(observed, dict) and all(observed.get(key) == expected[key]
                for key in ('id', 'x', 'y', 'expectedColor')), 'Statistical probe coordinates or expectations changed')
        require(all(type(observed.get(key)) in (int, float) and math.isfinite(observed[key]) for key in ('x', 'y')),
                'Statistical probe has a nonfinite coordinate')
        x = math.floor((expected['x'] + 10) / 20 * width + 0.5)
        y = math.floor((10 - expected['y']) / 20 * height + 0.5)
        require(all(type(observed.get(key)) is int for key in ('pixelX', 'pixelY', 'radiusPixels'))
                and (observed['pixelX'], observed['pixelY'], observed['radiusPixels']) == (x, y, radius),
                'Statistical probe no longer targets the specified world coordinate')
        colors = [] if expected['expectedColor'] == 'none' else [expected['expectedColor']]
        require(observed.get('observedColors') == colors and observed.get('passed') is True,
                'Actual native pixel observations disagree with a statistical mark or empty control')
    return {'name': name, 'sha256': canvas['pngSHA256'], 'width': width, 'height': height,
            'actualNativePixelProbes': len(probes), 'pngPixelsReexecutedByThisPythonVerifier': False}


def check_ui(ui, directory, document, document_bytes, fixed):
    require(isinstance(ui, dict) and type(ui.get('schemaVersion')) is int and ui['schemaVersion'] == 1
            and ui.get('test') == TEST_NAME and ui.get('nativeUIExecuted') is True,
            'No matching actual statistical UI execution receipt')
    require(ui.get('status') == 'passed' and ui.get('currentStep') == 'complete'
            and ui.get('completedSteps') == COMPLETED_STEPS, 'The complete statistical UI workflow did not pass')
    require(ui.get('documentPath') == str(document.resolve())
            and document.is_file() and not document.is_symlink(), 'Statistical UI receipt belongs to another file')
    checksum = hashlib.sha256(document_bytes).hexdigest()
    require(ui.get('savedDocumentSHA256') == ui.get('reopenedDocumentSHA256') == checksum
            and ui.get('savedDocumentBytes') == ui.get('reopenedDocumentBytes') == len(document_bytes),
            'Statistical UI save/reopen bytes differ')
    require(ui.get('inputs') == [{'title': item['title'], 'source': item['source']} for item in fixed['graphs']],
            'The statistical UI typed different inputs')
    for stage in ('inspectorBeforeSave', 'inspectorAfterReopen'):
        summaries = ui.get(stage)
        require(isinstance(summaries, list) and len(summaries) == 3, 'Missing statistical inspector stage ' + stage)
        for summary, graph in zip(summaries, fixed['graphs']):
            require(isinstance(summary, dict) and summary.get('status') == 'passed', 'Statistical inspector did not pass')
            fields = summary.get('fields')
            require(isinstance(fields, dict) and set(fields) == set(graph['inspector']), 'Statistical inspector value set changed')
            for key, expected in graph['inspector'].items():
                value = fields[key]
                require(isinstance(value, dict) and value.get('identifier') == 'workspace.analysis.statistical.' + key
                        and value.get('label') == expected and value.get('hittable') is True
                        and isinstance(value.get('value'), str), 'Visible statistical summary changed at ' + key)
    before = check_canvas(ui.get('beforeSaveCanvas'), 'stat02-canvas-before-save.png', directory, fixed)
    after = check_canvas(ui.get('afterReopenCanvas'), 'stat06-canvas-after-reopen.png', directory, fixed)
    require((before['width'], before['height']) == (after['width'], after['height']),
            'Statistical Canvas dimensions changed after reopening')
    required_captures = ['stat00-empty-workspace', 'stat03-location', 'stat03-system-save-panel',
                         'stat04-location', 'stat04-system-open-panel']
    required_captures += ['stat01-input-' + str(i) for i in range(1, 4)]
    required_captures += ['stat05-reopened-' + str(i) for i in range(1, 4)]
    for stem in required_captures:
        for suffix in ('.png', '-accessibility.txt'):
            path = directory / (stem + suffix)
            require(path.is_file() and not path.is_symlink() and path.stat().st_size > 0,
                    'Missing actual statistical UI capture ' + stem + suffix)
    return {'canvases': [before, after], 'inspectorStages': 2, 'inspectorGraphsPerStage': 3,
            'documentSHA256': checksum, 'actualNativePixelProbes': 82,
            'finderSelectionVerification': ui.get('finderSelectionVerification', 'not-run')}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('document', type=Path)
    parser.add_argument('--binary-dir', type=Path, required=True)
    parser.add_argument('--source-root', type=Path, default=ROOT)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--ui-receipt', type=Path)
    parser.add_argument('--settings-document', type=Path)
    parser.add_argument('--settings-receipt', type=Path)
    parser.add_argument('--require-settings', action='store_true')
    args = parser.parse_args()
    require(not args.document.is_symlink(), 'The actual default UI file must not be a symbolic link')
    document, binaries = args.document.resolve(), args.binary_dir.resolve()
    source_root, output = args.source_root.resolve(), args.output.resolve()
    require(not output.exists(), 'Refusing to replace prior statistical readback evidence')
    require(document.is_file() and not document.is_symlink(), 'The real UI must save the statistical file first')
    output.parent.mkdir(parents=True, exist_ok=True)
    original = document.read_bytes()
    original_hash = hashlib.sha256(original).hexdigest()
    receipt = {'schemaVersion': 1, 'createdUTC': datetime.now(timezone.utc).isoformat(),
               'environment': {'system': platform.system(), 'machine': platform.machine(), 'platform': platform.platform()},
               'documentPath': str(document), 'documentSHA256Before': original_hash,
               'documentMutationOperations': [], 'commands': [], 'protocols': {}, 'verificationIssues': [],
               'nativeUIAcceptance': 'not-run-by-this-verifier', 'physicalMacAcceptance': 'pending'}

    def run(argv, stdin=None):
        record = {'argv': [str(item) for item in argv], 'stdin': stdin, 'cwd': str(document.parent)}
        receipt['commands'].append(record)
        start = time.monotonic()
        process = subprocess.Popen(record['argv'], cwd=document.parent, stdin=subprocess.PIPE if stdin is not None else subprocess.DEVNULL,
                                   stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        record['processID'] = process.pid
        try:
            stdout, stderr = process.communicate(stdin, timeout=120)
        except subprocess.TimeoutExpired:
            process.kill()
            stdout, stderr = process.communicate()
            record.update(timedOut=True, stdout=stdout, stderr=stderr, exitCode=process.returncode)
            raise
        record.update(stdout=stdout, stderr=stderr, exitCode=process.returncode, elapsedSeconds=time.monotonic()-start)
        require(process.returncode == 0, 'Actual statistical helper failed; see retained command output')
        return stdout

    def call(protocol, operation, arguments):
        require(operation in READ_ONLY_OPERATIONS, 'A document mutation is forbidden in this verifier')
        if protocol == 'CLI':
            return parse_json(run([binaries/'axiom', '--root', document.parent, 'request', '-'],
                                  json.dumps({'operation': operation, 'arguments': arguments}, ensure_ascii=False)))
        requests = [
            {'jsonrpc': '2.0', 'id': 'initialize', 'method': 'initialize', 'params': {
                'protocolVersion': '2025-11-25', 'capabilities': {},
                'clientInfo': {'name': 'axiom-native-statistical-readback', 'version': '1'}}},
            {'jsonrpc': '2.0', 'method': 'notifications/initialized'},
            {'jsonrpc': '2.0', 'id': 'readback', 'method': 'tools/call',
             'params': {'name': operation, 'arguments': arguments}}]
        replies = [parse_json(line) for line in run([binaries/'axiom-mcp', '--root', document.parent],
                   ''.join(json.dumps(item, ensure_ascii=False)+'\n' for item in requests)).splitlines()]
        require(len(replies) == 2 and {item.get('id') for item in replies} == {'initialize', 'readback'}
                and all('error' not in item for item in replies), 'Statistical MCP replies differ')
        mapped = {item['id']: item for item in replies}
        require(mapped['initialize']['result']['serverInfo']['version'] == receipt['actualVersion']['version'],
                'Statistical MCP version differs from CLI')
        result = mapped['readback']['result']
        require(result.get('isError') is False, 'Statistical MCP tool returned an error')
        structured = result['structuredContent']
        texts = [item['text'] for item in result.get('content', []) if item.get('type') == 'text']
        require(len(texts) == 1 and parse_json(texts[0]) == structured, 'Statistical MCP text/structured payloads differ')
        return structured

    initial_source, hashes, ui_verified = None, {}, False
    settings_requested = args.require_settings or args.settings_document is not None or args.settings_receipt is not None
    settings_path, settings_raw, saved_settings, settings_fixed = None, None, None, None
    settings_ui_verified = False
    ui = None
    receipt['settingsRequired'] = bool(settings_requested)
    try:
        initial_source = source_metadata(source_root)
        receipt.update(initial_source)
        fixed = reference()
        receipt['referenceSHA256'] = digest(FIXTURE)
        hashes = {name: digest(binaries/name) for name in ('axiom', 'axiom-mcp')}
        receipt.update(binaryDirectory=str(binaries), binarySHA256=hashes)
        version = parse_json(run([binaries/'axiom', '--version']))
        configured = parse_json((source_root/'Sources/AxiomVersion/Resources/Version.json').read_bytes())
        receipt.update(actualVersion=version, configuredVersion=configured)
        require(not version.get('verificationIssues') and str(version['build']) == str(configured['build']),
                'Actual statistical helper version does not match the identified source')
        release = '.'.join(str(configured[key]) for key in ('major', 'minor', 'patch'))
        if configured.get('prerelease'):
            release += '-' + '.'.join(configured['prerelease'])
        require(version['version'] == release, 'Statistical helper release differs from source')
        saved = parse_json(original)
        check_document(saved, fixed)
        if args.ui_receipt:
            try:
                ui_path = args.ui_receipt.resolve()
                ui = parse_json(ui_path.read_bytes())
                receipt['nativeUIReceipt'] = {'path': str(ui_path), 'sha256': digest(ui_path), 'status': ui.get('status')}
                receipt['nativeFileEvidence'] = check_ui(ui, ui_path.parent, document, original, fixed)
                receipt['nativeUIAcceptance'] = 'reported-by-matching-ui-receipt; xcresult-required-by-runner'
                ui_verified = True
            except Exception as error:
                receipt['verificationIssues'].append('Statistical UI evidence: ' + str(error))
        else:
            receipt['verificationIssues'].append('Missing actual statistical UI receipt; helper results cannot replace it')
        if settings_requested:
            try:
                require(args.settings_document is not None and args.settings_receipt is not None,
                        'Both actual settings file and original receipt are required')
                require(not args.settings_document.is_symlink() and not args.settings_receipt.is_symlink(),
                        'Settings evidence cannot alias another file')
                settings_path = args.settings_document.resolve()
                require(settings_path != document and settings_path.parent == document.parent
                        and settings_path.is_file(), 'The native UI must save its distinct configured file first')
                settings_raw = settings_path.read_bytes()
                saved_settings = parse_json(settings_raw)
                settings_fixed = settings_evidence.reference(fixed)
                receipt['settingsDocumentPath'] = str(settings_path)
                receipt['settingsDocumentSHA256Before'] = hashlib.sha256(settings_raw).hexdigest()
                receipt['settingsReferenceSHA256'] = digest(settings_evidence.FIXTURE)
                try:
                    settings_evidence.check_document(saved_settings, saved, settings_fixed['states']['configured']['settings'])
                except Exception as error:
                    receipt['verificationIssues'].append('Configured document: ' + str(error))
                try:
                    settings_ui_path = args.settings_receipt.resolve()
                    require(args.ui_receipt is not None and settings_ui_path.parent == args.ui_receipt.resolve().parent,
                            'The settings attachment is outside the actual test evidence directory')
                    settings_ui_raw = settings_ui_path.read_bytes()
                    settings_ui = parse_json(settings_ui_raw)
                    receipt['settingsUIReceipt'] = {'path': str(settings_ui_path), 'sha256': digest(settings_ui_path),
                                                    'status': settings_ui.get('status')}
                    receipt['settingsFileEvidence'] = settings_evidence.check_ui(
                        settings_ui, settings_ui_raw, ui, settings_ui_path.parent, document, original,
                        settings_path, settings_raw, settings_fixed, check_canvas)
                    settings_ui_verified = True
                except Exception as error:
                    receipt['verificationIssues'].append('Statistical settings UI evidence: ' + str(error))
            except Exception as error:
                receipt['verificationIssues'].append('Actual statistical settings input: ' + str(error))
        for protocol in ('CLI', 'MCP'):
            current = {'status': 'running', 'graphs': []}
            receipt['protocols'][protocol] = current
            try:
                opened = call(protocol, 'document.open', {'path': str(document)})
                current['document'] = opened
                check_document(opened, fixed)
                require(opened == saved, protocol + ' changed the exact UI-saved statistical document structure')
                for block, expected in zip(opened['blocks'], fixed['graphs']):
                    item = {'blockID': block['id'], 'source': block['source'], 'status': 'running'}
                    current['graphs'].append(item)
                    try:
                        result = call(protocol, 'plot2d', {'document': opened, 'blockID': block['id']})
                        item.update(result=result, check=check_graph(result, expected, fixed), status='passed')
                    except Exception as error:
                        item.update(status='failed', error=str(error))
                        receipt['verificationIssues'].append(protocol + ' ' + expected['kind'] + ': ' + str(error))
                require(all(item['status'] == 'passed' for item in current['graphs']), protocol + ' statistical geometry did not fully pass')
                require(digest(document) == original_hash, protocol + ' changed the native saved file')
                current['status'] = 'passed'
            except Exception as error:
                current.update(status='failed', error=str(error))
                receipt['verificationIssues'].append(protocol + ': ' + str(error))
        if all(receipt['protocols'][p]['status'] == 'passed' for p in ('CLI', 'MCP')):
            require(receipt['protocols']['CLI'] == receipt['protocols']['MCP'],
                    'CLI/MCP disagree on the actual statistical document or original retained geometry')
            receipt['crossProtocolResultsEqual'] = True
        if settings_requested:
            receipt['settingsProtocols'] = {}
            if settings_path is None or saved_settings is None or settings_fixed is None:
                receipt['verificationIssues'].append('No real configured file is available for independent CLI/MCP readback')
            else:
                for protocol in ('CLI', 'MCP'):
                    current = {'status': 'running', 'graphs': []}
                    receipt['settingsProtocols'][protocol] = current
                    try:
                        opened = call(protocol, 'document.open', {'path': str(settings_path)})
                        current['document'] = opened
                        document_valid = True
                        try:
                            settings_evidence.check_document(opened, saved, settings_fixed['states']['configured']['settings'])
                            require(opened == saved_settings, protocol + ' changed the configured UI document structure')
                        except Exception as error:
                            document_valid = False
                            current['documentError'] = str(error)
                            receipt['verificationIssues'].append(protocol + ' configured document: ' + str(error))
                        require(isinstance(opened, dict) and isinstance(opened.get('blocks'), list)
                                and len(opened['blocks']) == 3, 'The configured helper document has no three actual blocks')
                        for block, expected in zip(opened['blocks'], settings_fixed['graphs']):
                            item = {'blockID': block.get('id'), 'source': block.get('source'), 'status': 'running'}
                            current['graphs'].append(item)
                            try:
                                result = call(protocol, 'plot2d', {'document': opened, 'blockID': block['id']})
                                item.update(result=result, check=settings_evidence.check_graph(result, expected, settings_fixed),
                                            status='passed')
                            except Exception as error:
                                item.update(status='failed', error=str(error))
                                receipt['verificationIssues'].append(protocol + ' configured ' + expected['kind'] + ': ' + str(error))
                        require(document_valid and all(item['status'] == 'passed' for item in current['graphs']),
                                protocol + ' configured document/geometry did not fully pass')
                        require(settings_path.read_bytes() == settings_raw and document.read_bytes() == original,
                                protocol + ' changed one of the actual UI-saved files')
                        current['status'] = 'passed'
                    except Exception as error:
                        current.update(status='failed', error=str(error))
                        receipt['verificationIssues'].append(protocol + ' configured readback: ' + str(error))
                if all(receipt['settingsProtocols'].get(p, {}).get('status') == 'passed' for p in ('CLI', 'MCP')):
                    require(receipt['settingsProtocols']['CLI'] == receipt['settingsProtocols']['MCP'],
                            'CLI/MCP disagree on configured statistical source, options or complete retained geometry')
                    receipt['crossSettingsProtocolResultsEqual'] = True
    except Exception as error:
        receipt['verificationIssues'].append(str(error))
    finally:
        try:
            receipt['documentSHA256After'] = digest(document)
            require(receipt['documentSHA256After'] == original_hash, 'Read-only statistical verification edited the file')
            require(all(digest(binaries/name) == value for name, value in hashes.items()), 'A helper changed during statistical verification')
            if settings_path is not None and settings_raw is not None:
                receipt['settingsDocumentSHA256After'] = digest(settings_path)
                require(settings_path.read_bytes() == settings_raw, 'Read-only verification changed the configured file')
            if initial_source:
                require(source_metadata(source_root) == initial_source, 'The source checkout changed during statistical readback')
        except Exception as error:
            receipt['verificationIssues'].append(str(error))
        receipt['mathematicalReadbackPassed'] = receipt.get('crossProtocolResultsEqual') is True
        receipt['settingsMathematicalReadbackPassed'] = receipt.get('crossSettingsProtocolResultsEqual') is True
        receipt['settingsUIEvidencePassed'] = settings_ui_verified
        receipt['passed'] = (not receipt['verificationIssues'] and ui_verified and receipt['mathematicalReadbackPassed']
                             and (not settings_requested or (settings_ui_verified and receipt['settingsMathematicalReadbackPassed'])))
        output.write_text(json.dumps(receipt, ensure_ascii=False, indent=2)+'\n')
    print(json.dumps({'passed': receipt['passed'], 'output': str(output),
                      'verificationIssues': receipt['verificationIssues']}, ensure_ascii=False))
    return 0 if receipt['passed'] else 1


if __name__ == '__main__':
    sys.exit(main())
