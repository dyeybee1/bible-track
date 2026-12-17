begin;
select no_plan();

select is(
  private.canonical_battle_json('{"z":1,"a":"é"}'::jsonb),
  '{"a":"é","z":1}',
  'canonical JSON uses sorted keys, compact separators, and UTF-8 text'
);
select is(
  pg_catalog.encode(pg_catalog.sha256(pg_catalog.convert_to(
    private.canonical_battle_json(pg_catalog.jsonb_build_object(
      'question_en', 'Sample question?',
      'options_en', array['Yes','No'],
      'answer_index', 0,
      'explanation_en', 'Sample explanation.',
      'question_fil', 'Halimbawang tanong?',
      'options_fil', array['Oo','Hindi'],
      'explanation_fil', 'Halimbawang paliwanag.'
    )), 'UTF8')), 'hex'),
  '5137027c6efc24d4a155494e04d62fa958d085427a7a90ba70fabe21a1a21c26',
  'database canonicalization matches the importer question hash'
);
select throws_ok(
  $$insert into private.battle_question_bank_versions (
      bank_version, content_sha256, source_question_count, sealed_at
    ) values (
      'v1-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
      'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa', 1,
      pg_catalog.clock_timestamp()
    )$$,
  '55000', null,
  'a new version cannot be inserted already sealed'
);

create function pg_temp.add_battle_bank_fixture(
  p_version text,
  p_manifest_hash text,
  p_question_hash text,
  p_expected_count integer,
  p_gen_count integer
) returns void
language plpgsql
as $fixture$
begin
  insert into private.battle_question_bank_versions (
    bank_version, content_sha256, source_question_count
  ) values (p_version, p_manifest_hash, p_expected_count);
  insert into private.battle_questions (
    bank_version, question_id, book_id, chapter, source_ordinal,
    question_en, options_en, answer_index, explanation_en,
    question_fil, options_fil, explanation_fil, content_sha256
  ) values (
    p_version, 'gen:001:001', 'gen', 1, 1,
    'Sample question?', array['Yes','No'], 0, 'Sample explanation.',
    'Halimbawang tanong?', array['Oo','Hindi'], 0,
    'Halimbawang paliwanag.', p_question_hash
  );
  insert into private.battle_book_eligibility (
    bank_version, language, book_id, available_question_count
  )
  select p_version, langs.language, b.book_id,
         case when b.book_id = 'gen' then p_gen_count else 0 end
  from private.bible_books b
  cross join (values ('en'::text), ('fil'::text)) as langs(language);
end;
$fixture$;

select lives_ok(
  $$select pg_temp.add_battle_bank_fixture(
    'v1-48ce99d3a283eafca9df6e5b2a7edd84fae81606c08287983ef8a73b57885f44',
    '48ce99d3a283eafca9df6e5b2a7edd84fae81606c08287983ef8a73b57885f44',
    '5137027c6efc24d4a155494e04d62fa958d085427a7a90ba70fabe21a1a21c26',
    1, 1
  )$$,
  'a valid synthetic bank can be populated while unsealed'
);
select lives_ok(
  $$select private.seal_battle_question_bank(
    'v1-48ce99d3a283eafca9df6e5b2a7edd84fae81606c08287983ef8a73b57885f44'
  )$$,
  'a complete synthetic bank seals after count, eligibility, and hash validation'
);
select ok(
  (select sealed_at is not null
   from private.battle_question_bank_versions
   where bank_version = 'v1-48ce99d3a283eafca9df6e5b2a7edd84fae81606c08287983ef8a73b57885f44'),
  'sealing records a server timestamp'
);
select is(
  (select active_bank_version from private.battle_question_bank_control where singleton),
  'v1-48ce99d3a283eafca9df6e5b2a7edd84fae81606c08287983ef8a73b57885f44',
  'sealing atomically activates the validated version'
);

select throws_ok(
  $$insert into private.battle_questions (
      bank_version, question_id, book_id, chapter, source_ordinal,
      question_en, options_en, answer_index, explanation_en,
      question_fil, options_fil, explanation_fil, content_sha256
    ) values (
      'v1-48ce99d3a283eafca9df6e5b2a7edd84fae81606c08287983ef8a73b57885f44',
      'gen:001:002', 'gen', 1, 2, 'Q2?', array['A','B'], 0, 'Why',
      'T2?', array['Oo','Hindi'], 0, 'Bakit', repeat('0', 64)
    )$$,
  '55000', null,
  'a sealed bank rejects new question rows'
);
select throws_ok(
  $$insert into private.battle_book_eligibility (
      bank_version, language, book_id, available_question_count
    ) values (
      'v1-48ce99d3a283eafca9df6e5b2a7edd84fae81606c08287983ef8a73b57885f44',
      'en', 'exo', 0
    )$$,
  '55000', null,
  'a sealed bank rejects new eligibility rows'
);
select throws_ok(
  $$update private.battle_book_eligibility set available_question_count = 1
    where bank_version = 'v1-48ce99d3a283eafca9df6e5b2a7edd84fae81606c08287983ef8a73b57885f44'$$,
  '55000', null,
  'a sealed bank rejects eligibility updates'
);
select throws_ok(
  $$delete from private.battle_book_eligibility
    where bank_version = 'v1-48ce99d3a283eafca9df6e5b2a7edd84fae81606c08287983ef8a73b57885f44'$$,
  '55000', null,
  'a sealed bank rejects eligibility deletes'
);
select throws_ok(
  $$delete from private.battle_question_bank_versions
    where bank_version = 'v1-48ce99d3a283eafca9df6e5b2a7edd84fae81606c08287983ef8a73b57885f44'$$,
  '55000', null,
  'a sealed bank version cannot be deleted'
);

select lives_ok(
  $$select pg_temp.add_battle_bank_fixture(
    'v1-1111111111111111111111111111111111111111111111111111111111111111',
    '1111111111111111111111111111111111111111111111111111111111111111',
    '5137027c6efc24d4a155494e04d62fa958d085427a7a90ba70fabe21a1a21c26',
    2, 1
  )$$,
  'an incomplete bank can remain unsealed during preparation'
);
select throws_ok(
  $$select private.seal_battle_question_bank(
    'v1-1111111111111111111111111111111111111111111111111111111111111111'
  )$$,
  '23514', null,
  'sealing rejects an incorrect question count'
);

select lives_ok(
  $$select pg_temp.add_battle_bank_fixture(
    'v1-2222222222222222222222222222222222222222222222222222222222222222',
    '2222222222222222222222222222222222222222222222222222222222222222',
    '5137027c6efc24d4a155494e04d62fa958d085427a7a90ba70fabe21a1a21c26',
    1, 2
  )$$,
  'eligibility fixture can be loaded before validation'
);
select throws_ok(
  $$select private.seal_battle_question_bank(
    'v1-2222222222222222222222222222222222222222222222222222222222222222'
  )$$,
  '23514', null,
  'sealing rejects inconsistent per-book eligibility counts'
);

select lives_ok(
  $$select pg_temp.add_battle_bank_fixture(
    'v1-3333333333333333333333333333333333333333333333333333333333333333',
    '3333333333333333333333333333333333333333333333333333333333333333',
    repeat('0', 64), 1, 1
  )$$,
  'bad-hash fixture remains isolated and unsealed'
);
select throws_ok(
  $$select private.seal_battle_question_bank(
    'v1-3333333333333333333333333333333333333333333333333333333333333333'
  )$$,
  '23514', null,
  'sealing rejects an invalid per-question content hash'
);

select lives_ok(
  $$select pg_temp.add_battle_bank_fixture(
    'v1-4444444444444444444444444444444444444444444444444444444444444444',
    '4444444444444444444444444444444444444444444444444444444444444444',
    '5137027c6efc24d4a155494e04d62fa958d085427a7a90ba70fabe21a1a21c26',
    1, 1
  )$$,
  'manifest-mismatch fixture remains isolated and unsealed'
);
select throws_ok(
  $$select private.seal_battle_question_bank(
    'v1-4444444444444444444444444444444444444444444444444444444444444444'
  )$$,
  '23514', null,
  'sealing rejects a content hash that differs from the canonical manifest'
);

select * from finish();
rollback;
