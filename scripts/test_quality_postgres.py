"""Quality must cover each original database test exactly once."""
from collections import Counter
import unittest
from unittest.mock import patch

import quality_postgres as quality


class QualityPostgresTests(unittest.TestCase):
    def test_disjoint_full_suite(self):
        original = unittest.defaultTestLoader.loadTestsFromNames([
            'integration_db', 'm08_reveal_integration', 'm08_workspace_integration',
            'm09_interaction_integration',
        ])
        expected = [t.id() for module in original for suite in module for t in suite]
        self.assertTrue(expected)
        original = list(quality.discover())
        self.assertCountEqual(expected, [t.id() for t in original])
        groups = quality.partition(original)
        self.assertEqual(set(groups), {1, 2, 3, 4})
        self.assertEqual(Counter(t.id() for t in original),
                         Counter(t.id() for group in groups.values() for t in group))
        self.assertEqual(len(original), len({t.id() for t in original}))

    def test_missing_or_overlapping_assignment_fails(self):
        for prefixes in ((), ('photobooks_', 'platform')):
            with self.subTest(prefixes=prefixes), patch.dict(quality.SHARDS, {1: prefixes}):
                with self.assertRaisesRegex(ValueError, 'Invalid Quality assignment'):
                    quality.partition(quality.discover())

    def test_duplicate_test_fails(self):
        cases = list(quality.discover())
        with self.assertRaisesRegex(ValueError, 'Invalid Quality assignment'):
            quality.partition(cases + [cases[0]])
