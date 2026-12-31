#!/usr/bin/env python3
"""Exercise the actual offline guide installer and reject invalid inventories."""
import json
from pathlib import Path
import shutil
import tempfile
import unittest

from installed_docs import INDEX, ROOT, install, inventory, materialize, source_files, verify


class OfflineGuides(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix='Axiom 课程 ')
        self.addCleanup(temp.cleanup)
        self.parent = Path(temp.name)
        self.root = self.parent / 'Resources'
        self.root.mkdir()
        self.receipt = install(self.root)

    def test_relocate_all_resources_without_checkout_files(self):
        moved = self.parent / 'Moved App.app' / 'Contents' / 'Resources'
        moved.parent.mkdir(parents=True)
        self.root.rename(moved)
        self.assertEqual(self.receipt, verify(moved))
        self.assertEqual((moved / 'Docs/OfflineLibrary.json').read_bytes(), materialize()[INDEX])
        self.assertEqual(set(self.receipt['schemaNames']), {p.name for p in (ROOT / 'Schema').glob('*.schema.json')})
        self.assertTrue({'AGENTS.md', 'Docs/ThirdPartyNotices.txt', 'Docs/AgentAPI.md'} <= set(self.receipt['files']))
        self.assertIn('](Docs/AgentAPI.md)', (moved / 'AGENTS.md').read_text())
        self.assertIn('](Schema/workspace.schema.json)', (moved / 'AGENTS.md').read_text())
        self.assertNotIn('](Evidence/', (moved / 'Docs/ListPlotting.md').read_text())
        self.assertFalse(any(p.suffix in ('.log', '.zip', '.xml') for p in moved.rglob('*')))

    def test_development_logs_must_not_enter_installer(self):
        (self.root / 'Docs/Evidence').mkdir()
        with self.assertRaises(ValueError):
            verify(self.root)

    def test_unused_extra_file_rejected(self):
        (self.root / 'Examples/untracked.axiom').write_text('{}')
        with self.assertRaises(ValueError):
            verify(self.root)

    def test_guide_corruption_rejected(self):
        (self.root / 'Docs/AgentAPI.md').write_text('replaced')
        with self.assertRaises(ValueError):
            verify(self.root)

    def test_missing_notices_rejected(self):
        (self.root / 'Docs/ThirdPartyNotices.txt').rename(self.parent / 'notices')
        with self.assertRaises(ValueError):
            verify(self.root)

    def test_schema_mismatch_rejected(self):
        (self.root / 'Schema/geometry.schema.json').write_text('{}')
        with self.assertRaises(ValueError):
            verify(self.root)

    def test_symlink_to_original_is_not_a_copy(self):
        p = self.root / 'AGENTS.md'
        backup = self.parent / 'original'
        p.rename(backup)
        p.symlink_to(backup)
        with self.assertRaises(ValueError):
            verify(self.root)

    def test_existing_resources_never_overlaid(self):
        with self.assertRaises(ValueError):
            install(self.root)
        self.assertEqual(self.receipt, verify(self.root))

    def test_bad_input_paths_duplicates_and_missing_required_topics(self):
        source = self.parent / 'source'
        for item in source_files():
            target = source / item.relative_to(ROOT)
            target.parent.mkdir(exist_ok=True, parents=True)
            shutil.copyfile(item, target)
        self.assertEqual(inventory(source), inventory())
        for extra in ('Docs/../AGENTS.md', 'Docs/DevelopmentProgress.md', 'Docs/AgentAPI.md',
                      'Docs/Evidence/log.zip', '/Documents/personal.md', None):
            with self.subTest(path=extra):
                data = inventory()
                if extra is None:
                    data['items'] = [row for row in data['items'] if row['path'] != 'Docs/AgentAPI.md']
                else:
                    data['items'].append(dict(title='Warning', section='test', path=extra))
                (source / INDEX).write_text(json.dumps(data))
                with self.assertRaises(ValueError):
                    inventory(source)


if __name__ == '__main__':
    unittest.main(verbosity=2)
