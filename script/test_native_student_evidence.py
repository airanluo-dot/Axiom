#!/usr/bin/env python3
"""Synthetic byte-transport controls only. No product or native UI is executed."""
import base64
import copy
import hashlib
import json
from pathlib import Path
import sys
import tempfile
import unittest

from extract_native_student_evidence import (
    ATTACHMENT_NAME, DOCUMENT_PATH, TEST_IDENTIFIER, TEST_NAME,
    extract_exported_evidence, verify_ui_document_binding,
)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def record(path, data):
    return {'path': path, 'bytes': len(data), 'sha256': sha(data),
            'base64': base64.b64encode(data).decode('ascii')}


class SyntheticFixture:
    def __init__(self, output, status='passed', include_document=True):
        self.output = output
        self.attachments = output/'Attachments'
        self.attachments.mkdir(parents=True)
        (output/'Documents').mkdir()
        self.document = b'{"synthetic":"transport control; not a product workspace"}\n'
        self.before_png = b'synthetic-before-image-bytes; no actual screenshot'
        self.after_png = b'synthetic-after-image-bytes; no actual screenshot'
        self.ui = {
            'schemaVersion': 1, 'test': TEST_NAME, 'status': status,
            'nativeUIExecuted': status != 'running',
            'appPath': '/Applications/Axiom.app',
            'documentPath': '/private/var/tmp/AxiomStudentUI-synthetic/' + DOCUMENT_PATH,
        }
        if include_document:
            self.ui.update(savedDocumentSHA256=sha(self.document),
                           reopenedDocumentSHA256=sha(self.document))
            self.ui['beforeSaveCanvas'] = {
                'png': '02-canvas-before-save.png', 'pngSHA256': sha(self.before_png)}
            self.ui['afterReopenCanvas'] = {
                'png': '06-canvas-after-reopen.png', 'pngSHA256': sha(self.after_png)}
        self.archive = {
            'schemaVersion': 1, 'kind': 'axiom-native-ui-evidence',
            'testIdentifier': TEST_IDENTIFIER,
            'evidenceDirectory': '/private/var/tmp/AxiomStudentUI-synthetic',
            'files': [],
        }
        self.replace_ui()
        if include_document:
            self.archive['files'].extend([
                record(DOCUMENT_PATH, self.document),
                record('02-canvas-before-save.png', self.before_png),
                record('06-canvas-after-reopen.png', self.after_png),
            ])
        self.manifest = [{
            'testIdentifier': TEST_IDENTIFIER,
            'attachments': [{
                'suggestedHumanReadableName': ATTACHMENT_NAME + '.json',
                'exportedFileName': 'synthetic-evidence.json',
            }],
        }]

    def replace_ui(self):
        # Deliberately use indentation and a final newline to prove exact bytes,
        # rather than merely matching decoded JSON objects.
        data = (json.dumps(self.ui, ensure_ascii=False, indent=3)+'\n').encode()
        self.archive['files'] = [item for item in self.archive['files']
                                 if item['path'] != 'UIResults.json']
        self.archive['files'].insert(0, record('UIResults.json', data))

    def persist(self):
        (self.attachments/'manifest.json').write_text(json.dumps(self.manifest))
        (self.attachments/'synthetic-evidence.json').write_text(json.dumps(self.archive))

    def extract(self):
        self.persist()
        return extract_exported_evidence(
            self.attachments, self.output, expected_app='/Applications/Axiom.app')


class StudentEvidenceTransportTests(unittest.TestCase):
    def fixture(self, **options):
        temporary = tempfile.TemporaryDirectory(prefix='axiom-synthetic-ui-transport-')
        self.addCleanup(temporary.cleanup)
        return SyntheticFixture(Path(temporary.name)/'output', **options)

    def test_exact_bytes_and_original_path_remain_bound(self):
        fixture = self.fixture()
        result = fixture.extract()
        ui_path = fixture.output/'UIResults.json'
        original_ui = base64.b64decode(fixture.archive['files'][0]['base64'])
        self.assertEqual(ui_path.read_bytes(), original_ui)
        self.assertEqual((fixture.output/DOCUMENT_PATH).read_bytes(), fixture.document)
        self.assertEqual((fixture.output/'02-canvas-before-save.png').read_bytes(), fixture.before_png)
        self.assertEqual((fixture.output/'06-canvas-after-reopen.png').read_bytes(), fixture.after_png)
        self.assertTrue(result['transportValidated'])
        self.assertNotIn('passed', result)
        self.assertIn('not a native UI acceptance result', result['scope'])
        binding = verify_ui_document_binding(fixture.output/DOCUMENT_PATH, ui_path, fixture.ui)
        self.assertEqual(binding['mode'], 'xcresult-exported-ui-file')
        self.assertEqual(binding['originalDocumentPath'], fixture.ui['documentPath'])
        self.assertFalse(binding['productDocumentCreatedByExporter'])

    def test_running_or_failed_receipt_never_manufactures_a_document(self):
        for status in ('running', 'failed'):
            with self.subTest(status=status):
                fixture = self.fixture(status=status, include_document=False)
                result = fixture.extract()
                self.assertEqual(result['nativeUIStatus'], status)
                self.assertFalse((fixture.output/DOCUMENT_PATH).exists())
                self.assertEqual(json.loads((fixture.output/'UIResults.json').read_text()), fixture.ui)

    def test_missing_receipt_or_passed_document_is_rejected(self):
        for missing in ('UIResults.json', DOCUMENT_PATH):
            with self.subTest(missing=missing):
                fixture = self.fixture()
                fixture.archive['files'] = [item for item in fixture.archive['files']
                                            if item['path'] != missing]
                with self.assertRaises(RuntimeError):
                    fixture.extract()
                self.assertFalse((fixture.output/'UIResults.json').exists())

    def test_base64_byte_count_and_hash_corruption_are_rejected_before_copy(self):
        for field, value in (('base64', '%%%'), ('bytes', 1),
                             ('sha256', '0'*64), ('bytes', 33*1024*1024)):
            with self.subTest(field=field, value=value):
                fixture = self.fixture()
                fixture.archive['files'][0][field] = value
                with self.assertRaises(RuntimeError):
                    fixture.extract()
                self.assertFalse((fixture.output/'UIResults.json').exists())

    def test_unexpected_paths_duplicates_and_symlink_destinations_are_rejected(self):
        for mutation in ('path', 'duplicate', 'symlink'):
            with self.subTest(mutation=mutation):
                fixture = self.fixture()
                if mutation == 'path':
                    fixture.archive['files'][0]['path'] = '../UIResults.json'
                elif mutation == 'duplicate':
                    fixture.archive['files'].append(copy.deepcopy(fixture.archive['files'][0]))
                else:
                    outside = fixture.output.parent/'outside'
                    outside.mkdir()
                    (fixture.output/'Documents').rmdir()
                    (fixture.output/'Documents').symlink_to(outside, target_is_directory=True)
                with self.assertRaises(RuntimeError):
                    fixture.extract()
                self.assertFalse((fixture.output/'UIResults.json').exists())

    def test_actual_xcode_name_decoration_preserves_the_original_receipt(self):
        fixture = self.fixture(status='failed', include_document=False)
        fixture.manifest[0]['attachments'][0]['suggestedHumanReadableName'] = (
            'AxiomStudentUIEvidence_0_2DA54A41-0F16-4084-ABEE-6AF34134E465.json')
        original = base64.b64decode(fixture.archive['files'][0]['base64'])
        result = fixture.extract()
        self.assertEqual((fixture.output/'UIResults.json').read_bytes(), original)
        self.assertEqual(result['nativeUIStatus'], 'failed')
        self.assertNotIn('passed', result)
        self.assertFalse((fixture.output/DOCUMENT_PATH).exists())

    def test_unrelated_name_prefixes_do_not_become_evidence(self):
        for name in (ATTACHMENT_NAME + '-another-test.json',
                     ATTACHMENT_NAME + '_0_not-a-uuid.json',
                     ATTACHMENT_NAME + '_0_2DA54A41-0F16-4084-ABEE-6AF34134E465.json.backup'):
            with self.subTest(name=name):
                fixture = self.fixture()
                fixture.manifest[0]['attachments'][0]['suggestedHumanReadableName'] = name
                with self.assertRaises(RuntimeError):
                    fixture.extract()
                self.assertFalse((fixture.output/'UIResults.json').exists())

    def test_wrong_test_duplicate_archive_and_exported_path_are_rejected(self):
        for mutation in ('test', 'duplicate', 'missing', 'filename'):
            with self.subTest(mutation=mutation):
                fixture = self.fixture()
                if mutation == 'test':
                    fixture.manifest[0]['testIdentifier'] = 'Unrelated/test()'
                elif mutation == 'duplicate':
                    fixture.manifest[0]['attachments'].append(
                        copy.deepcopy(fixture.manifest[0]['attachments'][0]))
                elif mutation == 'missing':
                    fixture.manifest[0]['attachments'] = []
                else:
                    fixture.manifest[0]['attachments'][0]['exportedFileName'] = '../synthetic-evidence.json'
                with self.assertRaises(RuntimeError):
                    fixture.extract()

    def test_original_path_application_and_saved_hash_must_match(self):
        for key, value in (('documentPath', '/private/var/tmp/another.axiom'),
                           ('appPath', '/Applications/Another.app'),
                           ('savedDocumentSHA256', 'f'*64)):
            with self.subTest(key=key):
                fixture = self.fixture()
                fixture.ui[key] = value
                fixture.replace_ui()
                with self.assertRaises(RuntimeError):
                    fixture.extract()

    def test_existing_evidence_is_never_replaced(self):
        fixture = self.fixture()
        existing = fixture.output/'UIResults.json'
        existing.write_bytes(b'previous evidence')
        with self.assertRaises(RuntimeError):
            fixture.extract()
        self.assertEqual(existing.read_bytes(), b'previous evidence')
        self.assertFalse((fixture.output/DOCUMENT_PATH).exists())

    def test_binding_rechecks_document_receipt_and_original_attachment(self):
        for mutation in ('document', 'receipt', 'attachment'):
            with self.subTest(mutation=mutation):
                fixture = self.fixture()
                fixture.extract()
                ui_path = fixture.output/'UIResults.json'
                if mutation == 'document':
                    (fixture.output/DOCUMENT_PATH).write_bytes(b'substituted document')
                elif mutation == 'receipt':
                    # JSON remains semantically equal; rewriting source bytes is still invalid.
                    ui_path.write_text(json.dumps(fixture.ui))
                else:
                    (fixture.attachments/'synthetic-evidence.json').unlink()
                with self.assertRaises(RuntimeError):
                    verify_ui_document_binding(fixture.output/DOCUMENT_PATH, ui_path, fixture.ui)

    def test_direct_original_path_remains_supported(self):
        fixture = self.fixture()
        original = fixture.output/DOCUMENT_PATH
        original.write_bytes(fixture.document)
        ui = dict(fixture.ui, documentPath=str(original))
        result = verify_ui_document_binding(original, fixture.output/'UIResults.json', ui)
        self.assertEqual(result['mode'], 'original-ui-save-path')


if __name__ == '__main__':
    suite = unittest.defaultTestLoader.loadTestsFromTestCase(StudentEvidenceTransportTests)
    result = unittest.TextTestRunner(verbosity=2).run(suite)
    print(json.dumps({
        'kind': 'synthetic-xctest-attachment-transport',
        'testsRun': result.testsRun,
        'failures': len(result.failures), 'errors': len(result.errors),
        'passed': result.wasSuccessful(),
        'nativeUIExecuted': False,
        'scope': 'Synthetic transport and binding controls only; no application, UI, image rendering or product calculation executed.',
    }))
    sys.exit(0 if result.wasSuccessful() else 1)
