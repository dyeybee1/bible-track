-- Fresh-account database foundation for Bible Track.
-- Reading progress stays document-shaped so Flutter can preserve the current
-- books/{id}/{c,t} serialization and merge rules.

create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

create table private.bible_books (
  book_id text primary key,
  chapter_count integer not null check (chapter_count > 0)
);

insert into private.bible_books (book_id, chapter_count) values
  ('gen', 50), ('exo', 40), ('lev', 27), ('num', 36), ('deu', 34),
  ('jos', 24), ('jdg', 21), ('rut', 4), ('1sa', 31), ('2sa', 24),
  ('1ki', 22), ('2ki', 25), ('1ch', 29), ('2ch', 36), ('ezr', 10),
  ('neh', 13), ('tob', 14), ('jdt', 16), ('est', 16), ('1ma', 16),
  ('2ma', 15), ('job', 42), ('psa', 150), ('pro', 31), ('ecc', 12),
  ('sng', 8), ('wis', 19), ('sir', 51), ('isa', 66), ('jer', 52),
  ('lam', 5), ('bar', 6), ('eze', 48), ('dan', 14), ('hos', 14),
  ('joe', 4), ('amo', 9), ('oba', 1), ('jon', 4), ('mic', 7),
  ('nah', 3), ('hab', 3), ('zep', 3), ('hag', 2), ('zec', 14),
  ('mal', 3), ('mat', 28), ('mrk', 16), ('luk', 24), ('jhn', 21),
  ('act', 28), ('rom', 16), ('1co', 16), ('2co', 13), ('gal', 6),
  ('eph', 6), ('php', 4), ('col', 4), ('1th', 5), ('2th', 3),
  ('1ti', 6), ('2ti', 4), ('tit', 3), ('phm', 1), ('heb', 13),
  ('jas', 5), ('1pe', 5), ('2pe', 3), ('1jn', 5), ('2jn', 1),
  ('3jn', 1), ('jud', 1), ('rev', 22);

create table public.profiles (
  user_id uuid primary key references auth.users (id) on delete cascade,
  username text,
  username_updated_at bigint not null default 0
    check (username_updated_at >= 0),
  leaderboard_opt_in boolean not null default false,
  created_at timestamptz not null default pg_catalog.now(),
  updated_at timestamptz not null default pg_catalog.now(),
  constraint profiles_username_valid check (
    username is null or (
      username = pg_catalog.btrim(username)
      and pg_catalog.char_length(username) between 2 and 20
      and username ~ '[^[:space:]]'
    )
  )
);

create table public.reading_progress (
  user_id uuid primary key references auth.users (id) on delete cascade,
  state jsonb not null default
    '{"cycle":0,"books":{},"usernameAt":0,"completedEver":[],"maxStarsEver":0}'::jsonb,
  schema_version smallint not null default 1 check (schema_version = 1),
  revision bigint not null default 0 check (revision >= 0),
  updated_at timestamptz not null default pg_catalog.now(),
  constraint reading_progress_state_object check (
    pg_catalog.jsonb_typeof(state) = 'object'
  )
);

-- This table contains a strictly allowlisted, derived projection only.
-- Opted-out users have no row, which makes stale public data impossible to read.
create table public.public_profiles (
  user_id uuid primary key references auth.users (id) on delete cascade,
  username text not null,
  chapters_cycle integer not null check (chapters_cycle >= 0),
  chapters_read bigint not null check (chapters_read >= 0),
  completed_book_ids text[] not null default '{}',
  completed_books smallint not null check (completed_books between 0 and 73),
  max_stars bigint not null check (max_stars >= chapters_read),
  times_completed bigint not null check (times_completed >= 0),
  updated_at timestamptz not null default pg_catalog.now(),
  constraint public_profiles_username_valid check (
    pg_catalog.char_length(username) between 2 and 20
    and username = pg_catalog.btrim(username)
    and username ~ '[^[:space:]]'
  ),
  constraint public_profiles_completed_book_ids_valid check (
    pg_catalog.cardinality(completed_book_ids) <= 73
    and completed_book_ids <@ array[
      'gen','exo','lev','num','deu','jos','jdg','rut','1sa','2sa',
      '1ki','2ki','1ch','2ch','ezr','neh','tob','jdt','est','1ma',
      '2ma','job','psa','pro','ecc','sng','wis','sir','isa','jer',
      'lam','bar','eze','dan','hos','joe','amo','oba','jon','mic',
      'nah','hab','zep','hag','zec','mal','mat','mrk','luk','jhn',
      'act','rom','1co','2co','gal','eph','php','col','1th','2th',
      '1ti','2ti','tit','phm','heb','jas','1pe','2pe','1jn','2jn',
      '3jn','jud','rev'
    ]::text[]
  )
);

create index public_profiles_leaderboard_order_idx
  on public.public_profiles (chapters_read desc, user_id);
create index public_profiles_completed_book_ids_gin_idx
  on public.public_profiles using gin (completed_book_ids);

alter table public.profiles enable row level security;
alter table public.reading_progress enable row level security;
alter table public.public_profiles enable row level security;

create policy profiles_select_own
  on public.profiles for select to authenticated
  using (user_id = (select auth.uid()));
create policy reading_progress_select_own
  on public.reading_progress for select to authenticated
  using (user_id = (select auth.uid()));
create policy public_profiles_select_authenticated
  on public.public_profiles for select to authenticated
  using (true);

revoke all on table public.profiles from public, anon, authenticated;
revoke all on table public.reading_progress from public, anon, authenticated;
revoke all on table public.public_profiles from public, anon, authenticated;
grant select on table public.profiles to authenticated;
grant select on table public.reading_progress to authenticated;
grant select on table public.public_profiles to authenticated;

create or replace function private.validate_reading_state(p_state jsonb)
returns void
language plpgsql
stable
set search_path = ''
as $function$
declare
  v_entry record;
  v_completed jsonb;
  v_book_count integer;
begin
  if p_state is null or pg_catalog.jsonb_typeof(p_state) <> 'object'
     or pg_catalog.octet_length(p_state::text) > 65536 then
    raise exception 'Reading state must be an object no larger than 64 KiB.'
      using errcode = '22023';
  end if;

  if exists (
    select 1 from pg_catalog.jsonb_object_keys(p_state) as k(key)
    where k.key not in (
      'cycle', 'books', 'username', 'usernameAt', 'completedEver', 'maxStarsEver'
    )
  ) then
    raise exception 'Reading state contains an unsupported field.'
      using errcode = '22023';
  end if;

  if pg_catalog.jsonb_typeof(p_state -> 'cycle') is distinct from 'number'
     or (p_state ->> 'cycle') !~ '^(0|[1-9][0-9]*)$'
     or pg_catalog.jsonb_typeof(p_state -> 'books') is distinct from 'object'
     or pg_catalog.jsonb_typeof(p_state -> 'completedEver') is distinct from 'array'
     or pg_catalog.jsonb_typeof(p_state -> 'maxStarsEver') is distinct from 'number'
     or (p_state ->> 'maxStarsEver') !~ '^(0|[1-9][0-9]*)$' then
    raise exception 'Reading state has invalid required fields.'
      using errcode = '22023';
  end if;

  if (p_state -> 'username') is not null
     and pg_catalog.jsonb_typeof(p_state -> 'username') is distinct from 'string' then
    raise exception 'Username must be a string when present.'
      using errcode = '22023';
  end if;
  if p_state ->> 'username' is not null and (
    p_state ->> 'username' <> pg_catalog.btrim(p_state ->> 'username')
    or pg_catalog.char_length(p_state ->> 'username') not between 2 and 20
    or (p_state ->> 'username') !~ '[^[:space:]]'
  ) then
    raise exception 'Username must contain 2 to 20 trimmed characters.'
      using errcode = '22023';
  end if;

  if (p_state -> 'usernameAt') is not null and (
    pg_catalog.jsonb_typeof(p_state -> 'usernameAt') is distinct from 'number'
    or (p_state ->> 'usernameAt') !~ '^(0|[1-9][0-9]*)$'
  ) then
    raise exception 'Username timestamp must be a nonnegative integer.'
      using errcode = '22023';
  end if;

  select pg_catalog.count(*) into v_book_count
  from pg_catalog.jsonb_object_keys(p_state -> 'books');
  if v_book_count > 73 then
    raise exception 'Reading state contains too many books.'
      using errcode = '22023';
  end if;

  for v_entry in
    select key, value from pg_catalog.jsonb_each(p_state -> 'books')
  loop
    if not exists (
      select 1 from private.bible_books b where b.book_id = v_entry.key
    ) then
      raise exception 'Unknown Bible book id: %.', v_entry.key
        using errcode = '22023';
    end if;
    if pg_catalog.jsonb_typeof(v_entry.value) is distinct from 'object'
       or (select pg_catalog.count(*) from pg_catalog.jsonb_object_keys(v_entry.value)) <> 2
       or not (v_entry.value ?& array['c', 't'])
       or pg_catalog.jsonb_typeof(v_entry.value -> 'c') is distinct from 'array'
       or pg_catalog.jsonb_typeof(v_entry.value -> 't') is distinct from 'number'
       or (v_entry.value ->> 't') !~ '^(0|[1-9][0-9]*)$' then
      raise exception 'Invalid book progress record for %.', v_entry.key
        using errcode = '22023';
    end if;
    if pg_catalog.jsonb_array_length(v_entry.value -> 'c') > (
      select b.chapter_count from private.bible_books b where b.book_id = v_entry.key
    ) then
      raise exception 'Too many chapters for book %.', v_entry.key
        using errcode = '22023';
    end if;
    if exists (
      select 1
      from pg_catalog.jsonb_array_elements(v_entry.value -> 'c') as c(value)
      where pg_catalog.jsonb_typeof(c.value) <> 'number'
         or (c.value #>> '{}') !~ '^[1-9][0-9]*$'
         or (c.value #>> '{}')::numeric > (
           select b.chapter_count from private.bible_books b where b.book_id = v_entry.key
         )
    ) then
      raise exception 'Invalid chapter number for book %.', v_entry.key
        using errcode = '22023';
    end if;
    if (
      select pg_catalog.count(*) <> pg_catalog.count(distinct (c.value #>> '{}'))
      from pg_catalog.jsonb_array_elements(v_entry.value -> 'c') as c(value)
    ) then
      raise exception 'Duplicate chapter number for book %.', v_entry.key
        using errcode = '22023';
    end if;
  end loop;

  for v_completed in
    select value from pg_catalog.jsonb_array_elements(p_state -> 'completedEver')
  loop
    if pg_catalog.jsonb_typeof(v_completed) <> 'string'
       or not exists (
         select 1 from private.bible_books b
         where b.book_id = v_completed #>> '{}'
       ) then
      raise exception 'completedEver contains an invalid book id.'
        using errcode = '22023';
    end if;
  end loop;
  if pg_catalog.jsonb_array_length(p_state -> 'completedEver') > 73
     or (
       select pg_catalog.count(*) <> pg_catalog.count(distinct value #>> '{}')
       from pg_catalog.jsonb_array_elements(p_state -> 'completedEver') as e(value)
     ) then
    raise exception 'completedEver contains too many or duplicate book ids.'
      using errcode = '22023';
  end if;
end;
$function$;

create or replace function private.refresh_public_profile(p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_state jsonb;
  v_username text;
  v_opt_in boolean;
  v_cycle bigint;
  v_chapters_cycle integer;
  v_chapters_read bigint;
  v_completed_books smallint;
  v_max_stars bigint;
  v_completed_ids text[];
begin
  select rp.state, p.username, p.leaderboard_opt_in
    into v_state, v_username, v_opt_in
  from public.reading_progress rp
  join public.profiles p on p.user_id = rp.user_id
  where rp.user_id = p_user_id;

  if not found or not v_opt_in or v_username is null then
    delete from public.public_profiles where user_id = p_user_id;
    return;
  end if;

  v_cycle := (v_state ->> 'cycle')::bigint;
  select coalesce(pg_catalog.sum(pg_catalog.jsonb_array_length(b.value -> 'c')), 0)::integer
    into v_chapters_cycle
  from pg_catalog.jsonb_each(v_state -> 'books') as b(key, value);
  v_chapters_read := v_cycle * 1334 + v_chapters_cycle;
  select pg_catalog.count(*)::smallint into v_completed_books
  from pg_catalog.jsonb_each(v_state -> 'books') as b(key, value)
  join private.bible_books meta on meta.book_id = b.key
  where pg_catalog.jsonb_array_length(b.value -> 'c') >= meta.chapter_count;
  v_max_stars := greatest((v_state ->> 'maxStarsEver')::bigint, v_chapters_read);
  select coalesce(array_agg(x.book_id order by x.book_id), '{}'::text[])
    into v_completed_ids
  from (
    select pg_catalog.jsonb_array_elements_text(v_state -> 'completedEver') as book_id
  ) x;

  insert into public.public_profiles (
    user_id, username, chapters_cycle, chapters_read, completed_book_ids,
    completed_books, max_stars, times_completed, updated_at
  ) values (
    p_user_id, v_username, v_chapters_cycle, v_chapters_read, v_completed_ids,
    v_completed_books, v_max_stars, v_cycle, pg_catalog.clock_timestamp()
  )
  on conflict (user_id) do update set
    username = excluded.username,
    chapters_cycle = excluded.chapters_cycle,
    chapters_read = excluded.chapters_read,
    completed_book_ids = excluded.completed_book_ids,
    completed_books = excluded.completed_books,
    max_stars = excluded.max_stars,
    times_completed = excluded.times_completed,
    updated_at = excluded.updated_at;
end;
$function$;

create or replace function private.create_user_rows()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  insert into public.profiles (user_id) values (new.id)
  on conflict (user_id) do nothing;
  insert into public.reading_progress (user_id) values (new.id)
  on conflict (user_id) do nothing;
  return new;
end;
$function$;

create trigger on_auth_user_created_bible_track
  after insert on auth.users
  for each row execute function private.create_user_rows();

create or replace function public.merge_reading_progress(p_state jsonb, p_show_on_leaderboard boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_local_cycle bigint;
  v_remote_cycle bigint;
  v_cycle bigint;
  v_local jsonb := p_state;
  v_remote jsonb;
  v_merged_books jsonb := '{}'::jsonb;
  v_local_book jsonb;
  v_remote_book jsonb;
  v_book record;
  v_chapters jsonb;
  v_completed jsonb;
  v_username text;
  v_username_at bigint;
  v_remote_username text;
  v_remote_username_at bigint;
  v_max_stars bigint;
  v_chapters_cycle bigint;
  v_local_chapters_cycle bigint;
  v_remote_chapters_cycle bigint;
  v_local_lifetime bigint;
  v_remote_lifetime bigint;
  v_lifetime bigint;
  v_revision bigint;
  v_updated_at timestamptz;
begin
  if v_uid is null then
    raise exception 'Authentication is required.' using errcode = '42501';
  end if;
  perform private.validate_reading_state(v_local);

  insert into public.profiles (user_id) values (v_uid)
  on conflict (user_id) do nothing;
  insert into public.reading_progress (user_id) values (v_uid)
  on conflict (user_id) do nothing;

  select username, username_updated_at
    into v_remote_username, v_remote_username_at
  from public.profiles
  where user_id = v_uid
  for update;
  select state, revision, updated_at
    into v_remote, v_revision, v_updated_at
  from public.reading_progress
  where user_id = v_uid
  for update;

  v_local_cycle := (v_local ->> 'cycle')::bigint;
  v_remote_cycle := (v_remote ->> 'cycle')::bigint;
  v_cycle := greatest(v_local_cycle, v_remote_cycle);

  for v_book in
    select k as book_id from (
      select pg_catalog.jsonb_object_keys(
        case when v_local_cycle = v_cycle then v_local -> 'books' else '{}'::jsonb end
      ) as k
      union
      select pg_catalog.jsonb_object_keys(
        case when v_remote_cycle = v_cycle then v_remote -> 'books' else '{}'::jsonb end
      ) as k
    ) keys
    order by k
  loop
    v_local_book := case when v_local_cycle = v_cycle
      then v_local -> 'books' -> v_book.book_id else null end;
    v_remote_book := case when v_remote_cycle = v_cycle
      then v_remote -> 'books' -> v_book.book_id else null end;

    if v_local_book is null then
      v_merged_books := v_merged_books || pg_catalog.jsonb_build_object(v_book.book_id, v_remote_book);
    elsif v_remote_book is null then
      v_merged_books := v_merged_books || pg_catalog.jsonb_build_object(v_book.book_id, v_local_book);
    elsif (v_local_book ->> 't')::bigint > (v_remote_book ->> 't')::bigint then
      v_merged_books := v_merged_books || pg_catalog.jsonb_build_object(v_book.book_id, v_local_book);
    elsif (v_remote_book ->> 't')::bigint > (v_local_book ->> 't')::bigint then
      v_merged_books := v_merged_books || pg_catalog.jsonb_build_object(v_book.book_id, v_remote_book);
    else
      select coalesce(pg_catalog.jsonb_agg(chapter order by chapter), '[]'::jsonb)
        into v_chapters
      from (
        select distinct (c.value #>> '{}')::integer as chapter
        from pg_catalog.jsonb_array_elements(v_local_book -> 'c') as c(value)
        union
        select distinct (c.value #>> '{}')::integer as chapter
        from pg_catalog.jsonb_array_elements(v_remote_book -> 'c') as c(value)
      ) merged_chapters;
      v_merged_books := v_merged_books || pg_catalog.jsonb_build_object(
        v_book.book_id,
        pg_catalog.jsonb_build_object('c', v_chapters, 't', (v_local_book ->> 't')::bigint)
      );
    end if;
  end loop;

  select coalesce(pg_catalog.jsonb_agg(to_jsonb(book_id) order by book_id), '[]'::jsonb)
    into v_completed
  from (
    select value #>> '{}' as book_id
    from pg_catalog.jsonb_array_elements(v_local -> 'completedEver')
    union
    select value #>> '{}'
    from pg_catalog.jsonb_array_elements(v_remote -> 'completedEver')
  ) completed;

  select coalesce(pg_catalog.sum(pg_catalog.jsonb_array_length(value -> 'c')), 0)::bigint
    into v_chapters_cycle
  from pg_catalog.jsonb_each(v_merged_books) as b(key, value);
  select coalesce(pg_catalog.sum(pg_catalog.jsonb_array_length(value -> 'c')), 0)::bigint
    into v_local_chapters_cycle
  from pg_catalog.jsonb_each(v_local -> 'books') as b(key, value);
  select coalesce(pg_catalog.sum(pg_catalog.jsonb_array_length(value -> 'c')), 0)::bigint
    into v_remote_chapters_cycle
  from pg_catalog.jsonb_each(v_remote -> 'books') as b(key, value);
  v_lifetime := v_cycle * 1334 + v_chapters_cycle;
  v_local_lifetime := v_local_cycle * 1334 + v_local_chapters_cycle;
  v_remote_lifetime := v_remote_cycle * 1334 + v_remote_chapters_cycle;
  v_max_stars := greatest(
    (v_local ->> 'maxStarsEver')::bigint,
    (v_remote ->> 'maxStarsEver')::bigint,
    v_local_lifetime,
    v_remote_lifetime,
    v_lifetime
  );

  v_username := v_local ->> 'username';
  v_username_at := coalesce((v_local ->> 'usernameAt')::bigint, 0);
  if v_remote_username is not null and (
    v_username is null or v_remote_username_at > v_username_at
  ) then
    v_username := v_remote_username;
    v_username_at := v_remote_username_at;
  end if;

  v_local := pg_catalog.jsonb_build_object(
    'cycle', v_cycle,
    'books', v_merged_books,
    'usernameAt', v_username_at,
    'completedEver', v_completed,
    'maxStarsEver', v_max_stars
  );
  if v_username is not null then
    v_local := v_local || pg_catalog.jsonb_build_object('username', v_username);
  end if;

  update public.profiles
  set username = v_username,
      username_updated_at = v_username_at,
      leaderboard_opt_in = p_show_on_leaderboard,
      updated_at = case
        when username is distinct from v_username
          or username_updated_at is distinct from v_username_at
          or leaderboard_opt_in is distinct from p_show_on_leaderboard
        then pg_catalog.clock_timestamp() else updated_at end
  where user_id = v_uid;

  if v_local is distinct from v_remote then
    update public.reading_progress
    set state = v_local,
        schema_version = 1,
        revision = revision + 1,
        updated_at = pg_catalog.clock_timestamp()
    where user_id = v_uid
    returning revision, updated_at into v_revision, v_updated_at;
  end if;

  perform private.refresh_public_profile(v_uid);
  return pg_catalog.jsonb_build_object(
    'state', v_local,
    'revision', v_revision,
    'updatedAt', v_updated_at
  );
end;
$function$;

create or replace function public.set_profile_username(p_username text, p_username_at bigint)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_profile public.profiles%rowtype;
begin
  if v_uid is null then
    raise exception 'Authentication is required.' using errcode = '42501';
  end if;
  if p_username is null or p_username <> pg_catalog.btrim(p_username)
     or pg_catalog.char_length(p_username) not between 2 and 20
     or p_username !~ '[^[:space:]]' or p_username_at is null or p_username_at < 0 then
    raise exception 'Username must contain 2 to 20 trimmed characters.'
      using errcode = '22023';
  end if;
  insert into public.profiles (user_id) values (v_uid)
  on conflict (user_id) do nothing;
  insert into public.reading_progress (user_id) values (v_uid)
  on conflict (user_id) do nothing;
  update public.profiles
  set username = p_username,
      username_updated_at = p_username_at,
      updated_at = pg_catalog.clock_timestamp()
  where user_id = v_uid
    and (username is null or p_username_at >= username_updated_at);
  select * into v_profile from public.profiles where user_id = v_uid;
  update public.reading_progress
  set state = case when v_profile.username is null
    then state - 'username'
    else state || pg_catalog.jsonb_build_object('username', v_profile.username, 'usernameAt', v_profile.username_updated_at)
    end,
      revision = revision + 1,
      updated_at = pg_catalog.clock_timestamp()
  where user_id = v_uid
    and (state ->> 'username' is distinct from v_profile.username
      or coalesce((state ->> 'usernameAt')::bigint, 0) is distinct from v_profile.username_updated_at);
  perform private.refresh_public_profile(v_uid);
  return pg_catalog.jsonb_build_object(
    'username', v_profile.username,
    'usernameAt', v_profile.username_updated_at
  );
end;
$function$;

create or replace function public.set_leaderboard_opt_in(p_opt_in boolean)
returns boolean
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'Authentication is required.' using errcode = '42501';
  end if;
  insert into public.profiles (user_id) values (v_uid)
  on conflict (user_id) do nothing;
  insert into public.reading_progress (user_id) values (v_uid)
  on conflict (user_id) do nothing;
  update public.profiles
  set leaderboard_opt_in = p_opt_in,
      updated_at = pg_catalog.clock_timestamp()
  where user_id = v_uid;
  perform private.refresh_public_profile(v_uid);
  return p_opt_in;
end;
$function$;

create or replace function public.reading_leaderboard_rank(p_chapters_read bigint)
returns bigint
language sql
stable
security invoker
set search_path = ''
as $function$
  select pg_catalog.count(*) + 1
  from public.public_profiles
  where chapters_read > greatest(p_chapters_read, 0)
$function$;

revoke all on function private.validate_reading_state(jsonb) from public, anon, authenticated;
revoke all on function private.refresh_public_profile(uuid) from public, anon, authenticated;
revoke all on function private.create_user_rows() from public, anon, authenticated;
revoke all on function public.merge_reading_progress(jsonb, boolean) from public, anon, authenticated;
revoke all on function public.set_profile_username(text, bigint) from public, anon, authenticated;
revoke all on function public.set_leaderboard_opt_in(boolean) from public, anon, authenticated;
revoke all on function public.reading_leaderboard_rank(bigint) from public, anon, authenticated;
grant execute on function public.merge_reading_progress(jsonb, boolean) to authenticated;
grant execute on function public.set_profile_username(text, bigint) to authenticated;
grant execute on function public.set_leaderboard_opt_in(boolean) to authenticated;
grant execute on function public.reading_leaderboard_rank(bigint) to authenticated;

-- The old verifier only served the now-retired Firebase token bridge.
-- Keep the historical migration immutable, but ensure the resulting schema
-- has no Firebase-specific identity function.
drop function if exists public.battle_verify_identity();

do $publication$
begin
  if exists (select 1 from pg_catalog.pg_publication where pubname = 'supabase_realtime')
     and not exists (
       select 1 from pg_catalog.pg_publication_tables
       where pubname = 'supabase_realtime'
         and schemaname = 'public'
         and tablename = 'public_profiles'
     ) then
    execute 'alter publication supabase_realtime add table public.public_profiles';
  end if;
end;
$publication$;
