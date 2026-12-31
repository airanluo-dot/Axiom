#!/usr/bin/env python3
"""Portable rejection controls for statistical UI evidence, not UI execution.

All documents, PNG headers and receipts constructed below are synthetic test
inputs in a temporary directory. No app/helper is launched; no native rendering,
document save, accessibility or Finder success is claimed.
"""
import argparse
import base64
from copy import deepcopy
import hashlib
import json
from pathlib import Path
import struct
import sys
from tempfile import TemporaryDirectory
import unittest

from native_statistical_settings_evidence import SUMMARY_TITLES, check_summary_field
from statistical_attachments import export_evidence, FORMAT, TEST_IDENTIFIER, TEST_NAME
from test_native_student_ui import check_native_summary, check_configuration
from verify_native_statistical_document import reference, check_document, check_canvas, check_ui, check_graph, COMPLETED_STEPS
from verify_native_student_document import source_metadata

ROOT = Path(__file__).resolve().parents[1]


def synthetic_document(fixed):
    return {'schemaVersion': 1, 'mode': 'learning', 'settings': dict(fixed['viewport']),
            'blocks': [{'id': str(index+1), 'title': item['title'], 'source': item['source'],
                        'kind': 'plot2D', 'enabled': True,
                        'style': {'color': item['color'], 'lineWidth': 2, 'opacity': 1}}
                       for index, item in enumerate(fixed['graphs'])]}


def synthetic_canvas(fixed, directory, name):
    # Deliberately a header-only parser control, not an image or native evidence.
    raw = b'\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR' + struct.pack('>II', 400, 320)
    (directory/name).write_bytes(raw)
    probes = []
    for item in fixed['probes']:
        probe = dict(item)
        probe.update(pixelX=int((item['x']+10)/20*400+0.5), pixelY=int((10-item['y'])/20*320+0.5),
                     radiusPixels=2, passed=True,
                     observedColors=[] if item['expectedColor'] == 'none' else [item['expectedColor']])
        probes.append(probe)
    return {'passed': True, 'png': name, 'pngSHA256': hashlib.sha256(raw).hexdigest(),
            'pixelWidth': 400, 'pixelHeight': 320, 'canvasFrame': [20, 40, 400, 320],
            'viewport': [-10, 10, -10, 10], 'diagnostics': [], 'probes': probes}


def synthetic_ui(fixed, directory):
    document = directory/'StatisticalWorkflow.axiom'
    raw = json.dumps(synthetic_document(fixed)).encode()
    document.write_bytes(raw)
    checksum = hashlib.sha256(raw).hexdigest()
    summaries = []
    for graph in fixed['graphs']:
        summaries.append({'status': 'passed', 'fields': {
            key: {'identifier': 'workspace.analysis.statistical.'+key, 'label': SUMMARY_TITLES[key], 'value': value, 'hittable': True, 'enabled': True}
            for key, value in graph['inspector'].items()}})
    ui = {'schemaVersion': 1, 'test': TEST_NAME, 'nativeUIExecuted': True, 'status': 'passed',
          'currentStep': 'complete', 'completedSteps': list(COMPLETED_STEPS), 'documentPath': str(document.resolve()),
          'savedDocumentSHA256': checksum, 'reopenedDocumentSHA256': checksum,
          'savedDocumentBytes': len(raw), 'reopenedDocumentBytes': len(raw),
          'inputs': [{'title': item['title'], 'source': item['source']} for item in fixed['graphs']],
          'inspectorBeforeSave': deepcopy(summaries), 'inspectorAfterReopen': deepcopy(summaries),
          'beforeSaveCanvas': synthetic_canvas(fixed, directory, 'stat02-canvas-before-save.png'),
          'afterReopenCanvas': synthetic_canvas(fixed, directory, 'stat06-canvas-after-reopen.png')}
    stems = ['stat00-empty-workspace', 'stat03-location', 'stat03-system-save-panel',
             'stat04-location', 'stat04-system-open-panel']
    stems += ['stat01-input-'+str(i) for i in range(1,4)] + ['stat05-reopened-'+str(i) for i in range(1,4)]
    for stem in stems:
        for suffix in ('.png', '-accessibility.txt'):
            (directory/(stem+suffix)).write_bytes(b'synthetic control, not UI evidence')
    return ui, document, raw


class StatisticalUIControls(unittest.TestCase):
    def setUp(self):
        self.fixed = reference()

    def test_two_real_cases_are_required_by_the_summary_gate(self):
        good = {'result': 'Passed', 'totalTestCount': 2, 'passedTests': 2, 'failedTests': 0,
                'skippedTests': 0, 'expectedFailures': 0}
        check_native_summary(good)
        for key, values in {'result':['Failed',None], 'totalTestCount':[0,1,3,True,2.0],
                            'passedTests':[0,1,3], 'failedTests':[1], 'skippedTests':[1],
                            'expectedFailures':[1], 'testFailures':[[{'failureText':'original failure'}],None]}.items():
            for value in values:
                with self.subTest(key=key,value=value), self.assertRaises(RuntimeError):
                    check_native_summary(dict(good, **{key:value}))
        for key in good:
            damaged = dict(good)
            damaged.pop(key)
            with self.subTest(missing=key), self.assertRaises(RuntimeError):
                check_native_summary(damaged)

    def test_project_declares_two_cases_without_portable_ui_execution(self):
        result = check_configuration()
        self.assertTrue(result['passed'])
        self.assertEqual(result['nativeUI'], 'not-run')
        self.assertEqual(result['macOSCompile'], 'not-run')

    def test_original_statistical_sources_styles_and_viewport_are_required(self):
        good = synthetic_document(self.fixed)
        check_document(good, self.fixed)
        mutations = [
            lambda d: d['blocks'][0].update(source='histogram([1],1)'),
            lambda d: d['blocks'][1].update(enabled=False),
            lambda d: d['blocks'][2].update(id=d['blocks'][0]['id']),
            lambda d: d['blocks'][0]['style'].update(color='#FF9500'),
            lambda d: d['blocks'][0].update(statisticalPlot={'scale':'relative'}),
            lambda d: d['settings'].update(yMin=0),
            lambda d: d.update(mode='professional'),
            lambda d: d['blocks'].pop(),
        ]
        for index, mutate in enumerate(mutations):
            damaged = deepcopy(good); mutate(damaged)
            with self.subTest(index=index), self.assertRaises(RuntimeError):
                check_document(damaged, self.fixed)

    def test_function_or_empty_routes_cannot_replace_statistical_geometry(self):
        for value in ({'kind':'curve','bounds':self.fixed['viewport']}, {'kind':'statistical','bounds':self.fixed['viewport']},
                      {'kind':'statistical','bounds':{},'statistical':{}}):
            with self.subTest(value=value), self.assertRaises(RuntimeError):
                check_graph(value, self.fixed['graphs'][0], self.fixed)

    def test_canvas_binding_rejects_removed_relocated_or_recolored_probes(self):
        with TemporaryDirectory() as work:
            folder = Path(work)
            good = synthetic_canvas(self.fixed, folder, 'stat02-canvas-before-save.png')
            check_canvas(good, good['png'], folder, self.fixed)
            mutations = [
                lambda d: d['probes'].pop(),
                lambda d: d['probes'][0].update(x=-6),
                lambda d: d['probes'][0].update(pixelY=999),
                lambda d: d['probes'][0].update(radiusPixels=30),
                lambda d: d['probes'][0].update(expectedColor='orange',observedColors=['orange']),
                lambda d: d['probes'][0].update(observedColors=[]),
                lambda d: d['probes'][-1].update(observedColors=['purple']),
                lambda d: d['probes'][0].update(passed=False),
                lambda d: d.update(diagnostics=['hidden error']),
                lambda d: d.update(pixelWidth=401),
                lambda d: d.update(canvasFrame=[20,40,200,320]),
                lambda d: d.update(pngSHA256='0'*64),
                lambda d: d.update(viewport=[-10,10,0,20]),
            ]
            for index, mutate in enumerate(mutations):
                damaged = deepcopy(good); mutate(damaged)
                with self.subTest(index=index), self.assertRaises(RuntimeError):
                    check_canvas(damaged, good['png'], folder, self.fixed)
            (folder/good['png']).write_bytes(b'tampered')
            with self.assertRaises(RuntimeError):
                check_canvas(good, good['png'], folder, self.fixed)

    def test_quantity_name_and_string_value_have_distinct_accessibility_roles(self):
        field = {'identifier': 'workspace.analysis.statistical.binCount',
                 'label': '分组数', 'value': '5', 'hittable': True, 'enabled': True}
        check_summary_field(field, 'binCount', '5')
        for delta in ({'label': '', 'enabled': False}, {'label': '5', 'value': ''},
                      {'label': '5', 'value': '分组数'}, {'value': 5}, {'value': '4'},
                      {'label': '观测值'}, {'enabled': False}, {'hittable': False}):
            with self.subTest(delta=delta), self.assertRaises(RuntimeError):
                check_summary_field(dict(field, **delta), 'binCount', '5')

    def test_complete_receipt_requires_real_binding_and_each_visible_summary(self):
        with TemporaryDirectory() as work:
            folder = Path(work)
            good, document, raw = synthetic_ui(self.fixed, folder)
            result = check_ui(good, folder, document, raw, self.fixed)
            self.assertEqual(result['actualNativePixelProbes'], 82)
            mutations = [
                lambda d: d.update(nativeUIExecuted=False),
                lambda d: d.update(status='running'),
                lambda d: d.update(completedSteps=[]),
                lambda d: d.update(documentPath='/other.axiom'),
                lambda d: d.update(reopenedDocumentSHA256='0'*64),
                lambda d: d['inputs'][0].update(source='different'),
                lambda d: d['inspectorAfterReopen'].pop(),
                lambda d: d['inspectorAfterReopen'][2]['fields']['outlierCount'].update(label='0'),
                lambda d: d['inspectorBeforeSave'][0]['fields']['count'].update(hittable=False),
                lambda d: d['inspectorBeforeSave'][0]['fields']['binCount'].update(value='4'),
                lambda d: d['inspectorAfterReopen'][2]['fields']['outlierCount'].update(value='0'),
            ]
            for index, mutate in enumerate(mutations):
                damaged = deepcopy(good); mutate(damaged)
                with self.subTest(index=index), self.assertRaises(RuntimeError):
                    check_ui(damaged, folder, document, raw, self.fixed)
            (folder/'stat03-system-save-panel-accessibility.txt').unlink()
            with self.assertRaises(RuntimeError):
                check_ui(good, folder, document, raw, self.fixed)

    def test_statistical_transport_cannot_cross_test_identity_or_write_documents(self):
        with TemporaryDirectory() as work:
            folder = Path(work); attachments = folder/'Attachments'; attachments.mkdir()
            payload = json.dumps({'test':TEST_NAME,'status':'transport-control'}).encode()
            record = {'name':'StatisticalUIResults.json','base64':base64.b64encode(payload).decode(),
                      'sha256':hashlib.sha256(payload).hexdigest()}
            entry = {'suggestedHumanReadableName':'AxiomStatisticalEvidence_0_352614E0-44B6-45CB-828E-E28F49291111.json',
                     'exportedFileName':'packet.json'}

            def write(records, identity=TEST_IDENTIFIER, entries=None):
                (attachments/'manifest.json').write_text(json.dumps([{'testIdentifier':identity,
                    'attachments':[entry] if entries is None else entries}]))
                (attachments/'packet.json').write_text(json.dumps({'format':FORMAT,'version':1,'files':records}))

            for records, identity, entries in [
                ([record], 'StudentWorkflowUITests/testTypedCurvesIntersectionsSaveAndReopen()', None),
                ([record], TEST_IDENTIFIER, []), ([record], TEST_IDENTIFIER, [entry,entry]),
                ([record], TEST_IDENTIFIER, [dict(entry,exportedFileName='../packet.json')]),
                ([record], TEST_IDENTIFIER, [dict(entry,suggestedHumanReadableName='AxiomStatisticalEvidence-other')]),
                ([dict(record,name='Documents/StatisticalWorkflow.axiom')],TEST_IDENTIFIER,None),
                ([dict(record,name='../elsewhere.json')],TEST_IDENTIFIER,None),
                ([dict(record,sha256='0'*64)],TEST_IDENTIFIER,None),
                ([dict(record,base64='!!')],TEST_IDENTIFIER,None),
                ([record,record],TEST_IDENTIFIER,None), ([],TEST_IDENTIFIER,None),
            ]:
                write(records, identity, entries)
                with self.subTest(records=records, identity=identity), self.assertRaises((RuntimeError,ValueError)):
                    export_evidence(folder)
                self.assertFalse((folder/'StatisticalUIResults.json').exists())
                self.assertFalse((folder/'Documents').exists())
            write([record])
            with self.assertRaises(ValueError):
                export_evidence(folder, expected_app=Path('/Axiom.app'))
            ledger = export_evidence(folder)
            self.assertEqual(ledger['testIdentifier'], TEST_IDENTIFIER)
            self.assertEqual((folder/'StatisticalUIResults.json').read_bytes(),payload)
            self.assertFalse((folder/'Documents').exists())
            with self.assertRaises(ValueError):
                export_evidence(folder)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path)
    args = parser.parse_args()
    before = source_metadata(ROOT)
    result = unittest.TextTestRunner(verbosity=2).run(unittest.defaultTestLoader.loadTestsFromTestCase(StatisticalUIControls))
    after = source_metadata(ROOT)
    if before != after:
        raise RuntimeError('Source changed during portable evidence controls')
    record = dict(before, testsRun=result.testsRun, failures=len(result.failures), errors=len(result.errors),
                  skipped=len(result.skipped), passed=result.wasSuccessful(),
                  scope='portable rejection controls using synthetic inputs only',
                  nativeUIExecuted=False, swiftCompile='not-run', helperProcesses='not-run',
                  physicalMacAcceptance='pending')
    if args.output:
        if args.output.exists():
            raise RuntimeError('Refusing to replace prior control evidence')
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(json.dumps(record,ensure_ascii=False,indent=2)+'\n')
    print('AXIOM_STATISTICAL_UI_CONTROLS '+json.dumps(record,ensure_ascii=False))
    return 0 if result.wasSuccessful() else 1


if __name__ == '__main__':
    sys.exit(main())
