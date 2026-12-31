#!/usr/bin/env python3
"""In-memory Finder evidence-validator controls; no UI, workspace or pasteboard writes."""
import argparse
import base64
from copy import deepcopy
import hashlib
import json
from pathlib import Path
import platform
import tempfile
import unittest

import verify_native_finder_evidence as verifier
from test_document_file_cleanup import RecordingResult
from verify_native_student_document import source_metadata, digest

ROOT = Path(__file__).resolve().parents[1]


def fixture():
    """Diagnostic records only. These are not native results or a document file."""
    path = '/synthetic-run/Documents/StudentWorkflow.axiom'
    uri = 'file://' + path
    marker = b'Only an in-memory validator identity marker; no workspace is generated.'
    file = {'path': path, 'resolvedPath': path, 'device': '1', 'inode': '2',
            'bytes': len(marker), 'sha256': verifier.sha256(marker),
            'documentID': 'synthetic-document-id', 'revision': 'synthetic-revision'}
    expected = {'appPath': '/synthetic-run/dist/Axiom.app', 'resolvedAppPath': '/synthetic-run/dist/Axiom.app',
                'executablePath': '/synthetic-run/dist/Axiom.app/Contents/MacOS/Axiom',
                'documentPath': path, 'fileURL': uri, 'file': file, 'studentReceiptSHA256': 'a' * 64}
    app = {'bundleIdentifier': 'io.github.airanluo-dot.Axiom', 'bundlePath': expected['appPath'],
           'resolvedBundlePath': expected['resolvedAppPath'], 'executablePath': expected['executablePath'],
           'processID': 123, 'frontmost': True}
    target = {'hittable': True, 'frame': [1, 2, 120, 20], 'label': 'StudentWorkflow.axiom',
              'identifier': 'synthetic-bound-file', 'title': 'StudentWorkflow.axiom', 'selected': True}
    selected = []
    for stage, issued in [('revealed', 2), ('before-double-click', 5), ('reopened-document', 10)]:
        selected.append({
            'stage': stage, 'method': 'finder-command-c-public.file-url', 'finderForeground': True,
            'testWrotePasteboard': False, 'pasteboardChangeCountBefore': 1,
            'pasteboardChangeCountAfter': 2, 'itemCount': 1, 'fileURLCount': 1,
            'pasteboardTypes': ['public.file-url'], 'fileURL': uri, 'standardizedFileURL': uri,
            'copiedURLStringBytes': len(uri.encode()), 'copiedURLStringSHA256': verifier.sha256(uri.encode()),
            'file': deepcopy(file), 'copyIssuedUptime': issued, 'observedUptime': issued + 0.5,
            'selectionMethod': 'singleClick-on-bound-finder-target',
            'selectionIssuedUptime': issued - 0.4, 'selectionCompletedUptime': issued - 0.2,
            'selectionTargetBefore': deepcopy(target), 'selectionTarget': deepcopy(target),
        })
    receipt = {
        'schemaVersion': 1, 'kind': 'axiom-native-finder-workflow', 'test': verifier.TEST_NAME,
        'testIdentifier': verifier.TEST_IDENTIFIER, 'status': 'passed', 'nativeUIExecuted': True,
        'currentStep': 'complete', 'appPath': expected['appPath'], 'documentPath': path,
        'studentReceiptSHA256': expected['studentReceiptSHA256'], 'inputOrigin': 'existing-original-student-ui-save',
        'testWroteDocument': False, 'testWrotePasteboard': False, 'defaultAssociationModified': False,
        'beforeFile': deepcopy(file), 'afterFile': deepcopy(file), 'completedSteps': verifier.COMPLETED_STEPS[:],
        'setupOpenMethod': 'command-o/system-open-panel/setup-only', 'savedWindowClosed': True,
        'unsavedMenu': {'exists': True, 'enabled': False, 'identifier': 'workspace.reveal-in-finder'},
        'savedMenu': {'exists': True, 'enabled': True, 'identifier': 'workspace.reveal-in-finder'},
        'initialApp': deepcopy(app), 'reopenedApp': deepcopy(app),
        'actions': [
            {'stage': 'reveal-to-finder', 'method': 'native-file-menu', 'issuedUptime': 1},
            {'stage': 'close-axiom-window', 'method': 'command-w', 'issuedUptime': 4},
            {'stage': 'finder-double-click', 'method': 'doubleClick', 'issuedUptime': 7},
            {'stage': 'reveal-opened-document-again', 'method': 'native-file-menu', 'issuedUptime': 9},
        ],
        'doubleClick': {'method': 'doubleClick', 'finderForeground': True, 'issuedUptime': 6,
                        'target': deepcopy(target)},
        'selections': selected,
        'observedSources': [{'title': title, 'source': source}
                            for title, source in zip(verifier.TITLES, verifier.EXPRESSIONS)],
        'intersectionLabels': verifier.INTERSECTIONS[:], 'canvasLabel': '二维数学图像，2 个图形分量',
        'physicalMacAcceptance': 'pending', 'fullVisualReview': 'pending',
    }
    # Only payload signatures are relevant to transport controls; this is not
    # rendered UI evidence and is never passed to the native runner as input.
    files = {stem + suffix: (b'\x89PNG\r\n\x1a\nsynthetic-signature-control' if suffix == '.png'
                            else b'Synthetic accessibility transport control.')
             for stem in verifier.REQUIRED_STEMS for suffix in ('.png', '-accessibility.txt')}
    return receipt, expected, files


class FinderBindingControls(unittest.TestCase):
    def setUp(self):
        self.receipt, self.expected, self.files = fixture()

    def reject(self):
        with self.assertRaises(RuntimeError):
            verifier.validate_success(self.receipt, self.expected, self.files)

    def test_complete_record_only_grants_structural_binding(self):
        result = verifier.validate_success(self.receipt, self.expected, self.files)
        self.assertTrue(result['bindingValidated'])
        self.assertTrue(result['nativeCaseCompletionRequiredSeparately'])
        self.assertEqual(result['physicalMacAcceptance'], 'pending')

    def test_failed_native_receipt_is_not_upgraded(self):
        self.receipt['status'] = 'failed'
        self.reject()

    def test_running_native_receipt_is_not_upgraded(self):
        self.receipt['status'] = 'running'
        self.reject()

    def test_setup_panel_cannot_replace_double_click(self):
        self.receipt['doubleClick']['method'] = 'system-open-panel'
        self.reject()

    def test_unsaved_menu_must_be_disabled(self):
        self.receipt['unsavedMenu']['enabled'] = True
        self.reject()

    def test_stale_pasteboard_does_not_prove_selection(self):
        self.receipt['selections'][0]['pasteboardChangeCountAfter'] = 1
        self.reject()

    def test_a_non_file_pasteboard_type_is_rejected(self):
        self.receipt['selections'][0]['pasteboardTypes'] = ['public.utf8-plain-text']
        self.reject()

    def test_multiple_file_items_are_rejected(self):
        self.receipt['selections'][0]['itemCount'] = 2
        self.reject()

    def test_boolean_item_count_is_not_integer_one(self):
        self.receipt['selections'][0]['itemCount'] = True
        self.reject()

    def test_same_basename_in_another_directory_is_rejected(self):
        self.receipt['selections'][1]['fileURL'] = 'file:///another/StudentWorkflow.axiom'
        self.reject()

    def test_unchanged_bytes_with_another_inode_are_rejected(self):
        self.receipt['selections'][1]['file']['inode'] = '99'
        self.reject()

    def test_modified_original_bytes_are_rejected(self):
        self.receipt['afterFile']['sha256'] = 'b' * 64
        self.reject()

    def test_modified_original_revision_is_rejected(self):
        self.receipt['afterFile']['revision'] = 'different'
        self.reject()

    def test_another_app_installation_is_rejected(self):
        self.receipt['reopenedApp']['bundlePath'] = '/another/Axiom.app'
        self.reject()

    def test_programmatic_pasteboard_write_is_rejected(self):
        self.receipt['testWrotePasteboard'] = True
        self.reject()

    def test_programmatic_document_write_is_rejected(self):
        self.receipt['testWroteDocument'] = True
        self.reject()

    def test_default_file_association_change_is_rejected(self):
        self.receipt['defaultAssociationModified'] = True
        self.reject()

    def test_selection_after_double_click_cannot_prove_the_click_target(self):
        self.receipt['selections'][1]['observedUptime'] = 8
        self.reject()

    def test_verified_uri_cannot_authorize_another_same_name_target(self):
        self.receipt['doubleClick']['target']['identifier'] = 'another-window-same-basename'
        self.receipt['doubleClick']['target']['frame'][0] += 500
        self.reject()

    def test_copy_before_candidate_selection_is_rejected(self):
        self.receipt['selections'][1]['selectionIssuedUptime'] = 5.2
        self.receipt['selections'][1]['selectionCompletedUptime'] = 5.3
        self.reject()

    def test_missing_reopened_file_selection_is_rejected(self):
        self.receipt['selections'].pop()
        self.reject()

    def test_incorrect_actual_source_is_rejected(self):
        self.receipt['observedSources'][0]['source'] = 'y=x'
        self.reject()

    def test_incorrect_actual_intersection_is_rejected(self):
        self.receipt['intersectionLabels'].pop()
        self.reject()

    def test_missing_original_capture_is_rejected(self):
        del self.files['04-before-double-click-accessibility.txt']
        self.reject()

    def test_boolean_schema_version_is_rejected(self):
        self.receipt['schemaVersion'] = True
        self.reject()

    def test_native_summary_requires_one_real_unskipped_case(self):
        good = {'totalTestCount': 1, 'passedTests': 1, 'failedTests': 0, 'skippedTests': 0,
                'expectedFailures': 0, 'testFailures': []}
        verifier.check_native_summary(good)
        for bad in ({**good, 'totalTestCount': 0}, {**good, 'skippedTests': 1},
                    {**good, 'failedTests': 1}, {**good, 'passedTests': True}):
            with self.subTest(summary=bad), self.assertRaises(RuntimeError):
                verifier.check_native_summary(bad)


class FinderFileReferenceControls(unittest.TestCase):
    """Synthetic validator controls, never native Finder execution."""

    def setUp(self):
        self.receipt, self.expected, self.files = fixture()
        for selected in self.receipt['selections']:
            self.reference(selected)

    def reference(self, selected):
        # This opaque string is a transport control, not a generated system URL.
        self.set_raw(selected, 'file:///.file/id=7.2')
        selected['nativeURLResolution'] = {
            'method': 'CFURLCreateFilePathURL', 'isFileReference': True,
            'resolvedFileURL': self.expected['fileURL'], 'file': deepcopy(self.expected['file']),
            'roundTripMethod': 'CFURLCreateFileReferenceURL',
            'roundTripFileReferenceURL': selected['fileURL'],
        }

    @staticmethod
    def set_raw(selected, value):
        selected['fileURL'] = value
        selected['copiedURLStringBytes'] = len(value.encode('utf-8'))
        selected['copiedURLStringSHA256'] = verifier.sha256(value.encode('utf-8'))

    def reject(self):
        with self.assertRaises(RuntimeError):
            verifier.validate_success(self.receipt, self.expected, self.files)

    def test_native_reference_round_trip_and_identity_accept_only_structural_binding(self):
        result = verifier.validate_success(self.receipt, self.expected, self.files)
        self.assertTrue(result['bindingValidated'])
        self.assertTrue(result['nativeCaseCompletionRequiredSeparately'])
        self.assertEqual(result['physicalMacAcceptance'], 'pending')

    def test_exact_path_with_native_resolution_preserves_original_path_contract(self):
        for selected in self.receipt['selections']:
            self.set_raw(selected, self.expected['fileURL'])
            selected['nativeURLResolution'] = {
                'method': 'CFURLCreateFilePathURL', 'isFileReference': False,
                'resolvedFileURL': self.expected['fileURL'], 'file': deepcopy(self.expected['file']),
            }
        self.assertTrue(verifier.validate_success(self.receipt, self.expected, self.files)['bindingValidated'])

    def test_reference_without_native_resolution_is_rejected(self):
        del self.receipt['selections'][1]['nativeURLResolution']
        self.reject()

    def test_changed_reference_id_even_with_matching_raw_hash_is_rejected(self):
        self.set_raw(self.receipt['selections'][1], 'file:///.file/id=7.99')
        self.reject()

    def test_changed_native_round_trip_id_is_rejected(self):
        self.receipt['selections'][1]['nativeURLResolution']['roundTripFileReferenceURL'] = 'file:///.file/id=7.99'
        self.reject()

    def test_missing_or_wrong_native_methods_and_reference_kind_are_rejected(self):
        original = deepcopy(self.receipt)
        for key, value in (('method', 'string-replacement'), ('roundTripMethod', 'string-replacement'),
                           ('isFileReference', False), ('isFileReference', 1)):
            with self.subTest(key=key, value=value):
                self.receipt = deepcopy(original)
                self.receipt['selections'][1]['nativeURLResolution'][key] = value
                self.reject()

    def test_reference_resolving_to_another_path_is_rejected(self):
        self.receipt['selections'][1]['nativeURLResolution']['resolvedFileURL'] = 'file:///another/StudentWorkflow.axiom'
        self.reject()

    def test_reference_with_another_standardized_path_is_rejected(self):
        self.receipt['selections'][1]['standardizedFileURL'] = 'file:///another/StudentWorkflow.axiom'
        self.reject()

    def test_same_reference_with_changed_native_file_identity_or_bytes_is_rejected(self):
        original = deepcopy(self.receipt)
        for key, value in (('path', '/another/StudentWorkflow.axiom'),
                           ('resolvedPath', '/another/StudentWorkflow.axiom'),
                           ('device', '99'), ('inode', '99'), ('sha256', 'b' * 64),
                           ('bytes', self.expected['file']['bytes'] + 1),
                           ('documentID', 'another-document'), ('revision', 'another-revision')):
            with self.subTest(key=key):
                self.receipt = deepcopy(original)
                self.receipt['selections'][1]['nativeURLResolution']['file'][key] = value
                self.reject()

    def test_reference_with_changed_original_selected_file_is_rejected(self):
        original = deepcopy(self.receipt)
        for key, value in (('inode', '99'), ('sha256', 'b' * 64)):
            with self.subTest(key=key):
                self.receipt = deepcopy(original)
                self.receipt['selections'][1]['file'][key] = value
                self.reject()

    def test_reference_without_exact_raw_uri_bytes_and_hash_is_rejected(self):
        original = deepcopy(self.receipt)
        for key, value in (('copiedURLStringBytes', 1), ('copiedURLStringSHA256', 'b' * 64)):
            with self.subTest(key=key):
                self.receipt = deepcopy(original)
                self.receipt['selections'][1][key] = value
                self.reject()

    def test_reference_does_not_allow_multiple_or_boolean_item_counts(self):
        original = deepcopy(self.receipt)
        for key, value in (('itemCount', 2), ('fileURLCount', 2), ('itemCount', True), ('fileURLCount', True)):
            with self.subTest(key=key, value=value):
                self.receipt = deepcopy(original)
                self.receipt['selections'][1][key] = value
                self.reject()

    def test_nonlocal_or_malformed_reference_is_rejected_even_with_matching_hash_and_round_trip(self):
        original = deepcopy(self.receipt)
        for raw in ('file://remote/.file/id=7.2', 'https://example.invalid/.file/id=7.2',
                    'file:///.file/id=7.2?query', 'file:///.file/id=7.2#fragment',
                    'file:///.file/id=7.2/extra', 'file:///.file/id=7.%32',
                    ' file:///.file/id=7.2', 'file:///.file/id=7.2\n'):
            with self.subTest(raw=raw):
                self.receipt = deepcopy(original)
                selected = self.receipt['selections'][1]
                self.set_raw(selected, raw)
                selected['nativeURLResolution']['roundTripFileReferenceURL'] = raw
                self.reject()

    def test_actual_build70_failed_receipt_stays_failed_and_retains_its_original_reference(self):
        evidence = ROOT / 'Docs/Evidence/NativeUIFailures-69-70'
        raw = (evidence / 'Build70-FinderUIResults.json').read_bytes()
        original = json.loads(raw)
        expected = json.loads((evidence / 'Build70-InputBinding.json').read_bytes())
        self.assertEqual(original['status'], 'failed')
        self.assertEqual(original['currentStep'], 'finder-double-click')
        self.assertEqual(len(original['selections']), 2)
        for selected in original['selections']:
            self.assertEqual(selected['fileURL'], 'file:///.file/id=6571367.2445408')
            self.assertNotEqual(selected['fileURL'], expected['fileURL'])
            self.assertEqual(selected['standardizedFileURL'], expected['fileURL'])
            self.assertEqual(selected['file'], expected['file'])
            self.assertNotIn('nativeURLResolution', selected)
            with self.assertRaises(RuntimeError):
                verifier.validate_copied_file_url(selected, expected)
        with self.assertRaises(RuntimeError):
            verifier.validate_success(original, expected, self.files)
        self.assertEqual((evidence / 'Build70-FinderUIResults.json').read_bytes(), raw)


class OriginalStudentProvenanceControls(unittest.TestCase):
    def setUp(self):
        _, expected, _ = fixture()
        self.snapshot, self.app = expected['file'], Path(expected['appPath'])
        self.source = {'sourceCommit': '1' * 40, 'sourceFingerprint': '2' * 64}
        self.binaries = {'Axiom': '3' * 64, 'axiom': '4' * 64, 'axiom-mcp': '5' * 64}
        self.ledger = {'manifestSHA256': '6' * 64, 'files': {'UIResults.json': '7' * 64}}
        self.ui = {'schemaVersion': 2, 'test': 'testTypedCurvesIntersectionsSaveAndReopen',
                   'status': 'passed', 'nativeUIExecuted': True, 'appPath': str(self.app),
                   'documentPath': self.snapshot['path'], 'savedDocumentSHA256': self.snapshot['sha256'],
                   'reopenedDocumentSHA256': self.snapshot['sha256']}
        self.native = {**self.source, 'appPath': str(self.app), 'attachmentLedger': self.ledger,
                       'binarySHA256': self.binaries,
                       'xcresultSummary': {'totalTestCount': 2, 'passedTests': 1, 'failedTests': 1,
                                           'skippedTests': 0, 'expectedFailures': 0,
                                           'testFailures': [{'testIdentifierString': verifier.STATISTICAL_TEST}]}}
        self.readback = {**self.source, 'passed': True, 'documentPath': self.snapshot['path'],
                         'documentSHA256Before': self.snapshot['sha256'],
                         'documentSHA256After': self.snapshot['sha256']}

    def check(self):
        verifier.validate_student_provenance(self.ui, self.native, self.readback, self.snapshot,
                                            self.ledger, self.app, self.source, self.binaries)

    def test_independent_statistical_failure_does_not_hide_original_student_pass(self):
        self.check()

    def test_original_student_method_failure_blocks_input(self):
        self.native['xcresultSummary']['testFailures'][0]['testIdentifierString'] = verifier.STUDENT_TEST
        with self.assertRaises(RuntimeError):
            self.check()

    def test_old_source_receipt_is_rejected(self):
        self.readback['sourceCommit'] = '0' * 40
        with self.assertRaises(RuntimeError):
            self.check()

    def test_another_binary_is_rejected(self):
        self.native['binarySHA256'] = {**self.binaries, 'Axiom': '0' * 64}
        with self.assertRaises(RuntimeError):
            self.check()

    def test_failed_prior_helper_readback_is_rejected(self):
        self.readback['passed'] = False
        with self.assertRaises(RuntimeError):
            self.check()


class FinderEnvelopeControls(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix='axiom-finder-diagnostic-control-')
        self.output = Path(self.temporary.name)
        self.attachments = self.output / 'Attachments'
        self.attachments.mkdir()
        self.receipt, self.expected, self.files = fixture()
        self.entries = [{'name': 'FinderUIResults.json',
                         'base64': base64.b64encode(json.dumps(self.receipt).encode()).decode(),
                         'sha256': verifier.sha256(json.dumps(self.receipt).encode())}]
        self.manifest = [{'testIdentifier': verifier.TEST_IDENTIFIER, 'attachments': [{
            'suggestedHumanReadableName': 'AxiomFinderEvidence_0_12345678-1234-1234-1234-123456789ABC.json',
            'exportedFileName': 'original-envelope.json'}]}]

    def tearDown(self):
        self.temporary.cleanup()

    def write_diagnostics(self):
        (self.attachments / 'manifest.json').write_text(json.dumps(self.manifest))
        (self.attachments / 'original-envelope.json').write_text(
            json.dumps({'format': verifier.FORMAT, 'version': 1, 'files': self.entries}))

    def test_failed_receipt_is_transported_without_becoming_a_pass(self):
        self.receipt['status'] = 'failed'
        data = json.dumps(self.receipt).encode()
        self.entries[0].update(base64=base64.b64encode(data).decode(), sha256=verifier.sha256(data))
        self.write_diagnostics()
        files, _ = verifier.export_finder_evidence(self.output)
        actual = json.loads(files['FinderUIResults.json'])
        self.assertEqual(actual['status'], 'failed')
        with self.assertRaises(RuntimeError):
            verifier.validate_success(actual, self.expected, files)

    def test_wrong_actual_xctest_identity_is_rejected(self):
        self.manifest[0]['testIdentifier'] = verifier.STUDENT_TEST
        self.write_diagnostics()
        with self.assertRaises(RuntimeError):
            verifier.read_finder_envelope(self.attachments)

    def test_a_workspace_payload_is_never_exported(self):
        self.entries.append({'name': 'StudentWorkflow.axiom', 'base64': 'e30=', 'sha256': verifier.sha256(b'{}')})
        self.write_diagnostics()
        with self.assertRaises(RuntimeError):
            verifier.export_finder_evidence(self.output)
        self.assertFalse((self.output / 'StudentWorkflow.axiom').exists())

    def test_corrupted_original_bytes_are_rejected(self):
        self.entries[0]['sha256'] = '0' * 64
        self.write_diagnostics()
        with self.assertRaises(RuntimeError):
            verifier.read_finder_envelope(self.attachments)

    def test_duplicate_evidence_member_is_rejected(self):
        self.entries.append(deepcopy(self.entries[0]))
        self.write_diagnostics()
        with self.assertRaises(RuntimeError):
            verifier.read_finder_envelope(self.attachments)

    def test_existing_diagnostic_bytes_are_not_overwritten(self):
        self.write_diagnostics()
        destination = self.output / 'FinderUIResults.json'
        destination.write_bytes(b'Original diagnostic bytes')
        with self.assertRaises(RuntimeError):
            verifier.export_finder_evidence(self.output)
        self.assertEqual(destination.read_bytes(), b'Original diagnostic bytes')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, default=ROOT / 'artifacts/finder-evidence-controls/Results.json')
    args = parser.parse_args()
    suite = unittest.TestSuite(unittest.defaultTestLoader.loadTestsFromTestCase(case)
                               for case in (FinderBindingControls, FinderFileReferenceControls,
                                            OriginalStudentProvenanceControls, FinderEnvelopeControls))
    result = unittest.TextTestRunner(verbosity=2, resultclass=RecordingResult).run(suite)
    receipt = {
        'schemaVersion': 1, **source_metadata(ROOT), 'platform': platform.platform(),
        'scope': 'In-memory diagnostic binding and temporary diagnostic-envelope controls only.',
        'nativeUIExecuted': False, 'workspaceFilesWritten': False, 'systemTrashExecuted': False,
        'finderExecuted': False, 'pasteboardWritten': False,
        'verifierSHA256': digest(ROOT / 'script/verify_native_finder_evidence.py'),
        'testsSHA256': digest(Path(__file__)), 'testsRun': result.testsRun,
        'failureCount': len(result.failures), 'errorCount': len(result.errors),
        'skippedCount': len(result.skipped), 'results': result.records,
        'passed': result.wasSuccessful() and result.testsRun > 0 and result.testsRun == len(result.records),
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + '\n')
    print(json.dumps(receipt, ensure_ascii=False, sort_keys=True))
    raise SystemExit(0 if receipt['passed'] else 1)


if __name__ == '__main__':
    main()
