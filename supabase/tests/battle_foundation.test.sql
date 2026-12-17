begin;
select no_plan();

select is(
  (select pg_catalog.count(*)::integer from private.battle_question_bank_versions),
  1,
  'one immutable Battle bank version is installed by the seed'
);
select is(
  (select source_question_count from private.battle_question_bank_versions),
  4293,
  'bank metadata records the validated source question count'
);
select ok(
  (select sealed_at is not null from private.battle_question_bank_versions),
  'the imported production bank is sealed'
);
select is(
  (select pg_catalog.count(*)::integer from private.battle_questions),
  4293,
  'the private bank contains all source questions'
);
select is(
  (select pg_catalog.count(*)::integer from private.battle_book_eligibility),
  146,
  'eligibility contains both language rows for all 73 books'
);
select is(
  (select pg_catalog.count(*)::integer from private.battle_book_eligibility
   where available_question_count >= 15),
  114,
  '57 books meet the 15-question threshold in each language'
);
select is(
  (select pg_catalog.count(*)::integer from private.battle_book_eligibility
   where available_question_count >= 10),
  124,
  '62 books meet the 10-question threshold in each language'
);
select is(
  (select pg_catalog.count(*)::integer from private.battle_book_eligibility
   where available_question_count >= 5),
  136,
  '68 books meet the 5-question threshold in each language'
);
select is(
  (select active_bank_version from private.battle_question_bank_control
   where singleton),
  (select bank_version from private.battle_question_bank_versions),
  'the active bank pointer targets the seeded immutable version'
);
select is(
  (select pg_catalog.count(*)::integer from private.bible_books),
  73,
  'the existing Bible catalog remains complete'
);

select is(
  (select pg_catalog.count(*)::integer from pg_catalog.pg_class c
   join pg_catalog.pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'private'
     and c.relname like 'battle_%'
     and c.relkind = 'r'
     and c.relrowsecurity),
  14,
  'RLS is enabled on every Battle table'
);
select is(
  has_schema_privilege('authenticated', 'private', 'USAGE'),
  false,
  'authenticated clients cannot use the private schema directly'
);
select is(
  has_table_privilege('authenticated', 'private.battle_questions', 'SELECT'),
  false,
  'authenticated clients cannot read the answer bank directly'
);
select is(
  has_table_privilege('authenticated', 'private.battle_answers', 'INSERT'),
  false,
  'authenticated clients cannot insert answers directly'
);
select is(
  has_table_privilege('anon', 'private.battle_rooms', 'SELECT'),
  false,
  'anonymous clients cannot read Battle rooms directly'
);
select is(
  has_function_privilege('authenticated',
    'private.seal_battle_question_bank(text)', 'EXECUTE'),
  false,
  'authenticated clients cannot seal or administer a question bank'
);
set local role anon;
select throws_ok(
  'select * from private.battle_questions limit 1',
  '42501', null,
  'the effective anon role cannot read private Battle questions'
);
select throws_ok(
  'insert into private.battle_join_attempts (user_id) values (auth.uid())',
  '42501', null,
  'the effective anon role cannot write private Battle data'
);
reset role;
set local role authenticated;
select throws_ok(
  'select * from private.battle_answers limit 1',
  '42501', null,
  'the effective authenticated role cannot read answer keys or submissions'
);
select throws_ok(
  'select private.seal_battle_question_bank(''v1-0000000000000000000000000000000000000000000000000000000000000000'')',
  '42501', null,
  'the effective authenticated role cannot invoke bank administration'
);
reset role;
select is(
  pg_catalog.to_regprocedure('public.battle_create_room(text,smallint)') is null,
  true,
  'Phase 4B.1 exposes no gameplay RPC'
);
select is(
  (select pg_catalog.count(*)::integer
   from pg_catalog.pg_publication_tables
   where pubname = 'supabase_realtime'
     and schemaname = 'private'
     and tablename like 'battle_%'),
  0,
  'Battle tables are not published to Realtime'
);

select throws_ok(
  'update private.battle_questions set question_en = question_en',
  '55000', null,
  'bank rows cannot be updated after import'
);
select throws_ok(
  $$delete from private.battle_questions where (bank_version, question_id) =
    (select bank_version, question_id from private.battle_questions limit 1)$$,
  '55000', null,
  'sealed bank rows cannot be deleted'
);
select throws_ok(
  'update private.battle_question_bank_versions set sealed_at = null',
  '55000', null,
  'a sealed bank cannot be unsealed'
);
select throws_ok(
  'truncate table private.battle_book_eligibility',
  '55000', null,
  'TRUNCATE cannot bypass sealed bank row guards'
);
select throws_ok(
  $$insert into private.battle_questions (
      bank_version, question_id, book_id, chapter, source_ordinal,
      question_en, options_en, answer_index, explanation_en,
      question_fil, options_fil, explanation_fil, content_sha256
    ) select bank_version, question_id || ':999', book_id, chapter,
      source_ordinal, question_en, options_en, answer_index, explanation_en,
      question_fil, options_fil, explanation_fil, content_sha256
    from private.battle_questions limit 1$$,
  '55000', null,
  'sealed bank rows cannot be appended'
);

insert into private.battle_question_bank_versions (
  bank_version, content_sha256, source_question_count
) values (
  'v1-0000000000000000000000000000000000000000000000000000000000000000',
  '0000000000000000000000000000000000000000000000000000000000000000', 1
);
select throws_ok(
  $$insert into private.battle_questions (
      bank_version, question_id, book_id, chapter, source_ordinal,
      question_en, options_en, answer_index, explanation_en,
      question_fil, options_fil, explanation_fil, content_sha256
    ) values (
      'v1-0000000000000000000000000000000000000000000000000000000000000000',
      'gen:001:002', 'gen', 1, 1, 'Q?', array['A','B'], 0, 'Why',
      'T?', array['Oo','Hindi'], 0, 'Bakit',
      '0000000000000000000000000000000000000000000000000000000000000000'
    )$$,
  '23514', null,
  'question IDs cannot disagree with book, chapter, or ordinal columns'
);
select throws_ok(
  $$insert into private.battle_rooms (
      room_id, room_code_hash, bank_version, language, question_count, status
    ) values (
      '34000000-0000-4000-8000-000000000004', decode(repeat('01', 32), 'hex'),
      'v1-0000000000000000000000000000000000000000000000000000000000000000',
      'en', 5, 'waiting_for_player'
    )$$,
  '23514', null,
  'rooms cannot reference an unsealed bank'
);

insert into auth.users (id, email) values
  ('31000000-0000-4000-8000-000000000001', 'battle-a@example.test'),
  ('32000000-0000-4000-8000-000000000002', 'battle-b@example.test');

insert into private.battle_rooms (
  room_id, bank_version, language, question_count, status,
  current_question_no, waiting_expires_at
)
select
  '33000000-0000-4000-8000-000000000003', active_bank_version,
  'en', 5, 'question_open', 1, pg_catalog.clock_timestamp() + interval '10 minutes'
from private.battle_question_bank_control where singleton;

insert into private.battle_participants (room_id, slot, user_id) values
  ('33000000-0000-4000-8000-000000000003', 1,
   '31000000-0000-4000-8000-000000000001'),
  ('33000000-0000-4000-8000-000000000003', 2,
   '32000000-0000-4000-8000-000000000002');
select throws_ok(
  $$insert into private.battle_participants (room_id, slot, user_id)
    values ('33000000-0000-4000-8000-000000000003', 3,
            '31000000-0000-4000-8000-000000000001')$$,
  '23514', null,
  'a third participant slot is rejected'
);
select throws_ok(
  $$insert into private.battle_participants (room_id, slot, user_id)
    values ('33000000-0000-4000-8000-000000000003', 2,
            '31000000-0000-4000-8000-000000000001')$$,
  '23505', null,
  'a participant cannot occupy two slots in one room'
);
select throws_ok(
  $$insert into private.battle_rooms (
      room_id, room_code_hash, bank_version, language, question_count, status
    ) select '35000000-0000-4000-8000-000000000005',
      pg_catalog.decode(pg_catalog.repeat('02', 32), 'hex'),
      active_bank_version, 'en', 7, 'waiting_for_player'
    from private.battle_question_bank_control where singleton$$,
  '23514', null,
  'room settings reject unsupported question counts'
);

insert into private.battle_match_questions (room_id, question_no, bank_version, question_id)
select '33000000-0000-4000-8000-000000000003', 1, q.bank_version, q.question_id
from private.battle_questions q
where q.bank_version = (select active_bank_version
                        from private.battle_question_bank_control where singleton)
order by q.question_id
limit 1;

insert into private.battle_answers (
  room_id, question_no, user_id, selected_option, is_correct, accepted_at
)
select mq.room_id, mq.question_no, users.user_id, q.answer_index, false,
       '2000-01-01 00:00:00+00'
from private.battle_match_questions mq
join private.battle_questions q using (bank_version, question_id)
cross join (values
  ('31000000-0000-4000-8000-000000000001'::uuid),
  ('32000000-0000-4000-8000-000000000002'::uuid)
) as users(user_id)
where mq.room_id = '33000000-0000-4000-8000-000000000003'
  and mq.question_no = 1;

insert into private.battle_rps_submissions (room_id, round_no, user_id, choice) values
  ('33000000-0000-4000-8000-000000000003', 1,
   '31000000-0000-4000-8000-000000000001', 'rock'),
  ('33000000-0000-4000-8000-000000000003', 1,
   '32000000-0000-4000-8000-000000000002', 'paper');
select throws_ok(
  $$insert into private.battle_rps_submissions (room_id, round_no, user_id, choice)
    values ('33000000-0000-4000-8000-000000000003', 1,
            '31000000-0000-4000-8000-000000000001', 'scissors')$$,
  '23505', null,
  'only one RPS submission is accepted per participant and round'
);

select is(
  (select accepted_at > '2000-01-01 00:00:00+00'::timestamptz
   from private.battle_answers
   where room_id = '33000000-0000-4000-8000-000000000003'
     and question_no = 1
     and user_id = '31000000-0000-4000-8000-000000000001'),
  true,
  'answer trigger replaces client acceptance time with database time'
);
select is(
  (select a.is_correct = (a.selected_option = q.answer_index)
   from private.battle_answers a
   join private.battle_match_questions mq using (room_id, question_no)
   join private.battle_questions q using (bank_version, question_id)
   where a.room_id = '33000000-0000-4000-8000-000000000003'
     and a.question_no = 1
     and a.user_id = '31000000-0000-4000-8000-000000000001'),
  true,
  'answer trigger derives correctness from the private bank'
);
select throws_ok(
  $$insert into private.battle_match_questions (
      room_id, question_no, bank_version, question_id
    ) select '33000000-0000-4000-8000-000000000003', 6,
      bank_version, question_id from private.battle_questions limit 1$$,
  '23514', null,
  'question snapshots cannot exceed the configured room question count'
);
select throws_ok(
  $$insert into private.battle_answers (
      room_id, question_no, user_id, selected_option, is_correct
    ) values (
      '33000000-0000-4000-8000-000000000003', 1,
      '31000000-0000-4000-8000-000000000001', 0, false
    )$$,
  '23505', null,
  'a participant can submit only one row per question'
);
select throws_ok(
  $$insert into private.battle_answers (
      room_id, question_no, user_id, selected_option, is_correct
    ) values (
      '33000000-0000-4000-8000-000000000003', 1,
      '39000000-0000-4000-8000-000000000009', 0, false
    )$$,
  '23503', null,
  'answer rows require a room participant'
);
select throws_ok(
  $$insert into private.battle_answers (
      room_id, question_no, user_id, selected_option, is_correct
    ) values (
      '33000000-0000-4000-8000-000000000003', 1,
      '32000000-0000-4000-8000-000000000002', 999, false
    )$$,
  '22023', null,
  'answer trigger rejects an option outside the localized option array'
);

insert into private.battle_stats (user_id, correct_answers) values
  ('31000000-0000-4000-8000-000000000001', 1),
  ('32000000-0000-4000-8000-000000000002', 1);
insert into private.battle_match_awards (room_id, slot, correct_answers) values
  ('33000000-0000-4000-8000-000000000003', 1, 1),
  ('33000000-0000-4000-8000-000000000003', 2, 1);
insert into private.battle_match_results (
  room_id, outcome, winner_slot, player_1_correct, player_2_correct
) values (
  '33000000-0000-4000-8000-000000000003', 'player_2', 2, 1, 1
);
select throws_ok(
  $$insert into private.battle_match_awards (room_id, slot, correct_answers)
    values ('33000000-0000-4000-8000-000000000003', 1, 1)$$,
  '23505', null,
  'award rows are unique and idempotent by room and participant slot'
);
delete from private.battle_match_questions
where room_id = '33000000-0000-4000-8000-000000000003' and question_no = 1;
select is(
  (select pg_catalog.count(*)::integer from private.battle_match_awards
   where room_id = '33000000-0000-4000-8000-000000000003'),
  2,
  'durable awards remain after detailed question and answer cleanup'
);
delete from auth.users where id = '31000000-0000-4000-8000-000000000001';
select is(
  (select pg_catalog.count(*)::integer from auth.users
   where id = '31000000-0000-4000-8000-000000000001'),
  0,
  'synthetic deleted identity is removed'
);
select ok(
  not exists (select 1 from private.battle_stats
              where user_id = '31000000-0000-4000-8000-000000000001'),
  'account deletion removes the deleted player personal statistics'
);
select ok(
  exists (select 1 from private.battle_participants
          where room_id = '33000000-0000-4000-8000-000000000003'
            and slot = 1 and user_id is null),
  'account deletion anonymizes the retained participant slot'
);
select ok(
  exists (select 1 from private.battle_match_awards
          where room_id = '33000000-0000-4000-8000-000000000003'
            and slot = 2 and correct_answers = 1)
  and exists (select 1 from private.battle_stats
              where user_id = '32000000-0000-4000-8000-000000000002'
                and correct_answers = 1),
  'account deletion preserves the remaining opponent earned credit and award record'
);
select ok(
  exists (select 1 from private.battle_match_results
          where room_id = '33000000-0000-4000-8000-000000000003'
            and outcome = 'player_2' and winner_slot = 2),
  'compact result remains after personal identity deletion without storing player UUIDs'
);

select * from finish();
rollback;
