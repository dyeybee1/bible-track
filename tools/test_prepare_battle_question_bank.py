import json
import tempfile
import unittest
from pathlib import Path

import prepare_battle_question_bank as bank


class PrepareBattleQuestionBankTest(unittest.TestCase):
    def test_source_bank_is_valid_and_eligibility_is_language_specific(self):
        records, report = bank.load_bank()
        self.assertEqual(73, report["book_count"])
        self.assertEqual(4293, len(records))
        self.assertEqual(4293, report["question_count"])
        for language in ("en", "fil"):
            self.assertEqual(68, len(report["eligibility"][language]["5"]))
            self.assertEqual(62, len(report["eligibility"][language]["10"]))
            self.assertEqual(57, len(report["eligibility"][language]["15"]))
        self.assertEqual(report["content_sha256"], bank.load_bank()[1]["content_sha256"])
        self.assertEqual(
            "25f689aa268c1e224a52e8eba178dc1b496b38a963e04630d08f9be2de9b72fb",
            report["content_sha256"],
        )

    def test_seed_generation_is_deterministic(self):
        records, report = bank.load_bank()
        sql = bank.render_seed(records, report)
        self.assertEqual(
            sql,
            bank.render_seed(records, report),
        )
        self.assertIn(
            f"select private.seal_battle_question_bank('{report['bank_version']}');",
            sql,
        )
        self.assertLess(sql.index("insert into private.battle_book_eligibility"),
                        sql.index("select private.seal_battle_question_bank"))
        self.assertLess(sql.index("select private.seal_battle_question_bank"),
                        sql.index("commit;"))
        self.assertNotIn("insert into private.battle_question_bank_control", sql)

    def test_generated_ids_match_the_source_coordinates(self):
        records, _ = bank.load_bank()
        for row in records:
            self.assertEqual(
                f"{row['book_id']}:{row['chapter']:03d}:{row['source_ordinal']:03d}",
                row["question_id"],
            )

    def test_fixture_canonical_hash_matches_database_regression_vector(self):
        payload = {
            "question_en": "Sample question?",
            "options_en": ["Yes", "No"],
            "answer_index": 0,
            "explanation_en": "Sample explanation.",
            "question_fil": "Halimbawang tanong?",
            "options_fil": ["Oo", "Hindi"],
            "explanation_fil": "Halimbawang paliwanag.",
        }
        import hashlib

        self.assertEqual(
            "5137027c6efc24d4a155494e04d62fa958d085427a7a90ba70fabe21a1a21c26",
            hashlib.sha256(bank._canonical(payload)).hexdigest(),
        )

    def test_duplicate_json_keys_are_rejected(self):
        with self.assertRaisesRegex(bank.BankValidationError, "duplicate JSON object key"):
            json.loads('{"chapters":{},"chapters":{}}', object_pairs_hook=bank._unique_object)

    def test_bad_answer_index_is_reported_not_silently_skipped(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "gen.json"
            path.write_text(
                json.dumps(
                    {
                        "chapters": {
                            "1": [
                                {
                                    "q": {"en": "Q?", "fil": "Tanong?"},
                                    "options": {"en": ["A", "B"], "fil": ["A", "B"]},
                                    "answer": 2,
                                    "explanation": {"en": "Why", "fil": "Bakit"},
                                }
                            ]
                        }
                    }
                ),
                encoding="utf-8",
            )
            with self.assertRaises(bank.BankValidationError) as raised:
                bank.load_bank(Path(temp), {"gen": 50})
            self.assertIn("answer index 2 is outside an option list", str(raised.exception))

    def test_unknown_book_is_reported(self):
        with tempfile.TemporaryDirectory() as temp:
            (Path(temp) / "xyz.json").write_text('{"chapters":{}}', encoding="utf-8")
            with self.assertRaises(bank.BankValidationError) as raised:
                bank.load_bank(Path(temp), {"gen": 50})
            self.assertIn("question file has unknown book ID xyz", str(raised.exception))


if __name__ == "__main__":
    unittest.main()
