begin;
select no_plan();

select is(
  (select pg_catalog.count(*)::integer from private.bible_books),
  73,
  'the validator has all 73 books from the app dataset'
);
select is(
  (select pg_catalog.sum(chapter_count)::integer from private.bible_books),
  1334,
  'the book metadata totals the app dataset chapter count'
);
select is(
  (select pg_catalog.count(*)::integer from private.bible_books where chapter_count <= 0),
  0,
  'every Bible book has a positive chapter count'
);
select is(
  (select relrowsecurity from pg_catalog.pg_class where oid = 'public.profiles'::regclass),
  true,
  'profiles has RLS enabled'
);
select is(
  (select relrowsecurity from pg_catalog.pg_class where oid = 'public.reading_progress'::regclass),
  true,
  'reading_progress has RLS enabled'
);
select is(
  (select relrowsecurity from pg_catalog.pg_class where oid = 'public.public_profiles'::regclass),
  true,
  'public_profiles has RLS enabled'
);
select is(
  has_table_privilege('anon', 'public.reading_progress', 'SELECT'),
  false,
  'anonymous role cannot select private progress'
);
select is(
  has_table_privilege('authenticated', 'public.reading_progress', 'UPDATE'),
  false,
  'authenticated clients cannot bypass the merge RPC with direct updates'
);
select is(
  has_function_privilege('anon', 'public.merge_reading_progress(jsonb)', 'EXECUTE'),
  false,
  'anonymous role cannot call the merge RPC'
);
select is(
  has_function_privilege('authenticated', 'public.merge_reading_progress(jsonb)', 'EXECUTE'),
  true,
  'authenticated role can call the merge RPC'
);
select is(
  has_function_privilege('anon', 'public.set_leaderboard_opt_in(boolean)', 'EXECUTE'),
  false,
  'anonymous role cannot change leaderboard visibility'
);
select is(
  has_function_privilege('authenticated', 'public.set_leaderboard_opt_in(boolean)', 'EXECUTE'),
  true,
  'authenticated role can change its own leaderboard visibility through the RPC'
);
select is(
  has_function_privilege('public', 'public.set_profile_username(text,bigint)', 'EXECUTE'),
  false,
  'PUBLIC cannot call the username RPC'
);
select is(
  has_function_privilege('authenticated', 'private.refresh_public_profile(uuid)', 'EXECUTE'),
  false,
  'authenticated role cannot call the internal public-profile refresh helper'
);
select is(
  pg_catalog.to_regprocedure('public.battle_verify_identity()') is null,
  true,
  'the retired Firebase identity RPC is absent from the resulting schema'
);

set local role anon;
select throws_ok(
  'select count(*) from public.reading_progress',
  '42501', null,
  'anonymous SQL access to progress is denied'
);
select throws_ok(
  'select public.merge_reading_progress(''{}''::jsonb)',
  '42501', null,
  'anonymous callers cannot execute progress synchronization'
);
reset role;

insert into auth.users (id, email) values
  ('10000000-0000-4000-8000-000000000001', 'reader-a@example.test'),
  ('20000000-0000-4000-8000-000000000002', 'reader-b@example.test');

select is(
  (select pg_catalog.count(*)::integer from public.profiles),
  2,
  'new Auth users receive one profile each'
);
select is(
  (select pg_catalog.count(*)::integer from public.reading_progress),
  2,
  'new Auth users receive one default progress row each'
);
select is(
  (select state from public.reading_progress where user_id = '10000000-0000-4000-8000-000000000001'),
  '{"cycle":0,"books":{},"usernameAt":0,"completedEver":[],"maxStarsEver":0}'::jsonb,
  'new users start with the empty reading state'
);
select is(
  (select leaderboard_opt_in from public.profiles where user_id = '10000000-0000-4000-8000-000000000001'),
  false,
  'new users are opted out of the leaderboard'
);
select is(
  (select pg_catalog.count(*)::integer from public.public_profiles),
  0,
  'new users do not receive a public projection before opting in'
);
select throws_ok(
  $$insert into public.reading_progress (user_id) values ('30000000-0000-4000-8000-000000000003')$$,
  '23503', null,
  'progress cannot reference a nonexistent Auth user'
);

select set_config(
  'request.jwt.claims',
  '{"sub":"10000000-0000-4000-8000-000000000001","role":"authenticated"}',
  true
);
set local role authenticated;
select is(
  (select pg_catalog.count(*)::integer from public.reading_progress),
  1,
  'User A sees only their private progress row'
);
select throws_ok(
  $$update public.profiles set leaderboard_opt_in = true where user_id = '20000000-0000-4000-8000-000000000002'$$,
  '42501', null,
  'User A cannot directly modify User B profile'
);
select throws_ok(
  $$update public.reading_progress set state = '{}'::jsonb where user_id = '20000000-0000-4000-8000-000000000002'$$,
  '42501', null,
  'User A cannot directly modify User B progress'
);

select is(
  (public.merge_reading_progress(
    '{"cycle":0,"books":{"gen":{"c":[1,2],"t":100}},"usernameAt":0,"completedEver":[],"maxStarsEver":0}'::jsonb
  ) -> 'state' -> 'books' -> 'gen' -> 'c'),
  '[1,2]'::jsonb,
  'first progress sync stores chapters in the existing c/t document format'
);
select is(
  (select revision from public.reading_progress where user_id = auth.uid()),
  1::bigint,
  'first changed state increments revision'
);
select is(
  (public.merge_reading_progress(
    '{"cycle":0,"books":{"gen":{"c":[1,2],"t":100}},"usernameAt":0,"completedEver":[],"maxStarsEver":0}'::jsonb
  ) ->> 'revision')::bigint,
  1::bigint,
  'an identical retry is idempotent and does not increment revision'
);

select is(
  (public.merge_reading_progress(
    '{"cycle":0,"books":{"gen":{"c":[3],"t":101},"exo":{"c":[1],"t":5}},"usernameAt":0,"completedEver":["gen"],"maxStarsEver":120}'::jsonb
  ) -> 'state' -> 'books' -> 'gen' -> 'c'),
  '[3]'::jsonb,
  'the newer per-book timestamp wins'
);
select is(
  (public.merge_reading_progress(
    '{"cycle":0,"books":{"gen":{"c":[4],"t":101}},"usernameAt":0,"completedEver":["gen"],"maxStarsEver":120}'::jsonb
  ) -> 'state' -> 'books' -> 'gen' -> 'c'),
  '[3,4]'::jsonb,
  'equal per-book timestamps union chapter sets'
);
select is(
  (public.merge_reading_progress(
    '{"cycle":0,"books":{"gen":{"c":[],"t":102}},"usernameAt":0,"completedEver":["gen"],"maxStarsEver":120}'::jsonb
  ) -> 'state' -> 'books' -> 'gen'),
  '{"c":[],"t":102}'::jsonb,
  'a timestamped empty book record is retained as a clear tombstone'
);
select is(
  (public.merge_reading_progress(
    '{"cycle":1,"books":{"gen":{"c":[1],"t":200}},"usernameAt":0,"completedEver":[],"maxStarsEver":100}'::jsonb
  ) -> 'state' -> 'books'),
  '{"gen":{"c":[1],"t":200}}'::jsonb,
  'higher reading cycle replaces lower-cycle book progress'
);
select is(
  (public.merge_reading_progress(
    '{"cycle":0,"books":{"exo":{"c":[1],"t":999}},"usernameAt":0,"completedEver":["exo"],"maxStarsEver":10}'::jsonb
  ) -> 'state' -> 'books'),
  '{"gen":{"c":[1],"t":200}}'::jsonb,
  'a stale lower-cycle update cannot replace current-cycle books'
);
select is(
  (select state -> 'completedEver' from public.reading_progress where user_id = auth.uid()),
  '["exo","gen"]'::jsonb,
  'completed-book history is merged as a sorted union across cycles'
);
select is(
  (select (state ->> 'maxStarsEver')::bigint from public.reading_progress where user_id = auth.uid()),
  1335::bigint,
  'maximum lifetime stars do not decrease after a lower incoming value'
);
select is(
  (public.merge_reading_progress(
    '{"cycle":1,"books":{"gen":{"c":[1,2],"t":201}},"usernameAt":0,"completedEver":["exo","gen"],"maxStarsEver":0}'::jsonb
  ) -> 'state' ->> 'maxStarsEver'),
  '1336',
  'maximum lifetime stars stay at least cycle total plus current chapters'
);
select is(
  (public.merge_reading_progress(
    '{"cycle":1,"books":{"gen":{"c":[3],"t":202},"exo":{"c":[2],"t":300}},"usernameAt":0,"completedEver":["gen","exo"],"maxStarsEver":1336}'::jsonb
  ) -> 'state' -> 'books'),
  '{"exo":{"c":[2],"t":300},"gen":{"c":[3],"t":202}}'::jsonb,
  'serialized device snapshots preserve independent per-book changes'
);
select is(
  (public.merge_reading_progress(
    pg_catalog.jsonb_build_object(
      'cycle', 1,
      'books', pg_catalog.jsonb_build_object(
        'gen', pg_catalog.jsonb_build_object(
          'c', (select pg_catalog.jsonb_agg(n) from pg_catalog.generate_series(1, 50) n),
          't', 201
        )
      ),
      'usernameAt', 0,
      'completedEver', '[]'::jsonb,
      'maxStarsEver', 0
    )
  ) -> 'state' ->> 'maxStarsEver')::bigint,
  1384::bigint,
  'a stale last-write-wins chapter snapshot still contributes to the historical star high-water mark'
);

select is(
  (public.set_profile_username('Faith Reader', 200) ->> 'username'),
  'Faith Reader',
  'username RPC accepts trimmed names in the existing 2-to-20 range'
);
select is(
  (public.merge_reading_progress(
    '{"cycle":1,"books":{},"username":"Older Name","usernameAt":100,"completedEver":[],"maxStarsEver":0}'::jsonb
  ) -> 'state' ->> 'username'),
  'Faith Reader',
  'newer remote username timestamp wins over stale local username'
);
select is(
  (public.merge_reading_progress(
    '{"cycle":1,"books":{},"username":"Same-Time Local","usernameAt":200,"completedEver":[],"maxStarsEver":0}'::jsonb
  ) -> 'state' ->> 'username'),
  'Same-Time Local',
  'equal username timestamps preserve the local-side tie behavior'
);

select is(public.set_leaderboard_opt_in(true), true, 'opt-in RPC returns the new visibility');
select is(
  (select username from public.public_profiles where user_id = auth.uid()),
  'Same-Time Local',
  'opt-in publishes the allowlisted profile projection'
);
select is(
  (select chapters_read from public.public_profiles where user_id = auth.uid()),
  1336::bigint,
  'public chapter count reflects lifetime reading semantics'
);
select is(
  (select times_completed from public.public_profiles where user_id = auth.uid()),
  1::bigint,
  'public timesCompleted maps to the current cycle count'
);
select is(
  (select pg_catalog.cardinality(completed_book_ids) from public.public_profiles where user_id = auth.uid()),
  2,
  'public completed-book IDs use the private completedEver source'
);
select is(
  (select pg_catalog.count(*)::integer from information_schema.columns
   where table_schema = 'public' and table_name = 'public_profiles'
     and column_name in ('email', 'state', 'books')),
  0,
  'public projection contains no email or private progress state'
);
select is(
  (public.reading_leaderboard_rank(1336) = 1),
  true,
  'leaderboard rank counts only opted-in rows with a higher chapter total'
);
reset role;
select set_config(
  'request.jwt.claims',
  '{"sub":"20000000-0000-4000-8000-000000000002","role":"authenticated"}',
  true
);
set local role authenticated;
select is(
  (select pg_catalog.count(*)::integer from public.reading_progress),
  1,
  'User B sees only their private progress row'
);
select is(
  public.merge_reading_progress(
    '{"cycle":0,"books":{"gen":{"c":[1],"t":1}},"usernameAt":0,"completedEver":["gen"],"maxStarsEver":0}'::jsonb
  ) -> 'state' -> 'books' -> 'gen' -> 'c',
  '[1]'::jsonb,
  'User B receives independent progress state'
);
select is(
  (public.set_profile_username('Bible Reader', 10) ->> 'username'),
  'Bible Reader',
  'User B can create their own username'
);
select is(public.set_leaderboard_opt_in(true), true, 'User B opts in explicitly');
select is(
  (select user_id from public.public_profiles order by chapters_read desc limit 1),
  '10000000-0000-4000-8000-000000000001'::uuid,
  'leaderboard sorting returns the higher chapter total first'
);
select is(
  (select pg_catalog.count(*)::integer from public.public_profiles
   where 'gen' = any(completed_book_ids)),
  2,
  'chapter-finisher lookup finds opted-in users with the book in completed history'
);
reset role;

select set_config(
  'request.jwt.claims',
  '{"sub":"10000000-0000-4000-8000-000000000001","role":"authenticated"}',
  true
);
set local role authenticated;
select is(public.set_leaderboard_opt_in(false), false, 'opt-out RPC returns the new visibility');
select is(
  (select pg_catalog.count(*)::integer from public.public_profiles where user_id = auth.uid()),
  0,
  'opt-out removes the physical public projection immediately'
);
select lives_ok(
  $$select public.merge_reading_progress('{"cycle":1,"books":{"gen":{"c":[1],"t":500}},"usernameAt":0,"completedEver":["gen"],"maxStarsEver":1334}'::jsonb)$$,
  'progress synchronization still works after opt-out'
);
select is(
  (select leaderboard_opt_in from public.profiles where user_id = auth.uid()),
  false,
  'stale progress synchronization cannot re-enable visibility'
);
select is(
  (select pg_catalog.count(*)::integer from public.public_profiles where user_id = auth.uid()),
  0,
  'stale progress synchronization cannot recreate the public projection'
);
select lives_ok(
  $$select public.merge_reading_progress('{"cycle":1,"books":{"gen":{"c":[1,2],"t":501}},"usernameAt":0,"completedEver":["gen"],"maxStarsEver":1334}'::jsonb)$$,
  'repeated progress synchronization still works after opt-out'
);
select is(
  (select pg_catalog.count(*)::integer from public.public_profiles where user_id = auth.uid()),
  0,
  'repeated progress synchronization continues to preserve opt-out'
);
reset role;

select set_config(
  'request.jwt.claims',
  '{"sub":"10000000-0000-4000-8000-000000000001","role":"authenticated"}',
  true
);
set local role authenticated;
select throws_ok(
  $$select public.merge_reading_progress('{"cycle":0,"books":{"bogus":{"c":[1],"t":1}},"completedEver":[],"maxStarsEver":0}'::jsonb)$$,
  '22023', 'Unknown Bible book id: bogus.',
  'unknown book ids are rejected'
);
select throws_ok(
  $$select public.merge_reading_progress('{"cycle":0,"books":{"gen":{"c":[0],"t":1}},"completedEver":[],"maxStarsEver":0}'::jsonb)$$,
  '22023', 'Invalid chapter number for book gen.',
  'chapter zero is rejected'
);
select throws_ok(
  $$select public.merge_reading_progress('{"cycle":0,"books":{"gen":{"c":[51],"t":1}},"completedEver":[],"maxStarsEver":0}'::jsonb)$$,
  '22023', 'Invalid chapter number for book gen.',
  'chapter beyond the book range is rejected'
);
select throws_ok(
  $$select public.merge_reading_progress('{"cycle":0,"books":{"gen":{"c":[1,1],"t":1}},"completedEver":[],"maxStarsEver":0}'::jsonb)$$,
  '22023', 'Duplicate chapter number for book gen.',
  'duplicate chapter numbers are rejected'
);
select throws_ok(
  $$select public.merge_reading_progress('{"cycle":0,"books":{"gen":{"c":[1]}},"completedEver":[],"maxStarsEver":0}'::jsonb)$$,
  '22023', 'Invalid or out-of-range book progress record for gen.',
  'incomplete book records are rejected'
);
select throws_ok(
  $$select public.merge_reading_progress('{"cycle":0,"books":{},"completedEver":["bogus"],"maxStarsEver":0}'::jsonb)$$,
  '22023', 'completedEver contains an invalid book id.',
  'invalid completed-book IDs are rejected'
);
select throws_ok(
  $$select public.merge_reading_progress('{"cycle":-1,"books":{},"completedEver":[],"maxStarsEver":0}'::jsonb)$$,
  '22023', 'Reading state has invalid or out-of-range required fields.',
  'negative cycle values are rejected'
);
select throws_ok(
  $$select public.merge_reading_progress('{"cycle":6921894128002237,"books":{},"completedEver":[],"maxStarsEver":0}'::jsonb)$$,
  '22023', 'Reading state has invalid or out-of-range required fields.',
  'cycle bounds prevent lifetime chapter arithmetic overflow'
);
select throws_ok(
  $$select public.merge_reading_progress('{"cycle":0,"books":{},"completedEver":[],"maxStarsEver":9223372036854775808}'::jsonb)$$,
  '22023', 'Reading state has invalid or out-of-range required fields.',
  'lifetime star values outside bigint are rejected before casting'
);
select throws_ok(
  $$select public.merge_reading_progress('{"cycle":0,"books":{"gen":{"c":[],"t":8640000000000001}},"completedEver":[],"maxStarsEver":0}'::jsonb)$$,
  '22023', 'Invalid or out-of-range book progress record for gen.',
  'timestamps stay within Dart DateTime milliseconds'
);
select throws_ok(
  $$select public.set_profile_username('Valid Name', 8640000000000001)$$,
  '22023', 'Username timestamp must be a nonnegative Flutter DateTime millisecond value.',
  'username timestamps stay within Dart DateTime milliseconds'
);
select throws_ok(
  $$select public.merge_reading_progress('{"cycle":0,"books":{},"completedEver":[],"maxStarsEver":0,"email":"private@example.test"}'::jsonb)$$,
  '22023', 'Reading state contains an unsupported field.',
  'unknown or private payload fields are rejected'
);
select throws_ok(
  $$select public.merge_reading_progress(('{}'::jsonb || jsonb_build_object('note', repeat('x', 66000))) || '{"cycle":0,"books":{},"completedEver":[],"maxStarsEver":0}'::jsonb)$$,
  '22023', 'Reading state must be an object no larger than 64 KiB.',
  'oversized state payloads are rejected'
);
select throws_ok(
  $$select public.set_profile_username('x', 1)$$,
  '22023', 'Username must contain 2 to 20 trimmed characters.',
  'username validation matches the application minimum'
);
select throws_ok(
  $$select public.set_profile_username(' padded ', 1)$$,
  '22023', 'Username must contain 2 to 20 trimmed characters.',
  'username validation rejects untrimmed values'
);

reset role;
select * from finish();
rollback;
