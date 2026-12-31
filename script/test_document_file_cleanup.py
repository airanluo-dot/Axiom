#!/usr/bin/env python3
"""Check Trash-fixture cleanup using local temporary files; never call system Trash."""
import argparse
from copy import deepcopy
import hashlib
import json
import os
from pathlib import Path
import platform
import subprocess
import tempfile
import unittest
from unittest.mock import patch
import uuid

import test_document_file_reference as verifier


class SyntheticTrashCleanupTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='axiom-trash-cleanup-control-')
        self.parent = Path(self.temp.name).resolve()
        self.root = self.parent / 'workspace'
        self.returned = self.parent / 'returned'
        self.root.mkdir()
        self.returned.mkdir()
        self.source = self.root / 'trash.axiom'
        self.target = self.returned / 'trash.axiom'
        self.document = json.loads((verifier.ROOT / 'Examples/PreCalculus.axiom').read_text())
        self.document.update(id=str(uuid.uuid4()), revision=str(uuid.uuid4()),
                             title='Temporary cleanup verifier control')
        self.original = ('\n ' + json.dumps(self.document, ensure_ascii=False) + '\n').encode('utf-8')
        self.source.write_bytes(self.original)
        self.sentinel = self.returned / 'unrelated.txt'
        self.sentinel.write_bytes(b'Unrelated synthetic sentinel must remain untouched.\n')
        self.cleanup = []
        self.case = {'expect': {'kind': 'trash'}}
        self.output = {'trashed': True, 'source': str(self.source), 'path': str(self.target),
                       'document': deepcopy(self.document)}

    def tearDown(self):
        try:
            self.assertEqual(self.sentinel.read_bytes(),
                             b'Unrelated synthetic sentinel must remain untouched.\n')
        finally:
            self.temp.cleanup()

    def move_local_fixture(self):
        # This is a local rename between test directories, not macOS system Trash.
        self.source.rename(self.target)

    def check(self, output=None, error=None, kind='trash', system='Darwin'):
        with patch.object(verifier.platform, 'system', return_value=system):
            return verifier.check(
                {'expect': {'kind': kind}}, self.output if output is None else output, error,
                self.root, self.parent / 'outside', {'trash': self.document},
                {'trash': self.original}, {}, self.cleanup)

    def register(self):
        self.move_local_fixture()
        observed = self.check()
        self.assertTrue(observed['nativeTrashExecuted'])  # A checker branch, not native execution.
        self.assertEqual(len(self.cleanup), 1)

    def assert_restored(self):
        records, issues = verifier.restore_synthetic_trash_fixtures(self.cleanup)
        self.assertEqual(issues, [])
        self.assertEqual(len(records), 1)
        self.assertTrue(records[0]['restored'])
        self.assertEqual(self.source.read_bytes(), self.original)
        self.assertFalse(os.path.lexists(self.target))
        self.assertEqual(records[0]['verifiedDestination']['sha256'],
                         hashlib.sha256(self.original).hexdigest())

    def assert_refused_restore(self):
        records, issues = verifier.restore_synthetic_trash_fixtures(self.cleanup)
        self.assertEqual(len(records), 1)
        self.assertEqual(len(issues), 1)
        self.assertFalse(records[0]['restored'])
        return records

    def test_valid_receipt_restores_only_verified_fixture(self):
        self.register()
        self.assert_restored()

    def test_reported_source_mismatch_stays_failure_but_registers_cleanup(self):
        self.move_local_fixture()
        self.output['source'] = str(self.parent / 'different-request-name.axiom')
        with self.assertRaisesRegex(ValueError, 'did not remove the original path'):
            self.check()
        self.assertEqual(len(self.cleanup), 1)
        self.assert_restored()

    def test_changed_document_receipt_stays_failure_but_registers_cleanup(self):
        self.move_local_fixture()
        self.output['document']['revision'] = str(uuid.uuid4())
        with self.assertRaisesRegex(ValueError, 'changed document identity or revision'):
            self.check()
        self.assertEqual(len(self.cleanup), 1)
        self.assert_restored()

    def test_wrong_target_bytes_are_never_registered(self):
        self.move_local_fixture()
        self.target.write_bytes(b'Other document')
        with self.assertRaisesRegex(ValueError, 'does not preserve original bytes'):
            self.check()
        self.assertEqual(self.cleanup, [])
        self.assertEqual(self.target.read_bytes(), b'Other document')

    def test_extra_target_bytes_are_not_accepted_as_a_matching_prefix(self):
        self.move_local_fixture()
        self.target.write_bytes(self.original + b'\n')
        with self.assertRaisesRegex(ValueError, 'does not preserve original bytes'):
            self.check()
        self.assertEqual(self.cleanup, [])
        self.assertEqual(self.target.read_bytes(), self.original + b'\n')

    def test_symbolic_link_target_is_never_registered(self):
        self.move_local_fixture()
        other = self.returned / 'other.axiom'
        self.target.rename(other)
        self.target.symlink_to(other)
        with self.assertRaises(OSError):
            self.check()
        self.assertEqual(self.cleanup, [])
        self.assertTrue(self.target.is_symlink())
        self.assertEqual(other.read_bytes(), self.original)

    def test_directory_target_is_never_registered(self):
        self.move_local_fixture()
        self.target.unlink()
        self.target.mkdir()
        with self.assertRaisesRegex(ValueError, 'not a regular file'):
            self.check()
        self.assertEqual(self.cleanup, [])
        self.assertTrue(self.target.is_dir())

    def test_relative_target_is_never_registered(self):
        self.move_local_fixture()
        self.output['path'] = 'trash.axiom'
        with self.assertRaisesRegex(ValueError, 'must be an absolute path'):
            self.check()
        self.assertEqual(self.cleanup, [])
        self.assertEqual(self.target.read_bytes(), self.original)

    def test_occupied_original_source_is_never_registered(self):
        self.target.write_bytes(self.original)
        with self.assertRaisesRegex(ValueError, 'did not remove the original path'):
            self.check()
        self.assertEqual(self.cleanup, [])
        self.assertEqual(self.source.read_bytes(), self.original)
        self.assertEqual(self.target.read_bytes(), self.original)

    def test_recreated_source_is_not_overwritten_during_cleanup(self):
        self.register()
        self.source.write_bytes(b'Recreated source')
        self.assert_refused_restore()
        self.assertEqual(self.source.read_bytes(), b'Recreated source')
        self.assertEqual(self.target.read_bytes(), self.original)

    def test_dangling_source_link_is_not_overwritten_during_cleanup(self):
        self.register()
        self.source.symlink_to(self.root / 'missing.axiom')
        self.assert_refused_restore()
        self.assertTrue(self.source.is_symlink())
        self.assertEqual(self.target.read_bytes(), self.original)

    def test_modified_registered_target_is_not_restored(self):
        self.register()
        self.target.write_bytes(b'Changed after registration')
        self.assert_refused_restore()
        self.assertFalse(os.path.lexists(self.source))
        self.assertEqual(self.target.read_bytes(), b'Changed after registration')

    def test_replaced_target_with_equal_bytes_is_not_restored(self):
        self.register()
        previous = self.returned / 'previous.axiom'
        self.target.rename(previous)
        self.target.write_bytes(self.original)
        self.assert_refused_restore()
        self.assertFalse(os.path.lexists(self.source))
        self.assertEqual(self.target.read_bytes(), self.original)
        self.assertEqual(previous.read_bytes(), self.original)

    def test_registered_target_replaced_by_link_is_not_restored(self):
        self.register()
        previous = self.returned / 'previous.axiom'
        self.target.rename(previous)
        self.target.symlink_to(previous)
        self.assert_refused_restore()
        self.assertFalse(os.path.lexists(self.source))
        self.assertTrue(self.target.is_symlink())
        self.assertEqual(previous.read_bytes(), self.original)

    def test_one_cleanup_failure_does_not_block_an_independent_registered_fixture(self):
        self.register()
        other_source = self.root / 'other.axiom'
        other_target = self.returned / 'other.axiom'
        other_original = self.original + b'\n'
        other_target.write_bytes(other_original)
        verifier.register_synthetic_trash_fixture(
            {'path': str(other_target)}, other_source, other_original, self.cleanup)
        self.target.write_bytes(b'Changed first target')
        records, issues = verifier.restore_synthetic_trash_fixtures(self.cleanup)
        self.assertEqual(len(issues), 1)
        self.assertEqual([record['restored'] for record in records], [False, True])
        self.assertEqual(self.target.read_bytes(), b'Changed first target')
        self.assertFalse(os.path.lexists(self.source))
        self.assertEqual(other_source.read_bytes(), other_original)
        self.assertFalse(os.path.lexists(other_target))

    def test_linux_unsupported_control_keeps_source_and_no_cleanup(self):
        with patch.object(verifier.platform, 'system', return_value='Linux'):
            observed = verifier.check(
                self.case, None, {'code': 'operation_error', 'message': 'Trash requires macOS'},
                self.root, self.parent / 'outside', {'trash': self.document},
                {'trash': self.original}, {}, self.cleanup)
        self.assertFalse(observed['nativeTrashExecuted'])
        self.assertTrue(observed['unsupportedPlatformVerified'])
        self.assertEqual(self.cleanup, [])
        self.assertEqual(self.source.read_bytes(), self.original)

    def test_darwin_rejected_revision_control_keeps_source_and_no_cleanup(self):
        with patch.object(verifier.platform, 'system', return_value='Darwin'):
            observed = verifier.check(
                {'expect': {'kind': 'trash-stale'}}, None,
                {'code': 'operation_error', 'message': 'Document revision conflict'},
                self.root, self.parent / 'outside', {'trash': self.document},
                {'trash': self.original}, {}, self.cleanup)
        self.assertEqual(observed, {})
        self.assertEqual(self.cleanup, [])
        self.assertEqual(self.source.read_bytes(), self.original)


class RecordingResult(unittest.TextTestResult):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        self.records = []

    def addSuccess(self, test):
        super().addSuccess(test)
        self.records.append({'id': test.id(), 'status': 'passed'})

    def addFailure(self, test, error):
        super().addFailure(test, error)
        self.records.append({'id': test.id(), 'status': 'failed',
                             'traceback': self._exc_info_to_string(error, test)})

    def addError(self, test, error):
        super().addError(test, error)
        self.records.append({'id': test.id(), 'status': 'error',
                             'traceback': self._exc_info_to_string(error, test)})

    def addSkip(self, test, reason):
        super().addSkip(test, reason)
        self.records.append({'id': test.id(), 'status': 'skipped', 'reason': reason})


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path,
                        default=verifier.ROOT / 'artifacts/document-file-cleanup/Results.json')
    args = parser.parse_args()
    suite = unittest.defaultTestLoader.loadTestsFromTestCase(SyntheticTrashCleanupTests)
    result = unittest.TextTestRunner(verbosity=2, resultclass=RecordingResult).run(suite)
    commit = subprocess.check_output(
        ['git', '-c', 'safe.directory=' + str(verifier.ROOT), 'rev-parse', 'HEAD'],
        cwd=verifier.ROOT, text=True).strip()
    expected_commit = os.environ.get('GITHUB_SHA')
    identity_valid = bool(commit) and (not expected_commit or commit == expected_commit)
    receipt = {
        'schemaVersion': 1, 'sourceCommit': commit, 'githubSHA': expected_commit,
        'sourceIdentityValid': identity_valid, 'sourceFingerprint': verifier.source_fingerprint(),
        'platform': platform.platform(),
        'pythonVersion': platform.python_version(), 'nativeTrashExecuted': False,
        'scope': 'Python verifier control using only local temporary directories. Darwin branch selection is mocked; no CLI, MCP, Swift app, NSFileCoordinator or system Trash is invoked.',
        'fixtureSHA256': verifier.digest(verifier.FIXTURE),
        'verifierSHA256': verifier.digest(Path(verifier.__file__)),
        'testsSHA256': verifier.digest(Path(__file__)), 'testsRun': result.testsRun,
        'failureCount': len(result.failures), 'errorCount': len(result.errors),
        'skippedCount': len(result.skipped), 'results': result.records,
        'passed': result.wasSuccessful() and identity_valid and result.testsRun > 0 and result.testsRun == len(result.records)
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + '\n')
    print(json.dumps(receipt, ensure_ascii=False, sort_keys=True))
    raise SystemExit(0 if receipt['passed'] else 1)


if __name__ == '__main__':
    main()
