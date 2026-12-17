#!/usr/bin/env python3
"""Validate the existing bilingual quiz bank and generate its private SQL seed.

Uses only the Python standard library. The source JSON files are read-only.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
import unicodedata
from collections import defaultdict
from pathlib import Path
from typing import Any


ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / "assets" / "questions"
CATALOG_SQL = ROOT / "supabase" / "migrations" / "20261215000200_reading_profiles_and_progress.sql"
SEED_MIGRATION = ROOT / "supabase" / "migrations" / "20261217000200_battle_question_bank_v1.sql"
EXPECTED_TOTAL = 4293
BOOK_ROW = re.compile(r"\('([a-z0-9]+)',\s*(\d+)\)")


class BankValidationError(ValueError):
    pass


def _unique_object(pairs: list[tuple[str, Any]]) -> dict[str, Any]:
    result: dict[str, Any] = {}
    for key, value in pairs:
        if key in result:
            raise BankValidationError(f"duplicate JSON object key: {key!r}")
        result[key] = value
    return result


def load_catalog(path: Path = CATALOG_SQL) -> dict[str, int]:
    sql = path.read_text(encoding="utf-8")
    marker = "insert into private.bible_books (book_id, chapter_count) values"
    start = sql.lower().find(marker)
    if start < 0:
        raise BankValidationError(f"could not find Bible book catalog in {path}")
    rows = BOOK_ROW.findall(sql[start:])
    catalog: dict[str, int] = {}
    for book_id, count in rows:
        if book_id in catalog:
            raise BankValidationError(f"duplicate catalog book ID: {book_id}")
        catalog[book_id] = int(count)
    if len(catalog) != 73:
        raise BankValidationError(f"expected 73 catalog books, found {len(catalog)}")
    return catalog


def _canonical(value: Any) -> bytes:
    return json.dumps(
        value, ensure_ascii=False, sort_keys=True, separators=(",", ":")
    ).encode("utf-8")


def _normalized_prompt(value: str) -> str:
    normalized = unicodedata.normalize("NFKC", value).casefold()
    return "".join(ch for ch in normalized if ch.isalnum())


def load_bank(
    asset_dir: Path = ASSETS, catalog: dict[str, int] | None = None
) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    catalog = catalog or load_catalog()
    failures: list[str] = []
    files = sorted(asset_dir.glob("*.json"), key=lambda p: p.stem)
    found_ids = {p.stem for p in files}
    expected_ids = set(catalog)
    for missing in sorted(expected_ids - found_ids):
        failures.append(f"missing question file for book {missing}")
    for extra in sorted(found_ids - expected_ids):
        failures.append(f"question file has unknown book ID {extra}")

    records: list[dict[str, Any]] = []
    for path in files:
        book_id = path.stem
        if book_id not in catalog:
            continue
        try:
            raw = json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=_unique_object)
        except (OSError, UnicodeError, json.JSONDecodeError, BankValidationError) as exc:
            failures.append(f"{path.name}: {exc}")
            continue
        if not isinstance(raw, dict) or set(raw) != {"chapters"} or not isinstance(raw["chapters"], dict):
            failures.append(f"{path.name}: expected an object containing only a chapters object")
            continue

        chapter_numbers: set[int] = set()
        for chapter_key, questions in raw["chapters"].items():
            if not isinstance(chapter_key, str) or not chapter_key.isdecimal() or int(chapter_key) < 1:
                failures.append(f"{path.name}: invalid chapter key {chapter_key!r}")
                continue
            chapter = int(chapter_key)
            if chapter in chapter_numbers:
                failures.append(f"{path.name}: duplicate numeric chapter {chapter}")
                continue
            chapter_numbers.add(chapter)
            if chapter > catalog[book_id]:
                failures.append(
                    f"{path.name}: chapter {chapter} exceeds catalog limit {catalog[book_id]}"
                )
                continue
            if not isinstance(questions, list):
                failures.append(f"{path.name}: chapter {chapter} must contain an array")
                continue

            for ordinal, question in enumerate(questions, start=1):
                location = f"{book_id} chapter {chapter} question {ordinal}"
                if not isinstance(question, dict) or set(question) != {"q", "options", "answer", "explanation"}:
                    failures.append(f"{location}: expected q/options/answer/explanation fields")
                    continue
                valid = True
                texts: dict[str, str] = {}
                explanations: dict[str, str] = {}
                options: dict[str, list[str]] = {}
                for lang in ("en", "fil"):
                    q_obj = question.get("q")
                    exp_obj = question.get("explanation")
                    opt_obj = question.get("options")
                    q_text = q_obj.get(lang) if isinstance(q_obj, dict) else None
                    exp_text = exp_obj.get(lang) if isinstance(exp_obj, dict) else None
                    lang_options = opt_obj.get(lang) if isinstance(opt_obj, dict) else None
                    if not isinstance(q_text, str) or not q_text.strip():
                        failures.append(f"{location}: missing/non-text {lang} question")
                        valid = False
                    else:
                        texts[lang] = q_text
                    if not isinstance(exp_text, str) or not exp_text.strip():
                        failures.append(f"{location}: missing/non-text {lang} explanation")
                        valid = False
                    else:
                        explanations[lang] = exp_text
                    if (
                        not isinstance(lang_options, list)
                        or len(lang_options) < 2
                        or any(not isinstance(item, str) or not item.strip() for item in lang_options)
                    ):
                        failures.append(f"{location}: {lang} options must be at least two non-empty strings")
                        valid = False
                    else:
                        options[lang] = lang_options
                answer = question.get("answer")
                if type(answer) is not int or answer < 0:
                    failures.append(f"{location}: answer must be a nonnegative integer")
                    valid = False
                elif any(answer >= len(options.get(lang, [])) for lang in ("en", "fil")):
                    failures.append(f"{location}: answer index {answer} is outside an option list")
                    valid = False
                if not valid:
                    continue

                question_id = f"{book_id}:{chapter:03d}:{ordinal:03d}"
                payload = {
                    "question_en": texts["en"],
                    "options_en": options["en"],
                    "answer_index": answer,
                    "explanation_en": explanations["en"],
                    "question_fil": texts["fil"],
                    "options_fil": options["fil"],
                    "explanation_fil": explanations["fil"],
                }
                content_hash = hashlib.sha256(_canonical(payload)).hexdigest()
                records.append(
                    {
                        "question_id": question_id,
                        "book_id": book_id,
                        "chapter": chapter,
                        "source_ordinal": ordinal,
                        **payload,
                        "content_sha256": content_hash,
                    }
                )

    if len(records) != EXPECTED_TOTAL:
        failures.append(
            f"audit baseline is {EXPECTED_TOTAL} valid questions; found {len(records)}"
        )
    seen_ids: set[str] = set()
    for record in records:
        if record["question_id"] in seen_ids:
            failures.append(f"duplicate generated question identifier {record['question_id']}")
        seen_ids.add(record["question_id"])

    ordered_book_ids = list(catalog)
    order = {book_id: i for i, book_id in enumerate(ordered_book_ids)}
    records.sort(key=lambda r: (order[r["book_id"]], r["chapter"], r["source_ordinal"]))

    normalized_prompts: dict[tuple[str, str], list[str]] = defaultdict(list)
    exact_payloads: dict[str, list[str]] = defaultdict(list)
    counts = {book_id: {"en": 0, "fil": 0} for book_id in ordered_book_ids}
    for record in records:
        for lang in ("en", "fil"):
            counts[record["book_id"]][lang] += 1
            normalized_prompts[(lang, _normalized_prompt(record[f"question_{lang}"]))].append(
                record["question_id"]
            )
        exact_payloads[record["content_sha256"]].append(record["question_id"])

    prompt_collisions = [
        {"language": lang, "question_ids": ids}
        for (lang, normalized), ids in sorted(normalized_prompts.items())
        if normalized and len(ids) > 1
    ]
    exact_duplicates = [ids for ids in exact_payloads.values() if len(ids) > 1]

    bank_manifest = {
        "source_question_count": len(records),
        "book_counts": counts,
        "records": [
            {key: value for key, value in r.items()}
            for r in records
        ],
    }
    content_sha256 = hashlib.sha256(_canonical(bank_manifest)).hexdigest()
    version = f"v1-{content_sha256}"
    report = {
        "book_count": len(catalog),
        "question_count": len(records),
        "content_sha256": content_sha256,
        "bank_version": version,
        "counts_by_book_and_language": counts,
        "eligibility": {
            lang: {
                str(size): [book_id for book_id in ordered_book_ids if counts[book_id][lang] >= size]
                for size in (5, 10, 15)
            }
            for lang in ("en", "fil")
        },
        "exact_duplicate_payload_groups": exact_duplicates,
        "normalized_question_text_collision_candidates": prompt_collisions,
        "validation_failures": failures,
    }
    if failures:
        raise BankValidationError(json.dumps(report, ensure_ascii=False, indent=2))
    return records, report


def _sql_literal(value: str) -> str:
    if "\x00" in value:
        raise BankValidationError("PostgreSQL text values cannot contain NUL characters")
    return "'" + value.replace("'", "''") + "'"


def _sql_text_array(values: list[str]) -> str:
    return "ARRAY[" + ", ".join(_sql_literal(value) for value in values) + "]::text[]"


def render_seed(records: list[dict[str, Any]], report: dict[str, Any]) -> str:
    version = _sql_literal(report["bank_version"])
    content_hash = _sql_literal(report["content_sha256"])
    chunks: list[str] = [
        "-- Generated by tools/prepare_battle_question_bank.py; do not edit by hand.",
        f"-- Bank version: {report['bank_version']}",
        f"-- Canonical SHA-256: {report['content_sha256']}",
        "-- Question content is copied from the offline assets; those assets are intentionally unchanged.",
        "begin;",
        "",
        "insert into private.battle_question_bank_versions (",
        "  bank_version, content_sha256, source_question_count",
        ") values (",
        f"  {version}, {content_hash}, {len(records)}",
        ");",
        "",
    ]
    columns = (
        "bank_version, question_id, book_id, chapter, source_ordinal, "
        "question_en, options_en, answer_index, explanation_en, "
        "question_fil, options_fil, explanation_fil, content_sha256"
    )
    for offset in range(0, len(records), 150):
        chunk = records[offset : offset + 150]
        chunks.append(f"insert into private.battle_questions ({columns}) values")
        values = []
        for record in chunk:
            values.append(
                "  ("
                + ", ".join(
                    [
                        version,
                        _sql_literal(record["question_id"]),
                        _sql_literal(record["book_id"]),
                        str(record["chapter"]),
                        str(record["source_ordinal"]),
                        _sql_literal(record["question_en"]),
                        _sql_text_array(record["options_en"]),
                        str(record["answer_index"]),
                        _sql_literal(record["explanation_en"]),
                        _sql_literal(record["question_fil"]),
                        _sql_text_array(record["options_fil"]),
                        _sql_literal(record["explanation_fil"]),
                        _sql_literal(record["content_sha256"]),
                    ]
                )
                + ")"
            )
        chunks.append(",\n".join(values) + ";")
        chunks.append("")

    eligibility_values = []
    for book_id, language_counts in report["counts_by_book_and_language"].items():
        for language in ("en", "fil"):
            eligibility_values.append(
                f"  ({version}, {_sql_literal(language)}, {_sql_literal(book_id)}, {language_counts[language]})"
            )
    chunks.extend(
        [
            "insert into private.battle_book_eligibility (",
            "  bank_version, language, book_id, available_question_count",
            ") values",
            ",\n".join(eligibility_values) + ";",
            "",
            "-- This function validates hashes, counts, and eligibility, then seals and activates the bank.",
            f"select private.seal_battle_question_bank({version});",
            "",
            "commit;",
            "",
        ]
    )
    return "\n".join(chunks)


def print_report(report: dict[str, Any]) -> None:
    compact = dict(report)
    compact.pop("counts_by_book_and_language")
    compact["eligibility_counts"] = {
        lang: {size: len(books) for size, books in thresholds.items()}
        for lang, thresholds in report["eligibility"].items()
    }
    print(json.dumps(compact, ensure_ascii=False, indent=2))


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--write-migration", action="store_true", help="write the generated immutable seed migration")
    mode.add_argument("--check-migration", action="store_true", help="verify the seed migration exactly matches current assets")
    parser.add_argument("--output", type=Path, default=SEED_MIGRATION, help="seed migration path")
    args = parser.parse_args()

    try:
        records, report = load_bank()
        sql = render_seed(records, report)
        if args.write_migration:
            args.output.parent.mkdir(parents=True, exist_ok=True)
            args.output.write_text(sql, encoding="utf-8", newline="\n")
        elif args.check_migration:
            actual = args.output.read_text(encoding="utf-8")
            if actual != sql:
                raise BankValidationError(f"generated migration differs from {args.output}")
        print_report(report)
        if args.write_migration:
            print(f"WROTE {args.output}")
        elif args.check_migration:
            print(f"DETERMINISTIC MATCH {args.output}")
        return 0
    except (OSError, BankValidationError) as exc:
        print(str(exc), file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
