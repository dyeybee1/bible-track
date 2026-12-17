-- Bible Battle database foundation. No gameplay RPCs are exposed in this phase.
-- Historical migrations are intentionally left unchanged.

create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

create table private.battle_question_bank_versions (
  bank_version text primary key
    check (bank_version ~ '^v1-[0-9a-f]{64}$'),
  content_sha256 text not null unique
    check (content_sha256 ~ '^[0-9a-f]{64}$'),
  source_question_count integer not null check (source_question_count > 0),
  created_at timestamptz not null default pg_catalog.clock_timestamp(),
  sealed_at timestamptz
);

create table private.battle_question_bank_control (
  singleton boolean primary key default true check (singleton),
  active_bank_version text not null
    references private.battle_question_bank_versions (bank_version),
  updated_at timestamptz not null default pg_catalog.clock_timestamp()
);

create table private.battle_questions (
  bank_version text not null
    references private.battle_question_bank_versions (bank_version),
  question_id text not null check (
    question_id ~ '^[a-z0-9]+:[0-9]{3}:[0-9]{3}$'
  ),
  book_id text not null references private.bible_books (book_id),
  chapter integer not null check (chapter > 0),
  source_ordinal integer not null check (source_ordinal between 1 and 999),
  check (question_id = book_id || ':' ||
    pg_catalog.lpad(chapter::text, 3, '0') || ':' ||
    pg_catalog.lpad(source_ordinal::text, 3, '0')),
  question_en text not null check (pg_catalog.btrim(question_en) <> ''),
  options_en text[] not null check (
    pg_catalog.cardinality(options_en) >= 2
    and pg_catalog.array_position(options_en, null) is null
  ),
  answer_index smallint not null check (
    answer_index >= 0
    and answer_index < pg_catalog.cardinality(options_en)
    and answer_index < pg_catalog.cardinality(options_fil)
  ),
  explanation_en text not null check (pg_catalog.btrim(explanation_en) <> ''),
  question_fil text not null check (pg_catalog.btrim(question_fil) <> ''),
  options_fil text[] not null check (
    pg_catalog.cardinality(options_fil) >= 2
    and pg_catalog.array_position(options_fil, null) is null
  ),
  explanation_fil text not null check (pg_catalog.btrim(explanation_fil) <> ''),
  content_sha256 text not null check (content_sha256 ~ '^[0-9a-f]{64}$'),
  primary key (bank_version, question_id),
  unique (bank_version, book_id, chapter, source_ordinal)
);

create index battle_questions_book_language_lookup_idx
  on private.battle_questions (bank_version, book_id, chapter, source_ordinal);

create table private.battle_book_eligibility (
  bank_version text not null
    references private.battle_question_bank_versions (bank_version),
  language text not null check (language in ('en', 'fil')),
  book_id text not null references private.bible_books (book_id),
  available_question_count integer not null check (available_question_count >= 0),
  primary key (bank_version, language, book_id)
);

create table private.battle_rooms (
  room_id uuid primary key default pg_catalog.gen_random_uuid(),
  room_code_hash bytea unique check (
    room_code_hash is null or pg_catalog.octet_length(room_code_hash) = 32
  ),
  host_user_id uuid references auth.users (id) on delete set null,
  bank_version text not null
    references private.battle_question_bank_versions (bank_version),
  language text not null check (language in ('en', 'fil')),
  question_count smallint not null check (question_count in (5, 10, 15)),
  status text not null check (status in (
    'waiting_for_player', 'book_selection', 'rps_round', 'question_open',
    'question_reveal', 'completed', 'forfeited', 'expired', 'abandoned'
  )),
  current_question_no smallint check (current_question_no between 1 and 15),
  current_rps_round integer check (current_rps_round is null or current_rps_round > 0),
  selected_book_id text references private.bible_books (book_id),
  selected_random boolean not null default false,
  result_outcome text check (result_outcome in (
    'player_1', 'player_2', 'draw', 'forfeit_player_1',
    'forfeit_player_2', 'abandoned'
  )),
  state_version bigint not null default 0 check (state_version >= 0),
  deadline_at timestamptz,
  waiting_expires_at timestamptz not null
    default (pg_catalog.clock_timestamp() + interval '10 minutes'),
  created_at timestamptz not null default pg_catalog.clock_timestamp(),
  updated_at timestamptz not null default pg_catalog.clock_timestamp(),
  finished_at timestamptz,
  check (not selected_random or selected_book_id is null),
  check ((status = 'waiting_for_player') = (room_code_hash is not null)),
  check ((status in ('completed', 'forfeited', 'abandoned')) = (finished_at is not null)),
  check ((status in ('completed', 'forfeited', 'abandoned')) = (result_outcome is not null)),
  unique (room_id, bank_version)
);

create index battle_rooms_waiting_expiry_idx
  on private.battle_rooms (waiting_expires_at)
  where status = 'waiting_for_player';

create table private.battle_participants (
  room_id uuid not null references private.battle_rooms (room_id) on delete cascade,
  slot smallint not null check (slot in (1, 2)),
  user_id uuid references auth.users (id) on delete set null,
  selected_book_id text references private.bible_books (book_id),
  selected_random boolean not null default false,
  server_last_seen_at timestamptz not null default pg_catalog.clock_timestamp(),
  inactive_observed_at timestamptz,
  joined_at timestamptz not null default pg_catalog.clock_timestamp(),
  primary key (room_id, slot),
  unique (room_id, user_id),
  unique (room_id, user_id, slot),
  check (not selected_random or selected_book_id is null)
);

create index battle_participants_user_idx
  on private.battle_participants (user_id, room_id)
  where user_id is not null;

create table private.battle_rps_submissions (
  room_id uuid not null,
  round_no integer not null check (round_no > 0),
  user_id uuid not null references auth.users (id) on delete cascade,
  choice text not null check (choice in ('rock', 'paper', 'scissors')),
  submitted_at timestamptz not null default pg_catalog.clock_timestamp(),
  primary key (room_id, round_no, user_id),
  foreign key (room_id) references private.battle_rooms (room_id) on delete cascade
);

create table private.battle_match_questions (
  room_id uuid not null references private.battle_rooms (room_id) on delete cascade,
  question_no smallint not null check (question_no between 1 and 15),
  bank_version text not null,
  question_id text not null,
  opened_at timestamptz,
  deadline_at timestamptz,
  revealed_at timestamptz,
  primary key (room_id, question_no),
  foreign key (room_id, bank_version)
    references private.battle_rooms (room_id, bank_version),
  foreign key (bank_version, question_id)
    references private.battle_questions (bank_version, question_id),
  check ((opened_at is null) = (deadline_at is null)),
  check (deadline_at is null or deadline_at > opened_at),
  check (revealed_at is null or opened_at is not null)
);

create table private.battle_answers (
  room_id uuid not null,
  question_no smallint not null,
  user_id uuid not null references auth.users (id) on delete cascade,
  selected_option smallint not null check (selected_option >= 0),
  is_correct boolean not null,
  accepted_at timestamptz not null default pg_catalog.clock_timestamp(),
  primary key (room_id, question_no, user_id),
  foreign key (room_id, question_no)
    references private.battle_match_questions (room_id, question_no) on delete cascade,
  foreign key (room_id) references private.battle_rooms (room_id) on delete cascade
);

create table private.battle_stats (
  user_id uuid primary key references auth.users (id) on delete cascade,
  matches_played bigint not null default 0 check (matches_played >= 0),
  wins bigint not null default 0 check (wins >= 0),
  draws bigint not null default 0 check (draws >= 0),
  losses bigint not null default 0 check (losses >= 0),
  correct_answers bigint not null default 0 check (correct_answers >= 0),
  updated_at timestamptz not null default pg_catalog.clock_timestamp()
);

create table private.battle_match_results (
  room_id uuid primary key references private.battle_rooms (room_id),
  outcome text not null check (outcome in (
    'player_1', 'player_2', 'draw', 'forfeit_player_1',
    'forfeit_player_2', 'abandoned'
  )),
  winner_slot smallint check (winner_slot in (1, 2)),
  player_1_correct smallint not null check (player_1_correct >= 0),
  player_2_correct smallint not null check (player_2_correct >= 0),
  finalized_at timestamptz not null default pg_catalog.clock_timestamp(),
  check ((outcome = 'draw' or outcome = 'abandoned') = (winner_slot is null))
);

create index battle_match_results_retention_idx
  on private.battle_match_results (finalized_at);

create table private.battle_match_awards (
  room_id uuid not null,
  slot smallint not null check (slot in (1, 2)),
  correct_answers smallint not null check (correct_answers >= 0),
  applied_at timestamptz not null default pg_catalog.clock_timestamp(),
  primary key (room_id, slot),
  foreign key (room_id, slot)
    references private.battle_participants (room_id, slot)
);

create table private.battle_room_creation_requests (
  user_id uuid not null references auth.users (id) on delete cascade,
  request_id uuid not null,
  room_id uuid unique references private.battle_rooms (room_id) on delete set null,
  encrypted_room_code bytea not null,
  encryption_key_version text not null,
  created_at timestamptz not null default pg_catalog.clock_timestamp(),
  primary key (user_id, request_id)
);

create table private.battle_join_attempts (
  attempt_id bigint generated always as identity primary key,
  user_id uuid not null references auth.users (id) on delete cascade,
  attempted_at timestamptz not null default pg_catalog.clock_timestamp()
);

create index battle_join_attempts_user_time_idx
  on private.battle_join_attempts (user_id, attempted_at desc);

-- Keep chapter range validation tied to the existing Catholic book catalog.
create function private.validate_battle_question_chapter()
returns trigger
language plpgsql
set search_path = ''
as $function$
declare
  v_chapter_count integer;
begin
  select b.chapter_count into v_chapter_count
  from private.bible_books b
  where b.book_id = new.book_id;
  if not found or new.chapter > v_chapter_count then
    raise exception 'Invalid Battle question book/chapter: %/%', new.book_id, new.chapter
      using errcode = '23514';
  end if;
  return new;
end;
$function$;

create trigger battle_questions_validate_chapter
  before insert or update on private.battle_questions
  for each row execute function private.validate_battle_question_chapter();

-- Correctness and acceptance time are derived from immutable server data.
-- Phase 4B.1 exposes no insert RPC or table grant; later answer RPCs will use
-- this trigger and must still enforce participant, state and deadline checks.
create function private.derive_battle_answer_result()
returns trigger
language plpgsql
set search_path = ''
as $function$
declare
  v_answer_index smallint;
  v_option_count integer;
  v_language text;
begin
  perform 1 from private.battle_participants p
  where p.room_id = new.room_id and p.user_id = new.user_id
  for key share;
  if not found then
    raise exception 'Battle answer user is not a room participant.'
      using errcode = '23503';
  end if;

  select r.language, q.answer_index,
      case r.language
        when 'en' then pg_catalog.cardinality(q.options_en)
        when 'fil' then pg_catalog.cardinality(q.options_fil)
      end
    into v_language, v_answer_index, v_option_count
  from private.battle_rooms r
  join private.battle_match_questions mq on mq.room_id = r.room_id
    and mq.question_no = new.question_no
  join private.battle_questions q on q.bank_version = mq.bank_version
    and q.question_id = mq.question_id
  where r.room_id = new.room_id;

  if not found then
    raise exception 'Unknown Battle question snapshot.' using errcode = '23503';
  end if;
  if new.selected_option >= v_option_count then
    raise exception 'Selected option is outside this question.' using errcode = '22023';
  end if;
  new.is_correct := new.selected_option = v_answer_index;
  new.accepted_at := pg_catalog.clock_timestamp();
  return new;
end;
$function$;

create trigger battle_answers_derive_result
  before insert on private.battle_answers
  for each row execute function private.derive_battle_answer_result();

-- Reproduce the importer's compact, key-sorted UTF-8 JSON canonicalization.
-- All values in the manifest are JSON strings, arrays, booleans, or integers.
create function private.canonical_battle_json(p_value jsonb)
returns text
language plpgsql
immutable
set search_path = ''
as $function$
declare
  v_type text := pg_catalog.jsonb_typeof(p_value);
  v_result text;
begin
  if p_value is null then
    return 'null';
  elsif v_type = 'object' then
    select '{' || coalesce(pg_catalog.string_agg(
      pg_catalog.to_json(e.key)::text || ':' || private.canonical_battle_json(e.value),
      ',' order by e.key collate "C"
    ), '') || '}'
      into v_result
    from pg_catalog.jsonb_each(p_value) as e(key, value);
    return v_result;
  elsif v_type = 'array' then
    select '[' || coalesce(pg_catalog.string_agg(
      private.canonical_battle_json(e.value), ',' order by e.ordinality
    ), '') || ']'
      into v_result
    from pg_catalog.jsonb_array_elements(p_value) with ordinality as e(value, ordinality);
    return v_result;
  elsif v_type = 'string' then
    return pg_catalog.to_json(p_value #>> '{}')::text;
  else
    return p_value::text;
  end if;
end;
$function$;

create function private.validate_battle_question_bank(p_bank_version text)
returns void
language plpgsql
set search_path = ''
as $function$
declare
  v_expected_count integer;
  v_expected_hash text;
  v_actual_count integer;
  v_book_counts jsonb;
  v_records jsonb;
  v_manifest jsonb;
  v_actual_hash text;
  v_language text;
  v_threshold integer;
  v_expected_eligible integer;
  v_actual_eligible integer;
begin
  select source_question_count, content_sha256
    into v_expected_count, v_expected_hash
  from private.battle_question_bank_versions
  where bank_version = p_bank_version;
  if not found then
    raise exception 'Unknown Battle bank version.' using errcode = '23503';
  end if;

  select pg_catalog.count(*)::integer into v_actual_count
  from private.battle_questions q where q.bank_version = p_bank_version;
  if v_actual_count <> v_expected_count then
    raise exception 'Battle bank question count mismatch: expected %, found %.',
      v_expected_count, v_actual_count using errcode = '23514';
  end if;

  if (select pg_catalog.count(*) from private.battle_book_eligibility e
      where e.bank_version = p_bank_version) <> 146 then
    raise exception 'Battle bank requires exactly 146 language/book eligibility rows.'
      using errcode = '23514';
  end if;

  if exists (
    select 1
    from private.battle_book_eligibility e
    left join (
      select q.book_id, pg_catalog.count(*)::integer as question_count
      from private.battle_questions q
      where q.bank_version = p_bank_version
      group by q.book_id
    ) actual using (book_id)
    where e.bank_version = p_bank_version
      and e.available_question_count <> coalesce(actual.question_count, 0)
  ) then
    raise exception 'Battle bank eligibility counts do not match question records.'
      using errcode = '23514';
  end if;

  foreach v_language in array array['en', 'fil'] loop
    foreach v_threshold in array array[5, 10, 15] loop
      select pg_catalog.count(*)::integer into v_expected_eligible
      from (
        select b.book_id, pg_catalog.count(q.question_id)::integer as question_count
        from private.bible_books b
        left join private.battle_questions q
          on q.bank_version = p_bank_version and q.book_id = b.book_id
        group by b.book_id
      ) counts
      where question_count >= v_threshold;
      select pg_catalog.count(*)::integer into v_actual_eligible
      from private.battle_book_eligibility e
      where e.bank_version = p_bank_version and e.language = v_language
        and e.available_question_count >= v_threshold;
      if v_expected_eligible <> v_actual_eligible then
        raise exception 'Battle bank eligibility threshold mismatch for % at %.',
          v_language, v_threshold using errcode = '23514';
      end if;
    end loop;
  end loop;

  if exists (
    select 1
    from private.battle_questions q
    where q.bank_version = p_bank_version
      and q.content_sha256 <> pg_catalog.encode(pg_catalog.sha256(pg_catalog.convert_to(
        private.canonical_battle_json(pg_catalog.jsonb_build_object(
          'question_en', q.question_en,
          'options_en', q.options_en,
          'answer_index', q.answer_index,
          'explanation_en', q.explanation_en,
          'question_fil', q.question_fil,
          'options_fil', q.options_fil,
          'explanation_fil', q.explanation_fil
        )), 'UTF8')), 'hex')
  ) then
    raise exception 'Battle bank contains a question with an invalid content hash.'
      using errcode = '23514';
  end if;

  select coalesce(pg_catalog.jsonb_object_agg(book_id,
      pg_catalog.jsonb_build_object('en', question_count, 'fil', question_count)),
      '{}'::jsonb)
    into v_book_counts
  from (
    select b.book_id, pg_catalog.count(q.question_id)::integer as question_count
    from private.bible_books b
    left join private.battle_questions q
      on q.bank_version = p_bank_version and q.book_id = b.book_id
    group by b.book_id
  ) counts;

  select coalesce(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
      'question_id', q.question_id,
      'book_id', q.book_id,
      'chapter', q.chapter,
      'source_ordinal', q.source_ordinal,
      'question_en', q.question_en,
      'options_en', q.options_en,
      'answer_index', q.answer_index,
      'explanation_en', q.explanation_en,
      'question_fil', q.question_fil,
      'options_fil', q.options_fil,
      'explanation_fil', q.explanation_fil,
      'content_sha256', q.content_sha256
    ) order by pg_catalog.array_position(array[
      'gen','exo','lev','num','deu','jos','jdg','rut','1sa','2sa',
      '1ki','2ki','1ch','2ch','ezr','neh','tob','jdt','est','1ma',
      '2ma','job','psa','pro','ecc','sng','wis','sir','isa','jer',
      'lam','bar','eze','dan','hos','joe','amo','oba','jon','mic',
      'nah','hab','zep','hag','zec','mal','mat','mrk','luk','jhn',
      'act','rom','1co','2co','gal','eph','php','col','1th','2th',
      '1ti','2ti','tit','phm','heb','jas','1pe','2pe','1jn','2jn',
      '3jn','jud','rev'
    ]::text[], q.book_id), q.chapter, q.source_ordinal), '[]'::jsonb)
    into v_records
  from private.battle_questions q
  where q.bank_version = p_bank_version;

  v_manifest := pg_catalog.jsonb_build_object(
    'source_question_count', v_actual_count,
    'book_counts', v_book_counts,
    'records', v_records
  );
  v_actual_hash := pg_catalog.encode(pg_catalog.sha256(pg_catalog.convert_to(
    private.canonical_battle_json(v_manifest), 'UTF8')), 'hex');
  if v_actual_hash <> v_expected_hash
     or p_bank_version <> 'v1-' || v_expected_hash then
    raise exception 'Battle bank manifest hash does not match its content.'
      using errcode = '23514';
  end if;
end;
$function$;

create function private.guard_battle_bank_content()
returns trigger
language plpgsql
set search_path = ''
as $function$
declare
  v_bank_version text;
  v_sealed_at timestamptz;
begin
  if tg_op = 'UPDATE' and new.bank_version is distinct from old.bank_version then
    raise exception 'A question cannot move between Battle bank versions.'
      using errcode = '55000';
  end if;
  v_bank_version := case when tg_op = 'DELETE' then old.bank_version else new.bank_version end;
  select sealed_at into v_sealed_at
  from private.battle_question_bank_versions
  where bank_version = v_bank_version
  for update;
  if not found then
    raise exception 'Unknown Battle bank version.' using errcode = '23503';
  end if;
  if v_sealed_at is not null then
    raise exception 'Sealed Battle bank content is immutable.' using errcode = '55000';
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end;
$function$;

create trigger battle_questions_guard_bank_content
  before insert or update or delete on private.battle_questions
  for each row execute function private.guard_battle_bank_content();
create trigger battle_eligibility_guard_bank_content
  before insert or update or delete on private.battle_book_eligibility
  for each row execute function private.guard_battle_bank_content();

create function private.reject_battle_bank_truncate()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  raise exception 'TRUNCATE is not permitted on Battle bank tables.'
    using errcode = '55000';
end;
$function$;

create trigger battle_versions_no_truncate before truncate
  on private.battle_question_bank_versions
  for each statement execute function private.reject_battle_bank_truncate();
create trigger battle_questions_no_truncate before truncate
  on private.battle_questions
  for each statement execute function private.reject_battle_bank_truncate();
create trigger battle_eligibility_no_truncate before truncate
  on private.battle_book_eligibility
  for each statement execute function private.reject_battle_bank_truncate();

create function private.guard_battle_bank_version()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  if tg_op = 'INSERT' then
    if new.sealed_at is not null then
      raise exception 'New Battle bank versions must start unsealed.' using errcode = '55000';
    end if;
    return new;
  end if;
  if tg_op = 'DELETE' then
    if old.sealed_at is not null then
      raise exception 'Sealed Battle bank versions cannot be deleted.' using errcode = '55000';
    end if;
    return old;
  end if;
  if old.sealed_at is not null then
    raise exception 'Sealed Battle bank versions cannot be changed.' using errcode = '55000';
  end if;
  if new.bank_version is distinct from old.bank_version
     or new.content_sha256 is distinct from old.content_sha256
     or new.source_question_count is distinct from old.source_question_count
     or new.created_at is distinct from old.created_at then
    raise exception 'Battle bank version metadata is immutable.' using errcode = '55000';
  end if;
  if new.sealed_at is not null then
    perform private.validate_battle_question_bank(old.bank_version);
  end if;
  return new;
end;
$function$;

create trigger battle_question_bank_version_guard
  before insert or update or delete on private.battle_question_bank_versions
  for each row execute function private.guard_battle_bank_version();

create function private.seal_battle_question_bank(p_bank_version text)
returns timestamptz
language plpgsql
set search_path = ''
as $function$
declare
  v_sealed_at timestamptz;
begin
  update private.battle_question_bank_versions
  set sealed_at = pg_catalog.clock_timestamp()
  where bank_version = p_bank_version and sealed_at is null
  returning sealed_at into v_sealed_at;
  if not found then
    raise exception 'Battle bank version is missing or already sealed.'
      using errcode = '55000';
  end if;
  insert into private.battle_question_bank_control (singleton, active_bank_version)
  values (true, p_bank_version)
  on conflict (singleton) do update
    set active_bank_version = excluded.active_bank_version,
        updated_at = pg_catalog.clock_timestamp();
  return v_sealed_at;
end;
$function$;

create function private.require_sealed_battle_bank()
returns trigger
language plpgsql
set search_path = ''
as $function$
declare
  v_sealed_at timestamptz;
begin
  select sealed_at into v_sealed_at
  from private.battle_question_bank_versions
  where bank_version = new.bank_version
  for update;
  if not found or v_sealed_at is null then
    raise exception 'Rooms and snapshots require a sealed Battle bank version.'
      using errcode = '23514';
  end if;
  return new;
end;
$function$;

create function private.require_sealed_battle_control()
returns trigger
language plpgsql
set search_path = ''
as $function$
declare
  v_sealed_at timestamptz;
begin
  select sealed_at into v_sealed_at
  from private.battle_question_bank_versions
  where bank_version = new.active_bank_version
  for update;
  if not found or v_sealed_at is null then
    raise exception 'The active Battle bank must be sealed.' using errcode = '23514';
  end if;
  return new;
end;
$function$;

create trigger battle_bank_control_require_sealed
  before insert or update on private.battle_question_bank_control
  for each row execute function private.require_sealed_battle_control();

create trigger battle_rooms_require_sealed_bank
  before insert or update on private.battle_rooms
  for each row execute function private.require_sealed_battle_bank();

create function private.validate_battle_match_question()
returns trigger
language plpgsql
set search_path = ''
as $function$
declare
  v_question_count smallint;
  v_room_bank_version text;
  v_sealed_at timestamptz;
begin
  select question_count, bank_version into v_question_count, v_room_bank_version
  from private.battle_rooms where room_id = new.room_id for update;
  if not found or new.bank_version <> v_room_bank_version
     or new.question_no > v_question_count then
    raise exception 'Battle snapshot does not match the room configuration.'
      using errcode = '23514';
  end if;
  select sealed_at into v_sealed_at
  from private.battle_question_bank_versions
  where bank_version = new.bank_version
  for update;
  if not found or v_sealed_at is null then
    raise exception 'Battle snapshots require a sealed question bank.'
      using errcode = '23514';
  end if;
  return new;
end;
$function$;

create trigger battle_match_questions_validate_room
  before insert or update on private.battle_match_questions
  for each row execute function private.validate_battle_match_question();

create function private.validate_battle_action_participant()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  perform 1 from private.battle_participants p
  where p.room_id = new.room_id and p.user_id = new.user_id
  for key share;
  if not found then
    raise exception 'Battle action user is not a room participant.'
      using errcode = '23503';
  end if;
  return new;
end;
$function$;

create trigger battle_rps_require_participant
  before insert or update on private.battle_rps_submissions
  for each row execute function private.validate_battle_action_participant();

alter table private.battle_question_bank_versions enable row level security;
alter table private.battle_question_bank_control enable row level security;
alter table private.battle_questions enable row level security;
alter table private.battle_book_eligibility enable row level security;
alter table private.battle_rooms enable row level security;
alter table private.battle_participants enable row level security;
alter table private.battle_rps_submissions enable row level security;
alter table private.battle_match_questions enable row level security;
alter table private.battle_answers enable row level security;
alter table private.battle_stats enable row level security;
alter table private.battle_match_results enable row level security;
alter table private.battle_match_awards enable row level security;
alter table private.battle_room_creation_requests enable row level security;
alter table private.battle_join_attempts enable row level security;

revoke all on all tables in schema private from public, anon, authenticated;
revoke all on all sequences in schema private from public, anon, authenticated;
revoke all on function private.validate_battle_question_chapter() from public, anon, authenticated;
revoke all on function private.derive_battle_answer_result() from public, anon, authenticated;
revoke all on function private.canonical_battle_json(jsonb) from public, anon, authenticated;
revoke all on function private.validate_battle_question_bank(text) from public, anon, authenticated;
revoke all on function private.guard_battle_bank_content() from public, anon, authenticated;
revoke all on function private.reject_battle_bank_truncate() from public, anon, authenticated;
revoke all on function private.guard_battle_bank_version() from public, anon, authenticated;
revoke all on function private.seal_battle_question_bank(text) from public, anon, authenticated;
revoke all on function private.require_sealed_battle_bank() from public, anon, authenticated;
revoke all on function private.require_sealed_battle_control() from public, anon, authenticated;
revoke all on function private.validate_battle_match_question() from public, anon, authenticated;
revoke all on function private.validate_battle_action_participant() from public, anon, authenticated;

-- Deliberately do not add Battle tables to supabase_realtime publication.
