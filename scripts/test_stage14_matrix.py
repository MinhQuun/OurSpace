import unittest

import stage14_matrix as matrix


class AcceptanceEvidence(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tables = matrix.source_tables()

    def test_source_and_working_ledgers(self):
        for kind, sources in self.tables.items():
            with self.subTest(kind=kind):
                matrix.validate(matrix.read(matrix.path(kind)), sources)

    def test_rejects_drift_and_unsubstantiated_results(self):
        key = "AC-M01-01"
        source = self.tables["AC"][key]
        row = matrix.initial("AC", source)
        for rows in ([], [row, row], [dict(row, scope="")],
                     [dict(row, family="P0-M01-02")], [dict(row, id="AC-M01-00")],
                     [dict(row, desktop="PASS")], [dict(row, mobile="SKIP")],
                     [dict(row, desktop="BLOCKED")]):
            with self.assertRaises(ValueError):
                matrix.validate(rows, {key: source})
