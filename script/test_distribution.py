#!/usr/bin/env python3
"""Temporary negative controls for release verification. No real signing, installer or release is created."""
from contextlib import redirect_stdout
from copy import deepcopy
import io
import json
from pathlib import Path
import shutil
import tempfile
import unittest
from unittest.mock import patch

import release_gate
from app_icon import check_installation
from distribution import (CHECKSUMS, EXECUTABLES, MANIFEST, bundle_tree, checksum, checksum_text,
                          names, records, validate_source, verify_payload)
from release_gate import (ACCEPTANCE_CATEGORIES, check_acceptance, check_distribution,
                          check_feature_records)
from verify_published_release import REPOSITORY, validate_public_metadata, verify_downloaded
from version import version


class DistributionControls(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory(prefix='Axiom metadata-only tests ')
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name)
        self.directory = self.root / 'fixtures'
        self.directory.mkdir()
        self.prepare(version())

    def prepare(self, candidate):
        self.v = candidate
        self.commit = '1' * 40
        self.fingerprint = '2' * 64
        # Byte controls only. Neither file is a distributable installer.
        self.dmg, self.zip = (self.directory / name for name in names(self.v))
        self.dmg.write_bytes(b'inert checksum test A')
        self.zip.write_bytes(b'inert checksum test B')
        rows = records(self.directory, self.v)
        self.sums = self.directory / CHECKSUMS
        self.sums.write_text(checksum_text(rows))
        self.tree = self.root / 'file-tree'
        (self.tree / 'directory').mkdir(parents=True, exist_ok=True)
        self.data = self.tree / 'directory/byte-control'
        self.data.write_bytes(b'a')
        identity = bundle_tree(self.tree)
        self.manifest = dict(schemaVersion=2, release=self.v['semver'], build=self.v['build'],
                             title=self.v['title'], channel=self.v['channel'], architecture='arm64',
                             target=self.v['tag'], commit=self.commit, sourceFingerprint=self.fingerprint,
                             signature='ad-hoc', notarized=False, notarizationCheck='no-verified-staple',
                             physicalMacAcceptance='not-established-by-this-script',
                             files=rows, applicationTree=identity)
        self.manifest_file = self.directory / MANIFEST
        self.manifest_file.write_text(json.dumps(self.manifest))
        self.inspection = self.root / 'test-only.json'
        record = dict(tree=identity, codesignVerified=True, signature='ad-hoc', notarized=False,
                      executableArchitectures={k: ['arm64'] for k in EXECUTABLES},
                      version=self.v['semver'], build=str(self.v['build']), cliVersion=self.v['semver'],
                      mcpVersion=self.v['semver'], cliBuild=str(self.v['build']))
        self.receipt = dict(passed=True, verificationIssues=[], commit=self.commit, sourceFingerprint=self.fingerprint,
                            manifestSHA256=checksum(self.manifest_file), checksumsSHA256=checksum(self.sums),
                            target=self.v['tag'], build=self.v['build'], architecture='arm64',
                            diskImageVerified=True, diskImageDetached=True,
                            applications={k: deepcopy(record) for k in ('original', 'dmg', 'zip')})
        self.inspection.write_text(json.dumps(self.receipt))
        self.notes = 'Temporary notes comparison input'
        self.public = dict(name=self.v['title'], tag_name=self.v['tag'], draft=False,
                           prerelease=self.v['channel'] == 'beta', body=self.notes,
                           html_url=f"https://github.com/{REPOSITORY}/releases/tag/{self.v['tag']}",
                           assets=[dict(name=p.name, size=p.stat().st_size, state='uploaded',
                                        digest='sha256:' + checksum(p),
                                        browser_download_url=f"https://github.com/{REPOSITORY}/releases/download/{self.v['tag']}/{p.name}")
                                   for p in self.directory.iterdir()])

    def check(self):
        return check_distribution(self.directory, self.inspection, self.v, self.commit, self.fingerprint)

    def test_matching_record_and_exact_names(self):
        self.assertEqual(self.check(), self.manifest)
        self.assertEqual([row['name'] for row in self.manifest['files']], list(names(self.v)))

    def test_one_byte_changed_without_size_change(self):
        self.dmg.write_bytes(self.zip.read_bytes())
        with self.assertRaisesRegex(ValueError, 'digests'):
            self.check()

    def test_zero_length_is_always_rejected_even_if_rehashed(self):
        self.zip.write_bytes(b'')
        with self.assertRaisesRegex(ValueError, 'Empty installer'):
            records(self.directory, self.v)

    def test_symlink_to_matching_bytes_is_rejected(self):
        other = self.root / 'matching'
        self.zip.rename(other)
        self.zip.symlink_to(other)
        with self.assertRaisesRegex(ValueError, 'linked regular file'):
            self.check()

    def test_checksum_text_must_contain_each_file_once(self):
        original = self.sums.read_bytes()
        for invalid in [b'', original.splitlines()[0] + b'\n', original * 2, original.replace(b'  Axiom', b'  ../Axiom'),
                        b'z' + original[1:], original + b'garbage']:
            with self.subTest(invalid=invalid[:8]), self.assertRaisesRegex(ValueError, 'SHA256SUMS'):
                self.sums.write_bytes(invalid)
                self.check()

    def test_missing_extra_duplicated_or_escaping_artifact_rejected(self):
        rows = self.manifest['files']
        for bad in [rows[:1], rows * 2, [rows[0], rows[0]], rows[::-1],
                    [dict(rows[0], name='../' + rows[0]['name']), rows[1]],
                    [dict(rows[0], name=str(self.dmg)), rows[1]],
                    [dict(rows[0], bytes=True), rows[1]]]:
            with self.subTest(count=len(bad)), self.assertRaises(ValueError):
                verify_payload(self.directory, self.v, {'files': bad})

    def test_duplicate_json_keys_rejected(self):
        original = self.manifest_file.read_text()
        self.manifest_file.write_text('{"build":1,' + original[1:])
        with self.assertRaisesRegex(ValueError, 'Duplicate JSON key'):
            self.check()

    def test_installed_icon_requires_both_an_app_selection_and_nonempty_compiled_resources(self):
        resources = self.tree / 'Contents/Resources'
        resources.mkdir(parents=True)
        info = {'CFBundleIconName': 'AppIcon'}
        with self.assertRaisesRegex(ValueError, 'not compiled'):
            check_installation(self.tree, info)
        asset = resources / 'Assets.car'
        asset.write_bytes(b'')
        with self.assertRaisesRegex(ValueError, 'Empty icon'):
            check_installation(self.tree, info)
        asset.write_bytes(b'icon catalog metadata test')
        with self.assertRaisesRegex(ValueError, 'does not select'):
            check_installation(self.tree, {'CFBundleIconName': 'OtherIcon'})
        first = check_installation(self.tree, info)
        self.assertEqual(first['resources'], {'Assets.car': checksum(asset)})
        asset.write_bytes(b'changed catalog metadata test')
        self.assertNotEqual(first['resources'], check_installation(self.tree, info)['resources'])
        asset.unlink()
        legacy = resources / 'AppIcon.icns'
        legacy.write_bytes(b'icon file metadata test')
        record = check_installation(self.tree, {'CFBundleIconFile': 'AppIcon.icns'})
        self.assertEqual(record['resources'], {'AppIcon.icns': checksum(legacy)})

    def test_stale_version_commit_tree_and_notarization_rejected(self):
        for key, value in {'schemaVersion': 1, 'release': '0.0.0', 'title': 'other', 'target': 'old',
                           'build': True, 'channel': 'preview', 'architecture': 'x86_64',
                           'commit': '0' * 40, 'sourceFingerprint': '0' * 64, 'signature': 'unknown',
                           'notarized': True, 'notarizationCheck': 'validated-staple',
                           'applicationTree': {}, 'physicalMacAcceptance': 'passed'}.items():
            with self.subTest(field=key), self.assertRaises(ValueError):
                validate_source(dict(self.manifest, **{key: value}), self.v, self.commit, self.fingerprint)

    def test_missing_dmg_zip_or_unmounted_evidence_rejected(self):
        for kind in ['dmg', 'zip', 'original']:
            with self.subTest(missing=kind), self.assertRaises(ValueError):
                data = deepcopy(self.receipt)
                del data['applications'][kind]
                self.inspection.write_text(json.dumps(data))
                self.check()
        for key in ('diskImageVerified', 'diskImageDetached', 'passed'):
            with self.subTest(false_field=key), self.assertRaises(ValueError):
                self.inspection.write_text(json.dumps(dict(self.receipt, **{key: False})))
                self.check()

    def test_inspected_app_signature_architecture_and_helpers_are_bound(self):
        for key, value in [('signature', 'developer-id'), ('notarized', True), ('codesignVerified', False),
                           ('tree', {}), ('mcpVersion', 'unknown'), ('cliBuild', '0'), ('build', '0'),
                           ('cliVersion', '0'), ('executableArchitectures', {'Helpers/axiom': ['arm64']})]:
            with self.subTest(field=key), self.assertRaises(ValueError):
                data = deepcopy(self.receipt)
                data['applications']['zip'][key] = value
                self.inspection.write_text(json.dumps(data))
                self.check()

    def test_manifest_modified_after_inspection_rejected(self):
        self.manifest_file.write_text(json.dumps(self.manifest, indent=2))
        with self.assertRaisesRegex(ValueError, 'inspection'):
            self.check()

    def test_tree_records_data_permissions_and_internal_links(self):
        original = bundle_tree(self.tree)
        self.data.chmod(0o755)
        executable = bundle_tree(self.tree)
        self.assertNotEqual(original, executable)
        self.data.write_bytes(b'b')
        changed = bundle_tree(self.tree)
        self.assertNotEqual(executable, changed)
        (self.tree / 'alias').symlink_to('directory/byte-control')
        self.assertNotEqual(changed, bundle_tree(self.tree))
        (self.tree / 'escape').symlink_to(self.dmg)
        with self.assertRaises(ValueError):
            bundle_tree(self.tree)

    def test_version_and_asset_readback_requires_correct_channel_and_public_links(self):
        def verify(metadata):
            return validate_public_metadata(metadata, self.v, self.directory, self.notes)
        self.assertEqual(len(verify(self.public)), 4)
        for key, value in [('draft', True), ('prerelease', self.v['channel'] != 'beta'),
                           ('body', 'different'), ('assets', []), ('tag_name', 'wrong')]:
            with self.subTest(field=key), self.assertRaises(ValueError):
                verify(dict(self.public, **{key: value}))
        for key, value in [('digest', 'sha256:' + '0'*64), ('state', 'open'),
                           ('browser_download_url', 'https://example.invalid/file')]:
            data = deepcopy(self.public)
            data['assets'][0][key] = value
            with self.subTest(field=key), self.assertRaises(ValueError):
                verify(data)

    def test_retrieved_metadata_and_payload_must_match(self):
        folder = self.root / 'readback'
        shutil.copytree(self.directory, folder)

        def verify():
            return verify_downloaded(folder, self.directory, self.v, self.commit, self.fingerprint)
        self.assertEqual(verify(), self.manifest['files'])
        (folder / self.zip.name).write_bytes(b'changed')
        with self.assertRaises(ValueError):
            verify()
        (folder / MANIFEST).write_bytes(b'{}')
        with self.assertRaisesRegex(ValueError, 'metadata'):
            verify()

    def test_only_the_authorized_trial_can_publish_without_manual_sign_off(self):
        beta = dict(self.v, major=0, minor=1, patch=0, prerelease=['beta', '1'],
                    tag='v0.1.0-beta.1', semver='0.1.0-beta.1', channel='beta')
        # This temporary directory has no coverage or physical evidence.
        self.assertEqual(release_gate.check_scope(beta, self.fingerprint, self.root), 'beta-trial')
        for patch_number, number in ((0, None), (0, '2'), (1, '1')):
            semver = '0.1.' + str(patch_number) + ('-beta.' + number if number else '')
            other = dict(beta, patch=patch_number, tag='v' + semver, semver=semver,
                         prerelease=['beta', number] if number else [], channel='beta' if number else 'stable')
            self.assertEqual(release_gate.release_policy(other), 'full-acceptance')
            with self.assertRaises(FileNotFoundError):
                release_gate.check_scope(other, self.fingerprint, self.root)
        for key, value in [('tag', 'v0.1.0'), ('channel', 'stable'), ('prerelease', []), ('patch', 1)]:
            with self.subTest(field=key), self.assertRaises(ValueError):
                release_gate.release_policy(dict(beta, **{key: value}))

    def test_trial_runs_the_real_installer_gate_even_with_no_acceptance_files(self):
        # Keep the original Beta 1 policy regression active on later releases.
        if release_gate.release_policy(self.v) != 'beta-trial':
            self.directory = self.root / 'trial'
            self.directory.mkdir()
            self.prepare(dict(self.v, major=0, minor=1, patch=0, prerelease=['beta', '1'],
                              tag='v0.1.0-beta.1', semver='0.1.0-beta.1', channel='beta',
                              marketing='0.1.0', title='Axiom 0.1.0 Beta 1'))
        self.directory.rename(self.root / 'dist')
        inspection = self.root / 'artifacts/distribution/Inspection.json'
        inspection.parent.mkdir(parents=True)
        self.inspection.rename(inspection)
        notes = self.root / 'Docs/ReleaseNotes' / (self.v['tag'] + '.md')
        notes.parent.mkdir(parents=True)
        body = ('# ' + self.v['title'] + '\n<!-- axiom-previous-release: initial -->\n'
                'Temporary installation control data only. Test signature ad-hoc and ticket no-verified-staple.')
        notes.write_text(body)
        (self.root / 'CHANGELOG.md').write_text(self.v['title'])
        history = dict(sourceCommit=self.commit, notesComparisonBase='initial', historyChecksPassed=True)
        with patch.object(release_gate, 'ROOT', self.root), patch.object(release_gate, 'git_head', return_value=self.commit), \
                patch.object(release_gate, 'source_fingerprint', return_value=self.fingerprint), \
                patch.object(release_gate, 'inspect_repository_history', return_value=history), \
                patch.object(release_gate, 'version', return_value=self.v), \
                patch('sys.argv', ['release_gate.py']), redirect_stdout(io.StringIO()):
            release_gate.main()
            receipt = json.loads((self.root / 'artifacts/ReleaseHistoryValidation.json').read_text())
            self.assertTrue(receipt['releaseGatePassed'])
            self.assertFalse(receipt['fullReleaseGatePassed'])
            self.assertFalse(receipt['featureAndPhysicalAcceptanceRequired'])
            self.assertEqual(receipt['policy'], 'beta-trial')
            for text in [body.replace('initial', 'v0.0.9'), body.replace('ad-hoc', 'developer-id'),
                         body + ' UNRELEASED', body.replace('no-verified-staple', 'validated-staple')]:
                notes.write_text(text)
                with self.assertRaises(SystemExit):
                    release_gate.main()
            notes.write_text(body)
            (self.root / 'dist' / self.zip.name).write_bytes(b'substituted')
            with self.assertRaisesRegex(SystemExit, 'digests'):
                release_gate.main()

    def test_no_empty_category_or_virtual_machine_counts_as_physical_acceptance(self):
        reference = {'record': 'file-tree/directory/byte-control', 'sha256': checksum(self.data)}
        data = {'sourceFingerprint': self.fingerprint, 'target': self.v['tag'], 'build': self.v['build']}
        for name in ACCEPTANCE_CATEGORIES:
            data[name] = {'status': 'passed', 'evidence': [reference]}
        data['physicalMac']['environment'] = dict(architecture='arm64', model='VirtualMac2,1',
                                                  macOS='27.0.1', physicalHardware=False)
        with self.assertRaisesRegex(ValueError, 'physical'):
            check_acceptance(data, self.v, self.fingerprint, self.root)
        for name in ACCEPTANCE_CATEGORIES:
            with self.subTest(category=name), self.assertRaisesRegex(ValueError, 'Missing evidence'):
                check_acceptance(dict(data, **{name: dict(status='passed', evidence=[])}),
                                 self.v, self.fingerprint, self.root)

    def test_stale_and_missing_per_feature_evidence_rejected(self):
        item = {'record': 'file-tree/directory/byte-control', 'sha256': checksum(self.data),
                'build': self.v['build'], 'sourceFingerprint': self.fingerprint,
                'acceptance': 'passed', 'scope': 'Temporary metadata parser test only'}
        data = {'target': self.v['tag'], 'developmentCheckpoint': {'build': self.v['build']},
                'requirements': [{'id': 'fixture', 'evidence': [item]}]}
        check_feature_records(data, self.v, self.fingerprint, self.root)
        for k, value in [('record', '../unrelated'), ('sha256', '0'*64), ('sourceFingerprint', '3'*64),
                         ('build', 0), ('acceptance', 'pending'), ('scope', '')]:
            with self.subTest(field=k), self.assertRaises(ValueError):
                data['requirements'][0]['evidence'] = [dict(item, **{k: value})]
                check_feature_records(data, self.v, self.fingerprint, self.root)


if __name__ == '__main__':
    unittest.main(verbosity=2)
