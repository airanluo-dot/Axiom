#!/usr/bin/env python3
"""Inspect generated and staged document metadata, without user Launch Services writes."""
from contextlib import redirect_stdout
from copy import deepcopy
from io import StringIO
from pathlib import Path
import plistlib
import tempfile
import unittest
from unittest.mock import patch

from document_handlers import WORKSPACE, prepare_copy, validate_handlers
import version


class DocumentHandlerTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.path = Path(self.tmp.name)
        with patch.object(version, 'ROOT', self.path), redirect_stdout(StringIO()):
            version.generate()
        self.source = self.path / 'Config/Generated-Xcode-Info.plist'
        self.package = self.path / 'Config/Generated-Info.plist'
        self.destination = self.path / 'staged.plist'

    def test_both_xcode_configurations_use_the_intermediate_metadata(self):
        project = (version.ROOT / 'Axiom.xcodeproj/project.pbxproj').read_text()
        self.assertEqual(project.count('INFOPLIST_FILE = "Config/Generated-Xcode-Info.plist";'), 2)
        self.assertNotIn('INFOPLIST_FILE = "Config/Generated-Info.plist";', project)

    def test_package_claims_workspace_without_taking_over_json(self):
        standard = plistlib.loads(self.package.read_bytes())
        self.assertEqual(validate_handlers(standard), {WORKSPACE: 'Owner', 'public.json': 'Alternate'})
        xcode = plistlib.loads(self.source.read_bytes())
        self.assertEqual(validate_handlers(xcode, packaged=False), {WORKSPACE: 'None', 'public.json': 'None'})
        with self.assertRaises(ValueError):
            validate_handlers(xcode)
        with self.assertRaises(ValueError):
            validate_handlers(standard, packaged=False)

    def test_staging_changes_only_ranks_and_retains_xcode_generated_metadata(self):
        base = plistlib.loads(self.source.read_bytes())
        for fmt in (plistlib.FMT_XML, plistlib.FMT_BINARY):
            with self.subTest(fmt=fmt):
                extra = {'CFBundleIconName': 'AppIcon', 'DTPlatformName': 'macosx', 'DTSDKName': 'macosx27.0'}
                raw = plistlib.dumps({**base, **extra}, fmt=fmt)
                self.source.write_bytes(raw)
                self.destination.write_bytes(raw)
                prepare_copy(self.source, self.destination)
                self.assertEqual(self.source.read_bytes(), raw)
                actual = self.destination.read_bytes()
                self.assertEqual(actual.startswith(b'bplist'), fmt == plistlib.FMT_BINARY)
                self.assertEqual(plistlib.loads(actual), {**plistlib.loads(self.package.read_bytes()), **extra})

    def test_refuses_aliased_or_different_inputs(self):
        raw = self.source.read_bytes()
        for alias in ('same', 'link', 'hard', 'different'):
            with self.subTest(alias=alias):
                target = self.path / alias
                if alias == 'link':
                    target.symlink_to(self.source)
                elif alias == 'hard':
                    target.hardlink_to(self.source)
                elif alias == 'different':
                    target.write_bytes(self.package.read_bytes())
                else:
                    target = self.source
                with self.assertRaises(ValueError):
                    prepare_copy(self.source, target)
                self.assertEqual(raw, self.source.read_bytes())

    def test_wrong_build_and_existing_claims_are_rejected_without_writes(self):
        original = plistlib.loads(self.source.read_bytes())
        for mode in ('different-version', 'old-build', 'owner', 'missing-rank'):
            with self.subTest(mode=mode):
                info = deepcopy(original)
                if mode == 'different-version':
                    info['AxiomReleaseVersion'] = '0.0.0'
                elif mode == 'old-build':
                    info['CFBundleVersion'] = '0'
                elif mode == 'owner':
                    info['CFBundleDocumentTypes'][0]['LSHandlerRank'] = 'Owner'
                else:
                    del info['CFBundleDocumentTypes'][1]['LSHandlerRank']
                raw = plistlib.dumps(info)
                self.source.write_bytes(raw)
                self.destination.write_bytes(raw)
                with self.assertRaises(ValueError):
                    prepare_copy(self.source, self.destination)
                self.assertEqual(raw, self.source.read_bytes())
                self.assertEqual(raw, self.destination.read_bytes())

    def test_duplicate_roles_extension_and_unwanted_json_ownership_are_rejected(self):
        standard = plistlib.loads(self.package.read_bytes())
        for mode in ('duplicate', 'viewer', 'wrong-type', 'extension', 'json-owner', 'extra'):
            with self.subTest(mode=mode):
                info = deepcopy(standard)
                claims = info['CFBundleDocumentTypes']
                if mode == 'duplicate':
                    claims[1] = deepcopy(claims[0])
                elif mode == 'viewer':
                    claims[0]['CFBundleTypeRole'] = 'Viewer'
                elif mode == 'wrong-type':
                    claims[0]['LSItemContentTypes'] = ['public.data']
                elif mode == 'extension':
                    info['UTExportedTypeDeclarations'][0]['UTTypeTagSpecification']['public.filename-extension'] = ['json']
                elif mode == 'json-owner':
                    claims[1]['LSHandlerRank'] = 'Owner'
                else:
                    claims.append(deepcopy(claims[0]))
                with self.assertRaises(ValueError):
                    validate_handlers(info)


if __name__ == '__main__':
    unittest.main()
