-- Phase 3C: separate explicit leaderboard preference changes from progress sync
-- and bound client-provided integers to Flutter/PostgreSQL-safe values.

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
     or (case
       when (p_state ->> 'cycle') ~ '^(0|[1-9][0-9]*)$'
       then (p_state ->> 'cycle')::numeric >
         pg_catalog.floor((9223372036854775807::numeric - 1334) / 1334)
       else false
     end)
     or pg_catalog.jsonb_typeof(p_state -> 'books') is distinct from 'object'
     or pg_catalog.jsonb_typeof(p_state -> 'completedEver') is distinct from 'array'
     or pg_catalog.jsonb_typeof(p_state -> 'maxStarsEver') is distinct from 'number'
     or (p_state ->> 'maxStarsEver') !~ '^(0|[1-9][0-9]*)$'
     or (case
       when (p_state ->> 'maxStarsEver') ~ '^(0|[1-9][0-9]*)$'
       then (p_state ->> 'maxStarsEver')::numeric > 9223372036854775807::numeric
       else false
     end) then
    raise exception 'Reading state has invalid or out-of-range required fields.'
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
    or (case
      when (p_state ->> 'usernameAt') ~ '^(0|[1-9][0-9]*)$'
      then (p_state ->> 'usernameAt')::numeric > 8640000000000000::numeric
      else false
    end)
  ) then
    raise exception 'Username timestamp must be a nonnegative Flutter DateTime millisecond value.'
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
       or (v_entry.value ->> 't') !~ '^(0|[1-9][0-9]*)$'
       or (case
         when (v_entry.value ->> 't') ~ '^(0|[1-9][0-9]*)$'
         then (v_entry.value ->> 't')::numeric > 8640000000000000::numeric
         else false
       end) then
      raise exception 'Invalid or out-of-range book progress record for %.', v_entry.key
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
         or case
           when (c.value #>> '{}') ~ '^[1-9][0-9]*$'
           then (c.value #>> '{}')::numeric > (
             select b.chapter_count from private.bible_books b where b.book_id = v_entry.key
           )
           else true
         end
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

-- Flutter DateTime's supported positive millisecond range, while retaining
-- every timestamp that the existing client can produce.
alter table public.profiles drop constraint if exists profiles_username_updated_at_range;
alter table public.profiles add constraint profiles_username_updated_at_range
  check (username_updated_at <= 8640000000000000);

drop function public.merge_reading_progress(jsonb, boolean);

create function public.merge_reading_progress(p_state jsonb)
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

  -- Preserve the existing username merge contract while leaving the explicit
  -- leaderboard preference untouched by progress synchronization.
  update public.profiles
  set username = v_username,
      username_updated_at = v_username_at,
      updated_at = case
        when username is distinct from v_username
          or username_updated_at is distinct from v_username_at
        then pg_catalog.clock_timestamp() else updated_at end
  where user_id = v_uid;

  -- Preference has its own explicit RPC and remains whatever the caller's
  -- serialized profile row contains. Progress sync can never toggle it.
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
     or p_username !~ '[^[:space:]]' then
    raise exception 'Username must contain 2 to 20 trimmed characters.'
      using errcode = '22023';
  end if;
  if p_username_at is null or p_username_at < 0
     or p_username_at > 8640000000000000 then
    raise exception 'Username timestamp must be a nonnegative Flutter DateTime millisecond value.'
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

revoke all on function public.merge_reading_progress(jsonb) from public, anon, authenticated;
revoke all on function public.set_profile_username(text, bigint) from public, anon, authenticated;
grant execute on function public.merge_reading_progress(jsonb) to authenticated;
grant execute on function public.set_profile_username(text, bigint) to authenticated;
