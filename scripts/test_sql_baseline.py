"""Fast manifest checks, also run in Quality's test:requirements step."""
import json
import re
import tempfile
import unittest
from pathlib import Path

from migrate_db import incremental_files, read_baseline


class BaselineTests(unittest.TestCase):
    def test_application_tables_have_one_entry_point(self):
        checksum, files = read_baseline()
        # A fresh CI database alone cannot detect an edit to a released baseline.
        self.assertEqual(
            checksum,
            '8bad6b17058d9d27df6107251324648889da6e4ff049d34ae7fd867eec78dcbf',
            'The published baseline is immutable. Add a migration instead.',
        )
        declarations = [
            (path, name)
            for path, body in files.items()
            for name in re.findall(r'^CREATE TABLE (\w+\.\w+)\s+\(', body, re.MULTILINE)
        ]
        self.assertEqual({path for path, _ in declarations}, {'schema/tables.sql'})
        self.assertEqual(len(declarations), 202)
        self.assertEqual(len(set(declarations)), len(declarations))

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        (self.root / 'schema').mkdir()
        self.files = ['schema/a.sql', 'schema/b.sql']
        for i, name in enumerate(self.files):
            (self.root / name).write_bytes(f'SELECT {i};\n'.encode())

    def digest(self, files):
        (self.root / 'manifest.json').write_text(json.dumps(files), encoding='utf-8')
        return read_baseline(self.root)[0]

    def test_order_and_content_matter_but_checkout_line_endings_do_not(self):
        original = self.digest(self.files)
        self.assertNotEqual(original, self.digest(self.files[::-1]))
        path = self.root / self.files[0]
        path.write_bytes(b'SELECT 0;\r\n')
        self.assertEqual(original, self.digest(self.files))
        path.write_bytes(b'SELECT 1;\n')
        self.assertNotEqual(original, self.digest(self.files))

    def test_incomplete_duplicate_missing_and_external_paths_are_rejected(self):
        for files in (
            [],
            self.files[:1],
            self.files + self.files,
            self.files + ['schema/missing.sql'],
            self.files + ['schema/../seeds/local_accounts.sql'],
            self.files + ['seeds/local_accounts.sql'],
        ):
            with self.subTest(files=files), self.assertRaises(ValueError):
                self.digest(files)

    def test_future_migrations_are_flat_and_sorted(self):
        directory = self.root / 'migrations'
        directory.mkdir()
        self.assertEqual(incremental_files(directory), [])
        files = [directory / '0001_platform_first.sql', directory / '0002_platform_second.sql']
        for path in reversed(files):
            path.write_text('SELECT 1;', encoding='utf-8')
        self.assertEqual(incremental_files(directory), files)
        (directory / 'nested').mkdir()
        (directory / 'nested/0003_platform_nested.sql').touch()
        with self.assertRaises(ValueError):
            incremental_files(directory)
