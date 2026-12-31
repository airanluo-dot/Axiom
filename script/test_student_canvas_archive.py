#!/usr/bin/env python3
"""Exercise current student validation against immutable Mac output. No UI is launched here."""
from copy import deepcopy
import hashlib
import json
from pathlib import Path
import tempfile
import unittest
import zipfile
from xml.etree import ElementTree as ET

from student_attachments import read_envelope
from verify_native_student_document import check_completed_canvases, check_document, check_curve, digest
from test_student_workflow import check_intersections

EVIDENCE = Path(__file__).resolve().parents[1] / 'Docs/Evidence'
SOURCE = 'cea46e9ae39b9e5369bbc7612ece83d8583f817b'
OUTPUT = EVIDENCE / 'Cloud-Student-cea46e9.zip'
XCRESULTS = EVIDENCE / 'Cloud-Student-cea46e9.xcresults.zip'
PREFIX = 'artifacts/native-student-ui/'


class StudentArchiveTests(unittest.TestCase):
    def test_original_apple_execution_and_damaged_copies(self):
        self.assertEqual(digest(OUTPUT), 'f9c609881fafc2690f485e768e3f891d3e72012cadcf876c4acd1ecf394e4080')
        self.assertEqual(digest(XCRESULTS), '30fc84a3f67f91ecff590643f540852e36c01eb1eb4acdca207e07b4a8f20c54')
        with tempfile.TemporaryDirectory() as name, zipfile.ZipFile(OUTPUT) as output, zipfile.ZipFile(XCRESULTS) as tests:
            folder = Path(name)
            for member in tests.namelist():
                path = Path(member)
                if path.parent == Path('Attachments') and path.suffix == '.json':
                    (folder / path.name).write_bytes(tests.read(member))
            self.assertEqual((folder / 'manifest.json').read_bytes(), output.read(PREFIX+'Attachments/manifest.json'))
            files, ledger = read_envelope(folder)
            self.assertEqual(len(files), 18)
            for filename, data in files.items():
                self.assertEqual(data, output.read(PREFIX + filename))
                if filename.endswith('.png'):
                    (folder / filename).write_bytes(data)
            receipt = json.loads(output.read(PREFIX+'NativeStudentUIResults.json'))
            recorded = receipt['attachmentLedger']
            self.assertEqual({k: ledger[k] for k in recorded}, recorded)
            self.assertTrue(receipt['passed'])
            self.assertEqual(receipt['sourceCommit'], SOURCE)
            self.assertEqual(receipt['xcresultSummary']['passedTests'], 1)
            self.assertEqual(receipt['xcresultSummary']['totalTestCount'], 1)
            readback = json.loads(output.read(PREFIX+'ReadbackResults.json'))
            self.assertTrue(readback['passed'] and readback['crossProtocolResultsEqual'])
            self.assertEqual(readback['sourceCommit'], SOURCE)
            self.assertEqual(readback['sourceFingerprint'], receipt['sourceFingerprint'])
            for binary in ['axiom', 'axiom-mcp']:
                self.assertEqual(readback['binarySHA256'][binary], receipt['binarySHA256'][binary])
            original = output.read(PREFIX+'Documents/StudentWorkflow.axiom')
            file_hash = hashlib.sha256(original).hexdigest()
            self.assertEqual(file_hash, readback['documentSHA256Before'])
            self.assertEqual(file_hash, readback['documentSHA256After'])
            for protocol in ('CLI', 'MCP'):
                values = readback['protocols'][protocol]
                check_document(values['document'])
                self.assertEqual(json.loads(original), values['document'])
                self.assertEqual(check_intersections(values['analysis']), values['intersectionCheck'])
                self.assertEqual(len(values['graphs']), 2)
                for index, graph in enumerate(values['graphs']):
                    self.assertEqual(check_curve(graph['result'], index), graph['check'])
            ui = json.loads(files['UIResults.json'])
            images = check_completed_canvases(ui, folder, file_hash)
            self.assertEqual(images[0]['sha256'], images[1]['sha256'])
            for field, bad in [('status', 'failed'), ('completedSteps', []), ('savedDocumentSHA256', '0'*64),
                               ('intersectionLabelsBeforeSave', []), ('canvasPNGHashesEqual', False)]:
                with self.subTest(field=field), self.assertRaises(RuntimeError):
                    check_completed_canvases(dict(ui, **{field: bad}), folder, file_hash)
            for field, bad in [('pixelWidth', 487), ('png', '02-canvas-before-save.png'),
                               ('diagnosticFrame', [0, 315, 532, 38]), ('probes', []), ('viewport', [0, 1, 0, 1])]:
                altered = deepcopy(ui)
                altered['afterReopenCanvas'][field] = bad
                with self.subTest(field=field), self.assertRaises(RuntimeError):
                    check_completed_canvases(altered, folder, file_hash)
            (folder / images[0]['name']).write_bytes(b'')
            with self.assertRaises(RuntimeError):
                check_completed_canvases(ui, folder, file_hash)


    def test_two_window_archive_and_original_file_identity(self):
        compact = EVIDENCE / 'Cloud-Student-7fc342f.zip'
        expected = json.loads((EVIDENCE / 'NativeMultiwindow-7fc342f.json').read_text())
        self.assertEqual(digest(compact), expected['primaryArtifact']['sha256'])
        with tempfile.TemporaryDirectory() as name, zipfile.ZipFile(compact) as bundle:
            root = Path(name)
            for member in bundle.namelist():
                path = Path(member)
                if path.parent == Path(PREFIX+'Attachments') and path.suffix == '.json':
                    (root / path.name).write_bytes(bundle.read(member))
            files, ledger = read_envelope(root)
            self.assertEqual(len(files), 27)
            for filename, data in files.items():
                self.assertEqual(data, bundle.read(PREFIX+filename))
                if filename.endswith('.png'):
                    (root / filename).write_bytes(data)
            native = json.loads(bundle.read(PREFIX+'NativeStudentUIResults.json'))
            readback = json.loads(bundle.read(PREFIX+'ReadbackResults.json'))
            for source in (native, readback):
                self.assertEqual(source['sourceCommit'], expected['sourceCommit'])
                self.assertEqual(source['sourceFingerprint'], expected['sourceFingerprint'])
                self.assertTrue(source['passed'])
                self.assertFalse(source['verificationIssues'])
            self.assertEqual(native['attachmentLedger'], ledger)
            self.assertEqual(native['xcresultSummary']['passedTests'], 1)
            self.assertEqual(native['xcresultSummary']['totalTestCount'], 1)
            suite = ET.fromstring(bundle.read('artifacts/native-source/tests-swift-testing.xml'))
            self.assertFalse(any(suite.findall('.//'+tag) for tag in ('failure', 'error', 'skipped')))
            self.assertCountEqual([t.attrib['name'].removesuffix('()') for t in suite.findall('.//testcase')],
                                  expected['nativeComponentTests']['names'])
            ui = json.loads(files['UIResults.json'])
            first = bundle.read(PREFIX+'Documents/StudentWorkflow.axiom')
            other = bundle.read(PREFIX+'Documents/IndependentWorkspace.axiom')
            first_hash = hashlib.sha256(first).hexdigest()
            other_hash = hashlib.sha256(other).hexdigest()
            self.assertEqual(len(check_completed_canvases(ui, root, first_hash)), 3)
            window = ui['independentWindow']
            self.assertEqual(window['documentSHA256'], other_hash)
            self.assertEqual(window['originalDocumentSHA256After'], first_hash)
            self.assertEqual(window['sidebarCounts'], [1, 2, 1, 2])
            self.assertEqual(window['computedResult'], '5')
            self.assertEqual(window['simultaneousDocumentWindows'], 2)
            self.assertNotEqual(window['originalTitle'], window['independentTitle'])
            original, second = json.loads(first), json.loads(other)
            check_document(original)
            self.assertNotEqual(original['id'], second['id'])
            self.assertEqual([b['source'] for b in second['blocks']], ['2+3', ''])
            self.assertEqual(len({b['id'] for doc in (original, second) for b in doc['blocks']}), 4)
            for protocol in ('CLI', 'MCP'):
                values = readback['protocols'][protocol]
                self.assertEqual(values['document'], original)
                self.assertEqual(values['independentDocument'], second)
                self.assertEqual(values['independentDocumentSHA256'], other_hash)
                self.assertEqual(check_intersections(values['analysis']), values['intersectionCheck'])
                self.assertEqual(len(values['graphs']), 2)
                for index, graph in enumerate(values['graphs']):
                    self.assertEqual(check_curve(graph['result'], index), graph['check'])


if __name__ == '__main__':
    unittest.main()
