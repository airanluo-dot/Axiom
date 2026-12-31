#!/usr/bin/env python3
"""Synthetic rejection controls for statistical settings receipts.

No app, helper, Swift build, native rendering or native document save is run.
Temporary JSON workspaces and PNG headers below are deliberately fabricated
parser inputs, never supplied to or counted as native UI acceptance.
"""
import argparse
import base64
from copy import deepcopy
from fractions import Fraction
import hashlib
import json
from pathlib import Path
import struct
import sys
from tempfile import TemporaryDirectory
import unittest

import native_statistical_settings_evidence as evidence
from statistical_attachments import export_evidence, FORMAT, TEST_IDENTIFIER, TEST_NAME
from test_native_statistical_ui_controls import synthetic_document, synthetic_canvas
from verify_native_statistical_document import reference as default_reference, check_canvas
from verify_native_student_document import source_metadata, check_point_copy

ROOT = Path(__file__).resolve().parents[1]


def encoded(value):
    return json.dumps(value, ensure_ascii=False, sort_keys=True).encode()


def controls(expected):
    return {'status': 'passed', 'fields': {
        key: {'identifier': 'workspace.statistics.' + key, 'label': key, 'hittable': True,
              'value': ('1' if value else '0') if type(value) is bool else str(value)}
        for key, value in expected.items()}}


def synthetic_configured_canvas(state, directory, stem):
    # Header only: this is not a decoded image or an executed native assertion.
    raw = b'\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR' + struct.pack('>II', 480, 320)
    (directory / (stem + '.png')).write_bytes(raw)
    probes = []
    for fixed in state['probes']:
        probe = dict(fixed)
        probe.update(pixelX=int((fixed['x'] + 10) / 20 * 480 + 0.5),
                     pixelY=int((10 - fixed['y']) / 20 * 320 + 0.5),
                     radiusPixels=2, passed=True,
                     observedColors=[] if fixed['expectedColor'] == 'none' else [fixed['expectedColor']])
        probes.append(probe)
    return {'passed': True, 'png': stem + '.png', 'pngSHA256': evidence.sha(raw),
            'pixelWidth': 480, 'pixelHeight': 320, 'canvasFrame': [20, 40, 480, 320],
            'viewport': [-10, 10, -10, 10], 'diagnostics': [], 'probes': probes}


def synthetic_settings(default, fixed, directory):
    documents = directory / 'Documents'
    documents.mkdir()
    original_path, configured_path = (documents / 'StatisticalWorkflow.axiom',
                                      documents / 'ConfiguredStatisticalWorkflow.axiom')
    initial = synthetic_document(default)
    initial.update(id='synthetic-document-id', revision='synthetic-initial-revision')
    original_raw = encoded(initial)
    original_path.write_bytes(original_raw)
    final = deepcopy(initial)
    final['revision'] = 'synthetic-applied-revision'
    for block, options in zip(final['blocks'], fixed['states']['configured']['settings']):
        block['statisticalPlot'] = deepcopy(options)
    undone = deepcopy(final)
    undone['revision'] = 'synthetic-undone-revision'
    for block, options in zip(undone['blocks'], fixed['states']['undo']['settings']):
        block['statisticalPlot'] = deepcopy(options)
    configured_raw = encoded(final)
    configured_path.write_bytes(configured_raw)
    ui = {'schemaVersion': 1, 'kind': 'axiom-native-statistical-settings', 'test': TEST_NAME,
          'nativeUIExecuted': True, 'status': 'passed', 'currentStep': 'complete',
          'appPath': '/SyntheticControl.app', 'originalDocumentPath': str(original_path),
          'configuredDocumentPath': str(configured_path),
          'originalDocumentSHA256': evidence.sha(original_raw), 'originalDocumentSHA256After': evidence.sha(original_raw),
          'configuredSavedSHA256': evidence.sha(configured_raw), 'configuredReopenedSHA256': evidence.sha(configured_raw),
          'saveAsCommand': 'File.saveDocumentAs:', 'actions': [], 'snapshots': [],
          'undoCommand': {'keys': 'command-z', 'issuedUptime': 40},
          'redoCommand': {'keys': 'command-shift-z', 'issuedUptime': 60}}
    for index, action in enumerate(fixed['actions']):
        value = dict(action, issuedUptime=12 + index * 2, observedUptime=13 + index * 2)
        if action['kind'] == 'toggle':
            value.update(beforeRaw='1', afterRaw='0')
        elif action['kind'] == 'text':
            value.update(beforeRaw=str(action['before']), afterRaw=str(action['after']))
        elif action['kind'] == 'apply':
            value['label'] = '应用位置与高度'
        ui['actions'].append(value)
    for index, (stage, document) in enumerate(zip(fixed['snapshotStages'], (initial, final, undone, final, final))):
        raw = encoded(document)
        moment = 10 + index * 20
        record = {'stage': stage, 'path': str(configured_path), 'base64': base64.b64encode(raw).decode(),
                  'byteCount': len(raw), 'sha256': evidence.sha(raw),
                  'observedUptime': moment, 'observedUnixTime': 1_800_000_000 + moment,
                  'fileModificationUnixTime': 1_800_000_000 + moment - 1,
                  'documentID': document['id'], 'revision': document['revision'],
                  'configurations': [b.get('statisticalPlot') for b in document['blocks']]}
        if stage in ('applied', 'undo', 'redo'):
            record.update(saveCommand='command-s', saveIssuedUptime=moment - 1)
        ui['snapshots'].append(record)
    observations = [controls(graph['controls']) for graph in fixed['graphs']]
    ui['controlsApplied'] = observations
    ui['controlsAfterReopen'] = deepcopy(observations)
    ui['undoControls'] = controls({'outliers': False, 'offset': 1, 'height': 1})
    ui['redoControls'] = controls(fixed['graphs'][2]['controls'])
    summaries = [{'status': 'passed', 'fields': {
        key: {'identifier': 'workspace.analysis.statistical.' + key, 'label': evidence.SUMMARY_TITLES[key], 'value': value, 'hittable': True, 'enabled': True}
        for key, value in graph['inspector'].items()}} for graph in fixed['graphs']]
    ui['summariesApplied'] = summaries
    ui['summariesAfterReopen'] = deepcopy(summaries)
    for key, stage in zip(evidence.CANVAS_KEYS, fixed['canvasStages']):
        canvas = synthetic_configured_canvas(fixed['states'][stage['state']], directory, stage['name'])
        canvas['state'] = stage['state']
        ui[key] = canvas
    for stem in evidence.CAPTURES:
        for suffix in ('.png', '-accessibility.txt'):
            (directory / (stem + suffix)).write_bytes(b'synthetic parser control; not an actual image or AX tree')
    parent = {'schemaVersion': 1, 'test': TEST_NAME, 'nativeUIExecuted': True, 'status': 'passed',
              'appPath': ui['appPath'], 'documentPath': str(original_path),
              'savedDocumentSHA256': evidence.sha(original_raw), 'reopenedDocumentSHA256': evidence.sha(original_raw),
              'savedDocumentBytes': len(original_raw), 'reopenedDocumentBytes': len(original_raw),
              'beforeSaveCanvas': synthetic_canvas(default, directory, 'stat02-canvas-before-save.png'),
              'afterReopenCanvas': synthetic_canvas(default, directory, 'stat06-canvas-after-reopen.png')}
    return dict(ui=ui, parent=parent, directory=directory, original_path=original_path, original_raw=original_raw,
                configured_path=configured_path, configured_raw=configured_raw, fixed=fixed)


def bind(context):
    raw = encoded(context['ui'])
    context['parent']['configurationWorkflow'] = {
        'status': 'passed', 'evidence': evidence.RECEIPT, 'evidenceSHA256': evidence.sha(raw),
        'configuredDocumentPath': str(context['configured_path']),
        'configuredDocumentSHA256': evidence.sha(context['configured_raw']),
        'originalDocumentSHA256': evidence.sha(context['original_raw'])}
    return raw


def verify(context):
    raw = bind(context)
    return evidence.check_ui(context['ui'], raw, context['parent'], context['directory'],
                             context['original_path'], context['original_raw'],
                             context['configured_path'], context['configured_raw'], context['fixed'], check_canvas)


class StatisticalSettingsControls(unittest.TestCase):
    def setUp(self):
        self.default = default_reference()
        self.fixed = evidence.reference(self.default)

    def context(self, folder):
        # Mirror test_native_student_ui: receipts bind to the resolved output
        # root. Darwin's temporary directory often has a symlink ancestor.
        return synthetic_settings(self.default, self.fixed, Path(folder).resolve(strict=True))

    def test_receipts_bind_both_documents_to_the_real_ui_output_directory(self):
        with TemporaryDirectory() as folder:
            parent = Path(folder)
            work = parent / 'long' / 'actual'
            work.mkdir(parents=True)
            alias = parent / 'selected'
            alias.symlink_to(work, target_is_directory=True)
            context = self.context(alias)
            original = str(work.resolve() / 'Documents/StatisticalWorkflow.axiom')
            configured = str(work.resolve() / 'Documents/ConfiguredStatisticalWorkflow.axiom')
            self.assertEqual(context['parent']['documentPath'], original)
            self.assertEqual(context['ui']['originalDocumentPath'], original)
            self.assertEqual(context['ui']['configuredDocumentPath'], configured)
            verify(context)
            context['ui']['configuredDocumentPath'] = original
            with self.assertRaisesRegex(RuntimeError, 'distinct actual document paths'):
                verify(context)

    def test_fixed_settings_reference_preserves_default_inputs_and_original_mathematics(self):
        self.assertEqual(len(self.default['probes']), 41)
        self.assertEqual(len(self.fixed['actions']), 8)
        chart, polygons, segments = evidence.complete_geometry(self.fixed['graphs'][0], self.fixed['graphs'][0]['settings'])
        self.assertEqual([b['count'] for b in chart['bins']], [3, 0, 2, 0, 1])
        self.assertEqual([b['height'] for b in chart['bins']], [1, 0, float(Fraction(2, 3)), 0, float(Fraction(1, 3))])
        self.assertEqual([b['lower'] for b in chart['bins']], [-7, -6.5, -6, -5.5, -5])
        self.assertEqual((len(polygons), len(segments)), (3, 3))
        dots, _, _ = evidence.complete_geometry(self.fixed['graphs'][1], self.fixed['graphs'][1]['settings'])
        self.assertEqual([(p['x'], p['stack']) for p in dots['points']],
                         [(0.25, 1), (0.25, 2), (1.25, 1), (1.25, 2), (1.25, 3), (2.25, 1)])
        box, polygons, segments = evidence.complete_geometry(self.fixed['graphs'][2], self.fixed['graphs'][2]['settings'])
        self.assertEqual((box['firstQuartile'], box['median'], box['thirdQuartile']), (4, 5, 6))
        self.assertEqual((box['lowerWhisker'], box['upperWhisker'], box['outliers'], box['identifiedOutlierCount']),
                         (3.5, 9.5, [], 1))
        self.assertEqual(polygons, [[{'x': 4.0, 'y': -4.0}, {'x': 6.0, 'y': -4.0},
                                   {'x': 6.0, 'y': -2.0}, {'x': 4.0, 'y': -2.0}]])
        self.assertEqual(segments[4], [{'x': 9.5, 'y': -3.5}, {'x': 9.5, 'y': -2.5}])

    def test_complete_synthetic_receipt_accepts_repeated_redo_revision_without_claiming_ui(self):
        with TemporaryDirectory() as folder:
            context = self.context(folder)
            value = verify(context)
            self.assertEqual(value['actualNativePixelProbes'], 164)
            self.assertEqual(value['actualVisibleControlActions'], 8)
            self.assertFalse(value['pngPixelsReexecutedByThisPythonVerifier'])
            self.assertEqual(context['ui']['snapshots'][1]['revision'], context['ui']['snapshots'][3]['revision'])
            self.assertEqual(context['original_path'].read_bytes(), context['original_raw'])

    def test_configured_document_rejects_source_style_identity_or_other_changes(self):
        with TemporaryDirectory() as folder:
            context = self.context(folder)
            actual, initial = json.loads(context['configured_raw']), json.loads(context['original_raw'])
            evidence.check_document(actual, initial, self.fixed['states']['configured']['settings'])
            mutations = [
                lambda d: d['blocks'][0].update(source='histogram([1],1)'),
                lambda d: d['blocks'][0].update(id=d['blocks'][1]['id']),
                lambda d: d['blocks'][0]['style'].update(color='#FF9500'),
                lambda d: d['blocks'][2]['statisticalPlot'].update(excludeOutliers=0),
                lambda d: d['blocks'][2]['statisticalPlot'].update(verticalOffset=True),
                lambda d: d['blocks'][2]['statisticalPlot'].update(boxHeight=0),
                lambda d: d['blocks'][0]['statisticalPlot'].update(scale='count'),
                lambda d: d['blocks'][1]['statisticalPlot'].pop('position'),
                lambda d: d['blocks'][1].update(enabled=False),
                lambda d: d['settings'].update(xMin=-9),
                lambda d: d.update(id='other-workspace'),
            ]
            for index, mutate in enumerate(mutations):
                damaged = deepcopy(actual); mutate(damaged)
                with self.subTest(index=index), self.assertRaises((RuntimeError, ValueError)):
                    evidence.check_document(damaged, initial, self.fixed['states']['configured']['settings'])

    def test_byte_snapshots_reject_missing_or_reordered_states_and_digest_timestamp_changes(self):
        with TemporaryDirectory() as folder:
            context = self.context(folder)
            good = context['ui']
            mutations = [
                lambda d: d['snapshots'].pop(),
                lambda d: d['snapshots'].reverse(),
                lambda d: d['snapshots'][0].update(base64='!!'),
                lambda d: d['snapshots'][1].update(sha256='0' * 64),
                lambda d: d['snapshots'][1].update(byteCount=True),
                lambda d: d['snapshots'][1].update(path='/not-the-ui-file.axiom'),
                lambda d: d['snapshots'][2].update(observedUptime=0),
                lambda d: d['snapshots'][2].update(observedUnixTime=float('nan')),
                lambda d: d['snapshots'][2].update(fileModificationUnixTime=float('inf')),
                lambda d: d['snapshots'][2].update(saveIssuedUptime=99),
                lambda d: d['snapshots'][2].pop('saveCommand'),
                lambda d: d['snapshots'][2].update(configurations=d['snapshots'][1]['configurations']),
                lambda d: d['snapshots'][2].update(base64=d['snapshots'][1]['base64'],
                    sha256=d['snapshots'][1]['sha256'], byteCount=d['snapshots'][1]['byteCount'],
                    revision=d['snapshots'][1]['revision'], configurations=d['snapshots'][1]['configurations']),
            ]
            for index, mutate in enumerate(mutations):
                context['ui'] = deepcopy(good); mutate(context['ui'])
                with self.subTest(index=index), self.assertRaises((RuntimeError, ValueError)):
                    verify(context)

    def test_actual_controls_apply_undo_and_redo_cannot_be_omitted_or_replaced(self):
        with TemporaryDirectory() as folder:
            context = self.context(folder)
            good = context['ui']
            mutations = [
                lambda d: d['actions'].pop(),
                lambda d: d['actions'][0].update(id='workspace.statistics.position'),
                lambda d: d['actions'][1].update(after='频数'),
                lambda d: d['actions'][4].update(before=1),
                lambda d: d['actions'][5].update(afterRaw='1'),
                lambda d: d['actions'][7].update(label='Other button'),
                lambda d: d['actions'][0].update(issuedUptime=100),
                lambda d: d['actions'][0].pop('observedUptime'),
                lambda d: d.update(saveAsCommand='helper.write'),
                lambda d: d['undoCommand'].update(keys='textbox-undo'),
                lambda d: d['redoCommand'].update(issuedUptime=20),
                lambda d: d['undoControls']['fields']['offset'].update(value='-3'),
                lambda d: d['controlsAfterReopen'][1]['fields']['position'].update(value='原始观测值'),
                lambda d: d['controlsApplied'][0]['fields']['scale'].update(hittable=False),
                lambda d: d['summariesAfterReopen'][2]['fields']['upperWhisker'].update(label='6.5'),
                lambda d: d['summariesAfterReopen'][2]['fields']['upperWhisker'].update(value='6.5'),
                lambda d: d['summariesApplied'][0]['fields']['scale'].update(enabled=False),
            ]
            for index, mutate in enumerate(mutations):
                context['ui'] = deepcopy(good); mutate(context['ui'])
                with self.subTest(index=index), self.assertRaises((RuntimeError, ValueError)):
                    verify(context)

    def test_all_four_native_canvas_receipts_and_negative_probes_are_required(self):
        with TemporaryDirectory() as folder:
            context = self.context(folder)
            good = context['ui']
            mutations = [
                lambda d: d.pop('redoCanvas'),
                lambda d: d['undoCanvas'].update(state='configured'),
                lambda d: d['appliedCanvas']['probes'].pop(),
                lambda d: d['appliedCanvas']['probes'][14].update(x=0),
                lambda d: d['appliedCanvas']['probes'][20].update(observedColors=['orange']),
                lambda d: d['reopenedCanvas']['probes'][6].update(passed=False),
                lambda d: d['redoCanvas'].update(pngSHA256='0' * 64),
                lambda d: d['redoCanvas'].update(canvasFrame=[20, 40, 479, 320]),
                lambda d: d['reopenedCanvas'].update(diagnostics=['missing graph']),
            ]
            for index, mutate in enumerate(mutations):
                context['ui'] = deepcopy(good); mutate(context['ui'])
                with self.subTest(index=index), self.assertRaises((RuntimeError, ValueError)):
                    verify(context)

    def test_original_file_parent_binding_and_actual_final_file_are_required(self):
        with TemporaryDirectory() as folder:
            context = self.context(folder)
            raw = bind(context)
            context['parent']['configurationWorkflow']['evidenceSHA256'] = '0' * 64
            with self.assertRaises(RuntimeError):
                evidence.check_ui(context['ui'], raw, context['parent'], context['directory'],
                                  context['original_path'], context['original_raw'],
                                  context['configured_path'], context['configured_raw'], self.fixed, check_canvas)
            context['configured_path'].write_bytes(b'not-the-native-file')
            with self.assertRaises(RuntimeError):
                verify(context)
            context['configured_path'].write_bytes(context['configured_raw'])
            context['original_path'].write_bytes(b'changed-default-file')
            with self.assertRaises(RuntimeError):
                verify(context)

    def test_configured_geometry_rejects_a_default_or_incomplete_graph(self):
        def scalar(value):
            q = Fraction(value)
            return {'exact': {'_0': {'numerator': str(q.numerator), 'denominator': str(q.denominator)}}}
        for spec in self.fixed['graphs']:
            chart, polygons, segments = evidence.complete_geometry(spec, spec['settings'])
            result = {'kind': 'statistical', 'bounds': self.fixed['viewport'], 'statistical': {
                'source': {'kind': spec['kind'], 'data': [scalar(value) for value in spec['data']],
                           'binWidth': scalar(spec['width'])},
                'chart': {'configuration': {'kind': spec['kind']}, spec['kind']: chart},
                'region': {'polygons': polygons, 'boundary': {'segments': segments}, 'evaluationCount': 0}}}
            evidence.check_graph(result, spec, self.fixed)
            for mutation in ('source', 'segment', 'sampled', 'bounds'):
                damaged = deepcopy(result)
                if mutation == 'source':
                    damaged['statistical']['source']['data'].pop()
                elif mutation == 'segment':
                    damaged['statistical']['region']['boundary']['segments'].pop()
                elif mutation == 'sampled':
                    damaged['statistical']['region']['evaluationCount'] = 1
                else:
                    damaged['bounds'] = {}
                with self.subTest(kind=spec['kind'], mutation=mutation), self.assertRaises((RuntimeError, ValueError)):
                    evidence.check_graph(damaged, spec, self.fixed)

    def test_attachment_transport_preserves_both_ui_files_and_rejects_bad_child_binding(self):
        with TemporaryDirectory() as folder:
            context = self.context(folder)
            raw = bind(context)
            directory = context['directory']
            attachments = directory / 'Attachments'
            attachments.mkdir()
            payloads = {'StatisticalUIResults.json': encoded(context['parent']), evidence.RECEIPT: raw}
            names = [context['parent'][key]['png'] for key in ('beforeSaveCanvas', 'afterReopenCanvas')]
            names += [context['ui'][key]['png'] for key in evidence.CANVAS_KEYS]
            payloads.update({name: (directory / name).read_bytes() for name in names})
            for name in names:
                (directory / name).unlink()
            entry = {'suggestedHumanReadableName': 'AxiomStatisticalEvidence_0_352614E0-44B6-45CB-828E-E28F49291111.json',
                     'exportedFileName': 'packet.json'}
            (attachments / 'manifest.json').write_bytes(encoded([{'testIdentifier': TEST_IDENTIFIER, 'attachments': [entry]}]))

            def packet(files):
                records = [{'name': name, 'base64': base64.b64encode(data).decode(), 'sha256': evidence.sha(data)}
                           for name, data in files.items()]
                (attachments / 'packet.json').write_bytes(encoded({'format': FORMAT, 'version': 1, 'files': records}))

            damaged = deepcopy(context['parent'])
            damaged['configurationWorkflow']['evidenceSHA256'] = '0' * 64
            packet(dict(payloads, **{'StatisticalUIResults.json': encoded(damaged)}))
            with self.assertRaisesRegex(ValueError, 'not bound to its original settings attachment'):
                export_evidence(directory, expected_app=Path('/SyntheticControl.app'))
            wrong = dict(context['parent'], documentPath=str(context['configured_path']))
            packet(dict(payloads, **{'StatisticalUIResults.json': encoded(wrong)}))
            with self.assertRaisesRegex(ValueError, 'another document'):
                export_evidence(directory, expected_app=Path('/SyntheticControl.app'))
            packet(payloads)
            result = export_evidence(directory, expected_app=Path('/SyntheticControl.app'))
            self.assertIn(evidence.RECEIPT, result['files'])
            self.assertEqual(context['original_path'].read_bytes(), context['original_raw'])
            self.assertEqual(context['configured_path'].read_bytes(), context['configured_raw'])
            self.assertEqual((directory / evidence.RECEIPT).read_bytes(), raw)


    def test_actual_point_copy_receipt_rejects_unchanged_clipboard_or_injected_text(self):
        with TemporaryDirectory() as folder:
            directory = Path(folder)
            png, ax = b'synthetic PNG parser control', b'synthetic AX parser control'
            (directory / '09-point-coordinate-selection.png').write_bytes(png)
            (directory / '09-point-coordinate-selection-accessibility.txt').write_bytes(ax)
            text = '(1, 2)'
            good = {'schemaVersion': 1, 'kind': 'axiom-native-point-coordinate-copy',
                    'test': 'testTypedCurvesIntersectionsSaveAndReopen', 'nativeUIExecuted': True, 'status': 'passed',
                    'fieldIdentifier': 'workspace.analysis.point', 'fieldLabel': '平面点，x 等于 1，y 等于 2',
                    'fieldValue': text, 'fieldFrame': [10, 20, 120, 20],
                    'selectionMethod': 'mouse-drag-across-visible-textfield',
                    'selectionStartOffset': [1, 10], 'selectionEndOffset': [119, 10],
                    'copyCommand': 'command-c', 'pasteboardChangeCountBefore': 20, 'pasteboardChangeCountAfter': 21,
                    'copyIssuedUptime': 10, 'observedUptime': 11, 'testWrotePasteboard': False,
                    'selectionCapture': '09-point-coordinate-selection',
                    'selectionPNG_SHA256': evidence.sha(png), 'selectionAX_SHA256': evidence.sha(ax),
                    'copiedText': text, 'copiedBytes': len(text.encode()), 'copiedSHA256': evidence.sha(text.encode())}

            def verify_copy(record):
                raw = encoded(record)
                (directory / 'PointCoordinateCopy.json').write_bytes(raw)
                ui = {'pointInteraction': {'coordinateCopy': {'status': 'passed', 'evidence': 'PointCoordinateCopy.json',
                                                             'evidenceSHA256': evidence.sha(raw)}}}
                return check_point_copy(ui, directory)

            self.assertEqual(verify_copy(good)['copiedText'], text)
            mutations = [
                lambda d: d.update(status='failed'),
                lambda d: d.update(nativeUIExecuted=False),
                lambda d: d.update(pasteboardChangeCountAfter=20),
                lambda d: d.update(pasteboardChangeCountBefore=True),
                lambda d: d.update(testWrotePasteboard=True),
                lambda d: d.update(copiedText='(1,2)'),
                lambda d: d.update(copiedBytes=True),
                lambda d: d.update(copiedSHA256='0' * 64),
                lambda d: d.update(fieldIdentifier='workspace.formula.source'),
                lambda d: d.update(fieldValue='different field'),
                lambda d: d.update(selectionEndOffset=[5, 10]),
                lambda d: d.update(copyCommand='test.setString'),
                lambda d: d.update(observedUptime=0),
                lambda d: d.update(copyIssuedUptime=float('inf')),
                lambda d: d.update(selectionPNG_SHA256='0' * 64),
            ]
            for index, mutate in enumerate(mutations):
                record = deepcopy(good); mutate(record)
                with self.subTest(index=index), self.assertRaises((RuntimeError, ValueError)):
                    verify_copy(record)
            (directory / '09-point-coordinate-selection-accessibility.txt').unlink()
            with self.assertRaises(RuntimeError):
                verify_copy(good)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path)
    args = parser.parse_args()
    before = source_metadata(ROOT)
    result = unittest.TextTestRunner(verbosity=2).run(unittest.defaultTestLoader.loadTestsFromTestCase(StatisticalSettingsControls))
    if source_metadata(ROOT) != before:
        raise RuntimeError('Source changed during synthetic settings controls')
    record = dict(before, testsRun=result.testsRun, failures=len(result.failures), errors=len(result.errors),
                  skipped=len(result.skipped), passed=result.wasSuccessful(),
                  scope='synthetic verifier rejection controls only; no native app or helper execution',
                  nativeUIExecuted=False, swiftCompile='not-run', helperProcesses='not-run',
                  physicalMacAcceptance='pending')
    if args.output:
        if args.output.exists():
            raise RuntimeError('Refusing to replace prior settings control evidence')
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(json.dumps(record, ensure_ascii=False, indent=2) + '\n')
    print('AXIOM_STATISTICAL_SETTINGS_CONTROLS ' + json.dumps(record, ensure_ascii=False))
    return 0 if result.wasSuccessful() else 1


if __name__ == '__main__':
    sys.exit(main())
