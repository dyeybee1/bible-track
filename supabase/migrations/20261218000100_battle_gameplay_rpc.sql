-- Bible Battle gameplay RPCs. The private tables remain inaccessible directly.
-- This migration is local until a separate hosted migration approval is given.

alter table private.battle_rooms
  add column rps_no_submission_rounds smallint not null default 0
    check (rps_no_submission_rounds between 0 and 2);

-- Emit only a wake-up/version signal. Clients must obtain sanitized state via
-- battle_get_state; no answers, choices, codes, or scores are broadcast here.
create function private.battle_emit_state(p_room_id uuid, p_version bigint)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
begin
  perform realtime.send(
    pg_catalog.jsonb_build_object('version', p_version),
    'battle_state',
    'battle:' || p_room_id::text,
    true
  );
exception when others then
  -- Realtime is a wake-up path; RPC snapshots remain authoritative.
  raise warning 'Battle state broadcast failed for room %: %', p_room_id, sqlstate;
end;
$function$;

create function private.battle_finish(
  p_room_id uuid,
  p_outcome text,
  p_winner_slot smallint default null,
  p_apply_awards boolean default true
)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  r private.battle_rooms%rowtype;
  v1 uuid;
  v2 uuid;
  c1 smallint;
  c2 smallint;
  now_at timestamptz := pg_catalog.clock_timestamp();
  next_status text;
begin
  select * into r from private.battle_rooms where room_id = p_room_id for update;
  if not found or r.status in ('completed','forfeited','expired','abandoned') then
    return;
  end if;
  if p_outcome not in ('player_1','player_2','draw','forfeit_player_1','forfeit_player_2','abandoned') then
    raise exception 'Invalid Battle outcome';
  end if;
  select user_id into v1 from private.battle_participants where room_id=p_room_id and slot=1;
  select user_id into v2 from private.battle_participants where room_id=p_room_id and slot=2;
  select pg_catalog.count(*) filter (where p.slot=1 and a.is_correct)::smallint,
         pg_catalog.count(*) filter (where p.slot=2 and a.is_correct)::smallint
    into c1,c2
  from private.battle_participants p
  left join private.battle_answers a on a.room_id=p.room_id and a.user_id=p.user_id
  where p.room_id=p_room_id;
  c1 := coalesce(c1,0); c2 := coalesce(c2,0);

  if p_apply_awards then
    insert into private.battle_match_awards(room_id,slot,correct_answers)
    values (p_room_id,1,c1),(p_room_id,2,c2)
    on conflict (room_id,slot) do nothing;
  end if;

  if p_apply_awards and v1 is not null then
    insert into private.battle_stats(user_id,correct_answers) values(v1,c1)
    on conflict(user_id) do update set correct_answers=private.battle_stats.correct_answers+excluded.correct_answers,
      updated_at=now_at;
  end if;
  if p_apply_awards and v2 is not null then
    insert into private.battle_stats(user_id,correct_answers) values(v2,c2)
    on conflict(user_id) do update set correct_answers=private.battle_stats.correct_answers+excluded.correct_answers,
      updated_at=now_at;
  end if;

  if p_outcome <> 'abandoned' then
    if v1 is not null then
      insert into private.battle_stats(user_id,matches_played,wins,draws,losses,correct_answers)
      values(v1,1,coalesce((p_winner_slot=1)::int,0),(p_outcome='draw')::int,coalesce((p_winner_slot=2)::int,0),0)
      on conflict(user_id) do update set matches_played=private.battle_stats.matches_played+1,
        wins=private.battle_stats.wins+excluded.wins, draws=private.battle_stats.draws+excluded.draws,
        losses=private.battle_stats.losses+excluded.losses, updated_at=now_at;
    end if;
    if v2 is not null then
      insert into private.battle_stats(user_id,matches_played,wins,draws,losses,correct_answers)
      values(v2,1,coalesce((p_winner_slot=2)::int,0),(p_outcome='draw')::int,coalesce((p_winner_slot=1)::int,0),0)
      on conflict(user_id) do update set matches_played=private.battle_stats.matches_played+1,
        wins=private.battle_stats.wins+excluded.wins, draws=private.battle_stats.draws+excluded.draws,
        losses=private.battle_stats.losses+excluded.losses, updated_at=now_at;
    end if;
  end if;

  next_status := case
    when p_outcome in ('player_1','player_2','draw') then 'completed'
    when p_outcome in ('forfeit_player_1','forfeit_player_2') then 'forfeited'
    else 'abandoned' end;
  update private.battle_rooms set status=next_status, result_outcome=p_outcome,
    deadline_at=null, room_code_hash=null, finished_at=now_at, updated_at=now_at,
    state_version=state_version+1 where room_id=p_room_id returning * into r;
  insert into private.battle_match_results(room_id,outcome,winner_slot,player_1_correct,player_2_correct)
  values(p_room_id,p_outcome,p_winner_slot,c1,c2)
  on conflict(room_id) do nothing;
  perform private.battle_emit_state(p_room_id,r.state_version);
end;
$function$;

create function private.battle_start_questions(p_room_id uuid, p_book_id text)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare r private.battle_rooms%rowtype; now_at timestamptz := pg_catalog.clock_timestamp();
begin
  select * into r from private.battle_rooms where room_id=p_room_id for update;
  if not found or r.status <> 'rps_round' then return; end if;
  delete from private.battle_match_questions where room_id=p_room_id;
  insert into private.battle_match_questions(room_id,question_no,bank_version,question_id)
  select p_room_id,row_number() over(order by extensions.gen_random_bytes(16))::smallint,
         q.bank_version,q.question_id
  from private.battle_questions q
  where q.bank_version=r.bank_version and q.book_id=p_book_id
  order by extensions.gen_random_bytes(16)
  limit r.question_count;
  if (select pg_catalog.count(*) from private.battle_match_questions where room_id=p_room_id) <> r.question_count then
    raise exception 'The selected book does not have enough questions';
  end if;
  update private.battle_match_questions set opened_at=now_at,deadline_at=now_at+interval '10 seconds'
    where room_id=p_room_id and question_no=1;
  update private.battle_rooms set status='question_open',current_question_no=1,
    selected_book_id=p_book_id,deadline_at=now_at+interval '10 seconds',updated_at=now_at,
    state_version=state_version+1 where room_id=p_room_id returning * into r;
  perform private.battle_emit_state(p_room_id,r.state_version);
end;
$function$;

create function private.battle_resolve_rps(p_room_id uuid, p_due boolean default false)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  r private.battle_rooms%rowtype;
  p1 private.battle_participants%rowtype;
  p2 private.battle_participants%rowtype;
  m1 text; m2 text; chosen smallint; selected_book text; now_at timestamptz := pg_catalog.clock_timestamp();
begin
  select * into r from private.battle_rooms where room_id=p_room_id for update;
  if not found or r.status <> 'rps_round' then return; end if;
  select * into p1 from private.battle_participants where room_id=p_room_id and slot=1;
  select * into p2 from private.battle_participants where room_id=p_room_id and slot=2;
  select choice into m1 from private.battle_rps_submissions where room_id=p_room_id and round_no=r.current_rps_round and user_id=p1.user_id;
  select choice into m2 from private.battle_rps_submissions where room_id=p_room_id and round_no=r.current_rps_round and user_id=p2.user_id;
  if m1 is null and m2 is null then
    if not p_due then return; end if;
    if r.rps_no_submission_rounds >= 1 then
      perform private.battle_finish(p_room_id,'abandoned',null,false); return;
    end if;
    update private.battle_rooms set rps_no_submission_rounds=rps_no_submission_rounds+1,
      current_rps_round=current_rps_round+1,deadline_at=now_at+interval '15 seconds',
      state_version=state_version+1,updated_at=now_at where room_id=p_room_id returning * into r;
    perform private.battle_emit_state(p_room_id,r.state_version); return;
  end if;
  if m1 is null and m2 is not null then chosen:=2;
  elsif m2 is null and m1 is not null then chosen:=1;
  elsif m1=m2 then
    update private.battle_rooms set current_rps_round=current_rps_round+1,
      deadline_at=now_at+interval '15 seconds',state_version=state_version+1,updated_at=now_at
      where room_id=p_room_id returning * into r;
    delete from private.battle_rps_submissions where room_id=p_room_id and round_no=r.current_rps_round-1;
    perform private.battle_emit_state(p_room_id,r.state_version); return;
  else
    chosen:=case when (m1='rock' and m2='scissors') or (m1='paper' and m2='rock') or (m1='scissors' and m2='paper') then 1 else 2 end;
  end if;
  selected_book:=case when chosen=1 then p1.selected_book_id else p2.selected_book_id end;
  if (chosen=1 and p1.selected_random) or (chosen=2 and p2.selected_random) then
    select e.book_id into selected_book from private.battle_book_eligibility e
    where e.bank_version=r.bank_version and e.language=r.language and e.available_question_count>=r.question_count
    order by extensions.gen_random_bytes(16) limit 1;
  end if;
  if selected_book is null then raise exception 'No eligible book was found'; end if;
  perform private.battle_start_questions(p_room_id,selected_book);
end;
$function$;

create function private.battle_advance_room(p_room_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  r private.battle_rooms%rowtype; p1 private.battle_participants%rowtype; p2 private.battle_participants%rowtype;
  n timestamptz := pg_catalog.clock_timestamp(); v_outcome text; v_winner smallint; answers integer; fresh1 boolean; fresh2 boolean;
begin
  select * into r from private.battle_rooms where room_id=p_room_id for update;
  if not found then return; end if;
  if r.status='waiting_for_player' and r.waiting_expires_at<=n then
    update private.battle_rooms set status='expired',room_code_hash=null,updated_at=n,state_version=state_version+1
      where room_id=p_room_id returning * into r;
    perform private.battle_emit_state(p_room_id,r.state_version); return;
  end if;
  if r.status in ('book_selection','rps_round','question_open','question_reveal') then
    select * into p1 from private.battle_participants where room_id=p_room_id and slot=1;
    select * into p2 from private.battle_participants where room_id=p_room_id and slot=2;
    fresh1 := p1.user_id is not null and p1.server_last_seen_at > n-interval '30 seconds';
    fresh2 := p2.user_id is not null and p2.server_last_seen_at > n-interval '30 seconds';
    if not fresh1 and not fresh2 then perform private.battle_finish(p_room_id,'abandoned',null); return; end if;
    if fresh1 and not fresh2 then perform private.battle_finish(p_room_id,'forfeit_player_2',1); return; end if;
    if fresh2 and not fresh1 then perform private.battle_finish(p_room_id,'forfeit_player_1',2); return; end if;
  end if;
  if r.status='rps_round' and r.deadline_at<=n then
    perform private.battle_resolve_rps(p_room_id,true); return;
  end if;
  if r.status='question_open' then
    select pg_catalog.count(*) into answers from private.battle_answers where room_id=p_room_id and question_no=r.current_question_no;
    if answers>=2 or r.deadline_at<=n then
      update private.battle_match_questions set revealed_at=n where room_id=p_room_id and question_no=r.current_question_no;
      update private.battle_rooms set status='question_reveal',deadline_at=n+interval '3 seconds',
        state_version=state_version+1,updated_at=n where room_id=p_room_id returning * into r;
      perform private.battle_emit_state(p_room_id,r.state_version); return;
    end if;
  elsif r.status='question_reveal' and r.deadline_at<=n then
    if r.current_question_no>=r.question_count then
      select case when pg_catalog.count(*) filter(where p.slot=1 and a.is_correct) > pg_catalog.count(*) filter(where p.slot=2 and a.is_correct) then 'player_1'
                  when pg_catalog.count(*) filter(where p.slot=2 and a.is_correct) > pg_catalog.count(*) filter(where p.slot=1 and a.is_correct) then 'player_2' else 'draw' end
        into v_outcome from private.battle_participants p left join private.battle_answers a on a.room_id=p.room_id and a.user_id=p.user_id
        where p.room_id=p_room_id;
      v_winner:=case when v_outcome='player_1' then 1 when v_outcome='player_2' then 2 else null end;
      perform private.battle_finish(p_room_id,v_outcome,v_winner); return;
    else
      update private.battle_match_questions set opened_at=n,deadline_at=n+interval '10 seconds'
        where room_id=p_room_id and question_no=r.current_question_no+1;
      update private.battle_rooms set status='question_open',current_question_no=current_question_no+1,
        deadline_at=n+interval '10 seconds',state_version=state_version+1,updated_at=n
        where room_id=p_room_id returning * into r;
      perform private.battle_emit_state(p_room_id,r.state_version); return;
    end if;
  end if;
end;
$function$;

create function private.battle_state(p_room_id uuid, p_user_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare r private.battle_rooms%rowtype; mine private.battle_participants%rowtype; other_p private.battle_participants%rowtype;
  q private.battle_questions%rowtype; answer_idx smallint; my_correct boolean; scores jsonb; q_json jsonb; result jsonb;
begin
  select * into r from private.battle_rooms where room_id=p_room_id;
  if not found then raise exception 'Battle room was not found'; end if;
  select * into mine from private.battle_participants where room_id=p_room_id and user_id=p_user_id;
  if not found then raise exception 'Not a Battle participant'; end if;
  select * into other_p from private.battle_participants where room_id=p_room_id and slot<>mine.slot;
  select pg_catalog.jsonb_build_object(
    'player1',coalesce(pg_catalog.sum(a.is_correct::int) filter(where p.slot=1),0),
    'player2',coalesce(pg_catalog.sum(a.is_correct::int) filter(where p.slot=2),0))
    into scores from private.battle_participants p left join private.battle_answers a
      on a.room_id=p.room_id and a.user_id=p.user_id where p.room_id=p_room_id;
  q_json:=null;
  if r.current_question_no is not null then
    select qrow.* into q from private.battle_match_questions mq join private.battle_questions qrow
      on qrow.bank_version=mq.bank_version and qrow.question_id=mq.question_id
      where mq.room_id=p_room_id and mq.question_no=r.current_question_no;
    select a.selected_option,a.is_correct into answer_idx,my_correct from private.battle_answers a
      where a.room_id=p_room_id and a.question_no=r.current_question_no and a.user_id=p_user_id;
    q_json:=pg_catalog.jsonb_build_object(
      'number',r.current_question_no,
      'prompt',case when r.language='en' then q.question_en else q.question_fil end,
      'options',case when r.language='en' then to_jsonb(q.options_en) else to_jsonb(q.options_fil) end,
      'selected_option',answer_idx,
      'deadline_at',r.deadline_at,
      'revealed',r.status='question_reveal' or r.status in ('completed','forfeited','abandoned'),
      'correct_option',case when r.status='question_reveal' or r.status in ('completed','forfeited','abandoned') then q.answer_index else null end,
      'is_correct',case when r.status='question_reveal' or r.status in ('completed','forfeited','abandoned') then my_correct else null end,
      'explanation',case when r.status='question_reveal' or r.status in ('completed','forfeited','abandoned') then case when r.language='en' then q.explanation_en else q.explanation_fil end else null end
    );
  end if;
  result:=pg_catalog.jsonb_build_object(
    'room_id',r.room_id,'status',r.status,'language',r.language,'question_count',r.question_count,
    'current_question_no',r.current_question_no,'current_rps_round',r.current_rps_round,
    'selected_book_id',r.selected_book_id,'result_outcome',r.result_outcome,'state_version',r.state_version,
    'deadline_at',r.deadline_at,'waiting_expires_at',r.waiting_expires_at,
    'slot',mine.slot,'my_book_id',mine.selected_book_id,'my_random',mine.selected_random,
    'opponent_book_selected',other_p.selected_book_id is not null or other_p.selected_random,
    'opponent_random',case when other_p.selected_book_id is not null or other_p.selected_random then other_p.selected_random else null end,
    'my_rps_submitted',exists(select 1 from private.battle_rps_submissions s where s.room_id=p_room_id and s.round_no=r.current_rps_round and s.user_id=p_user_id),
    'opponent_rps_submitted',exists(select 1 from private.battle_rps_submissions s where s.room_id=p_room_id and s.round_no=r.current_rps_round and s.user_id=other_p.user_id),
    'scores',scores,'question',q_json,
    'room_code',null
  );
  return result;
end;
$function$;

-- Minimal membership predicate used only by Realtime SELECT authorization.
create function public.battle_realtime_room_member(p_topic text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select auth.uid() is not null
    and p_topic ~ '^battle:[0-9a-fA-F-]{36}$'
    and exists (
      select 1 from private.battle_participants p
      where p.room_id = substring(p_topic from 8)::uuid and p.user_id = auth.uid()
    );
$function$;
revoke all on function public.battle_realtime_room_member(text) from public, anon;
grant execute on function public.battle_realtime_room_member(text) to authenticated;

create policy battle_participants_receive_broadcasts
  on realtime.messages for select to authenticated
  using (extension='broadcast' and public.battle_realtime_room_member(realtime.topic()));

create function public.battle_get_eligible_books(p_language text, p_question_count smallint)
returns table(book_id text, available_question_count integer)
language plpgsql security definer set search_path = ''
as $function$
declare v_uid uuid:=auth.uid(); v_bank text;
begin
  if v_uid is null then raise exception 'Authentication required'; end if;
  if p_language not in ('en','fil') or p_question_count not in (5,10,15) then raise exception 'Unsupported Battle settings'; end if;
  select active_bank_version into v_bank from private.battle_question_bank_control where singleton;
  return query select e.book_id,e.available_question_count from private.battle_book_eligibility e
    where e.bank_version=v_bank and e.language=p_language and e.available_question_count>=p_question_count order by e.book_id;
end;
$function$;

create function public.battle_create_room(p_language text,p_question_count smallint,p_request_id uuid)
returns jsonb language plpgsql security definer set search_path = ''
as $function$
declare
  v_uid uuid:=auth.uid(); v_bank text; v_key text; v_code text:=''; v_alphabet text:='ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  v_bytes bytea; v_b integer; v_room uuid; v_row private.battle_rooms%rowtype; v_existing private.battle_room_creation_requests%rowtype;
  i integer; tries integer:=0;
begin
  if v_uid is null then raise exception 'Authentication required'; end if;
  if p_language not in ('en','fil') or p_question_count not in (5,10,15) or p_request_id is null then raise exception 'Invalid Battle settings'; end if;
  select * into v_existing from private.battle_room_creation_requests where user_id=v_uid and request_id=p_request_id;
  if found then
    select * into v_row from private.battle_rooms where room_id=v_existing.room_id;
    if not found or v_row.language<>p_language or v_row.question_count<>p_question_count then raise exception 'Room request conflicts with its original settings'; end if;
    select decrypted_secret into v_key from vault.decrypted_secrets where name='battle_room_code_'||v_existing.encryption_key_version;
    if v_key is null then raise exception 'Room-code encryption key is unavailable'; end if;
    return pg_catalog.jsonb_build_object('room_id',v_row.room_id,'room_code',extensions.pgp_sym_decrypt(v_existing.encrypted_room_code,v_key),'state',private.battle_state(v_row.room_id,v_uid));
  end if;
  select active_bank_version into v_bank from private.battle_question_bank_control where singleton;
  select decrypted_secret into v_key from vault.decrypted_secrets where name='battle_room_code_v1';
  if v_key is null or pg_catalog.length(v_key)<32 then raise exception 'Room-code key battle_room_code_v1 is not configured'; end if;
  -- Reclaim detailed rows only after their 30-day retention period. Compact
  -- result, award, and stats rows remain.
  delete from private.battle_match_questions mq using private.battle_rooms r
    where mq.room_id=r.room_id and r.finished_at<pg_catalog.clock_timestamp()-interval '30 days';
  delete from private.battle_join_attempts where attempted_at<pg_catalog.clock_timestamp()-interval '10 minutes';
  loop
    tries:=tries+1; v_code:=''; v_bytes:=extensions.gen_random_bytes(24);
    for i in 0..23 loop
      v_b:=pg_catalog.get_byte(v_bytes,i);
      if v_b<224 and pg_catalog.length(v_code)<12 then v_code:=v_code||substr(v_alphabet,(v_b%32)+1,1); end if;
    end loop;
    if pg_catalog.length(v_code)=12 then
      begin
        insert into private.battle_rooms(room_code_hash,host_user_id,bank_version,language,question_count,status)
        values(extensions.digest(pg_catalog.convert_to(v_code,'UTF8'),'sha256'),v_uid,v_bank,p_language,p_question_count,'waiting_for_player') returning * into v_row;
        exit;
      exception when unique_violation then
        if tries>=5 then raise; end if;
      end;
    end if;
    if tries>=5 then raise exception 'Could not allocate a unique room code'; end if;
  end loop;
  insert into private.battle_participants(room_id,slot,user_id) values(v_row.room_id,1,v_uid);
  insert into private.battle_room_creation_requests(user_id,request_id,room_id,encrypted_room_code,encryption_key_version)
  values(v_uid,p_request_id,v_row.room_id,extensions.pgp_sym_encrypt(v_code,v_key,'cipher-algo=aes256'),'v1');
  perform private.battle_emit_state(v_row.room_id,v_row.state_version);
  return pg_catalog.jsonb_build_object('room_id',v_row.room_id,'room_code',v_code,'state',private.battle_state(v_row.room_id,v_uid));
end;
$function$;

create function public.battle_join_room(p_room_code text)
returns jsonb language plpgsql security definer set search_path = ''
as $function$
declare v_uid uuid:=auth.uid(); v_hash bytea; r private.battle_rooms%rowtype; v_slot smallint; n timestamptz:=pg_catalog.clock_timestamp();
begin
  if v_uid is null then raise exception 'Authentication required'; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_uid::text,0));
  delete from private.battle_join_attempts where user_id=v_uid and attempted_at<n-interval '1 minute';
  if (select pg_catalog.count(*) from private.battle_join_attempts where user_id=v_uid and attempted_at>n-interval '1 minute')>=5 then
    return pg_catalog.jsonb_build_object('error','rate_limited');
  end if;
  if p_room_code is null or p_room_code !~ '^[A-HJ-NP-Z2-9]{12}$' then
    insert into private.battle_join_attempts(user_id,attempted_at) values(v_uid,n);
    return pg_catalog.jsonb_build_object('error','invalid_code');
  end if;
  v_hash:=extensions.digest(pg_catalog.convert_to(pg_catalog.upper(p_room_code),'UTF8'),'sha256');
  select * into r from private.battle_rooms where room_code_hash=v_hash for update;
  if not found or r.status<>'waiting_for_player' or r.waiting_expires_at<=n or r.host_user_id=v_uid then
    insert into private.battle_join_attempts(user_id,attempted_at) values(v_uid,n);
    return pg_catalog.jsonb_build_object('error','room_unavailable');
  end if;
  if exists(select 1 from private.battle_participants where room_id=r.room_id and user_id=v_uid) then
    return pg_catalog.jsonb_build_object('error','room_unavailable');
  end if;
  insert into private.battle_participants(room_id,slot,user_id) values(r.room_id,2,v_uid);
  update private.battle_rooms set status='book_selection',room_code_hash=null,updated_at=n,state_version=state_version+1
    where room_id=r.room_id returning * into r;
  perform private.battle_emit_state(r.room_id,r.state_version);
  return private.battle_state(r.room_id,v_uid);
end;
$function$;

create function public.battle_choose_book(p_room_id uuid,p_book_id text,p_random boolean default false)
returns jsonb language plpgsql security definer set search_path = ''
as $function$
declare v_uid uuid:=auth.uid(); r private.battle_rooms%rowtype; p private.battle_participants%rowtype; selected integer; n timestamptz:=pg_catalog.clock_timestamp();
begin
  if v_uid is null then raise exception 'Authentication required'; end if;
  select * into r from private.battle_rooms where room_id=p_room_id for update;
  if not found or r.status<>'book_selection' then raise exception 'Book selection is closed'; end if;
  select * into p from private.battle_participants where room_id=p_room_id and user_id=v_uid;
  if not found then raise exception 'Not a Battle participant'; end if;
  if p_random then
    if p_book_id is not null then raise exception 'Random selection cannot include a book'; end if;
  elsif not exists(select 1 from private.battle_book_eligibility e where e.bank_version=r.bank_version and e.language=r.language and e.book_id=p_book_id and e.available_question_count>=r.question_count) then
    raise exception 'Book is not eligible for this match';
  end if;
  update private.battle_participants set selected_book_id=p_book_id,selected_random=p_random,server_last_seen_at=n
    where room_id=p_room_id and slot=p.slot;
  select pg_catalog.count(*) into selected from private.battle_participants where room_id=p_room_id and (selected_book_id is not null or selected_random);
  if selected=2 then
    update private.battle_rooms set status='rps_round',current_rps_round=1,deadline_at=n+interval '15 seconds',state_version=state_version+1,updated_at=n where room_id=p_room_id returning * into r;
    perform private.battle_emit_state(p_room_id,r.state_version);
  else
    update private.battle_rooms set state_version=state_version+1,updated_at=n where room_id=p_room_id returning * into r;
    perform private.battle_emit_state(p_room_id,r.state_version);
  end if;
  return private.battle_state(p_room_id,v_uid);
end;
$function$;

create function public.battle_submit_rps(p_room_id uuid,p_choice text)
returns jsonb language plpgsql security definer set search_path = ''
as $function$
declare v_uid uuid:=auth.uid(); r private.battle_rooms%rowtype; n timestamptz:=pg_catalog.clock_timestamp();
begin
  if v_uid is null then raise exception 'Authentication required'; end if;
  if p_choice not in ('rock','paper','scissors') then raise exception 'Invalid RPS choice'; end if;
  select * into r from private.battle_rooms where room_id=p_room_id for update;
  if not found or not exists(select 1 from private.battle_participants where room_id=p_room_id and user_id=v_uid) then raise exception 'Not a Battle participant'; end if;
  update private.battle_participants set server_last_seen_at=n where room_id=p_room_id and user_id=v_uid;
  perform private.battle_advance_room(p_room_id);
  select * into r from private.battle_rooms where room_id=p_room_id;
  if r.status<>'rps_round' or r.deadline_at<=n then return private.battle_state(p_room_id,v_uid); end if;
  insert into private.battle_rps_submissions(room_id,round_no,user_id,choice) values(p_room_id,r.current_rps_round,v_uid,p_choice)
  on conflict(room_id,round_no,user_id) do nothing;
  if exists(select 1 from private.battle_rps_submissions where room_id=p_room_id and round_no=r.current_rps_round and user_id=v_uid and choice<>p_choice) then
    raise exception 'A different RPS choice was already submitted';
  end if;
  update private.battle_participants set server_last_seen_at=n where room_id=p_room_id and user_id=v_uid;
  if (select pg_catalog.count(*) from private.battle_rps_submissions where room_id=p_room_id and round_no=r.current_rps_round)=2 then
    perform private.battle_resolve_rps(p_room_id,false);
  else
    update private.battle_rooms set state_version=state_version+1,updated_at=n where room_id=p_room_id returning * into r;
    perform private.battle_emit_state(p_room_id,r.state_version);
  end if;
  return private.battle_state(p_room_id,v_uid);
end;
$function$;

create function public.battle_submit_answer(p_room_id uuid,p_question_no smallint,p_option smallint)
returns jsonb language plpgsql security definer set search_path = ''
as $function$
declare v_uid uuid:=auth.uid(); r private.battle_rooms%rowtype; prior private.battle_answers%rowtype; n timestamptz:=pg_catalog.clock_timestamp(); option_count integer;
begin
  if v_uid is null then raise exception 'Authentication required'; end if;
  select * into r from private.battle_rooms where room_id=p_room_id for update;
  if not found or not exists(select 1 from private.battle_participants where room_id=p_room_id and user_id=v_uid) then raise exception 'Not a Battle participant'; end if;
  select * into prior from private.battle_answers where room_id=p_room_id and question_no=p_question_no and user_id=v_uid;
  if found then
    if prior.selected_option<>p_option then raise exception 'A different answer was already submitted'; end if;
    return private.battle_state(p_room_id,v_uid);
  end if;
  update private.battle_participants set server_last_seen_at=n where room_id=p_room_id and user_id=v_uid;
  perform private.battle_advance_room(p_room_id);
  select * into r from private.battle_rooms where room_id=p_room_id;
  if r.status<>'question_open' or r.current_question_no<>p_question_no or r.deadline_at<=n then raise exception 'Question is closed'; end if;
  select pg_catalog.cardinality(case when r.language='en' then q.options_en else q.options_fil end) into option_count
  from private.battle_match_questions mq join private.battle_questions q on q.bank_version=mq.bank_version and q.question_id=mq.question_id
  where mq.room_id=p_room_id and mq.question_no=p_question_no;
  if p_option<0 or p_option>=option_count then raise exception 'Answer option is out of range'; end if;
  insert into private.battle_answers(room_id,question_no,user_id,selected_option,is_correct)
    values(p_room_id,p_question_no,v_uid,p_option,false);
  update private.battle_participants set server_last_seen_at=n where room_id=p_room_id and user_id=v_uid;
  update private.battle_rooms set state_version=state_version+1,updated_at=n where room_id=p_room_id returning * into r;
  perform private.battle_emit_state(p_room_id,r.state_version);
  perform private.battle_advance_room(p_room_id);
  return private.battle_state(p_room_id,v_uid);
end;
$function$;

create function public.battle_heartbeat(p_room_id uuid)
returns jsonb language plpgsql security definer set search_path = ''
as $function$
declare v_uid uuid:=auth.uid(); n timestamptz:=pg_catalog.clock_timestamp();
begin
  if v_uid is null then raise exception 'Authentication required'; end if;
  update private.battle_participants set server_last_seen_at=n where room_id=p_room_id and user_id=v_uid;
  if not found then raise exception 'Not a Battle participant'; end if;
  perform private.battle_advance_room(p_room_id);
  return private.battle_state(p_room_id,v_uid);
end;
$function$;

create function public.battle_get_state(p_room_id uuid)
returns jsonb language plpgsql security definer set search_path = ''
as $function$
declare v_uid uuid:=auth.uid();
begin
  if v_uid is null then raise exception 'Authentication required'; end if;
  if not exists(select 1 from private.battle_participants where room_id=p_room_id and user_id=v_uid) then raise exception 'Not a Battle participant'; end if;
  perform private.battle_advance_room(p_room_id);
  return private.battle_state(p_room_id,v_uid);
end;
$function$;

create function public.battle_resume_room()
returns jsonb language plpgsql security definer set search_path = ''
as $function$
declare v_uid uuid:=auth.uid(); r private.battle_rooms%rowtype; request_row private.battle_room_creation_requests%rowtype;
  key_value text; result jsonb;
begin
  if v_uid is null then raise exception 'Authentication required'; end if;
  select br.* into r from private.battle_rooms br join private.battle_participants bp on bp.room_id=br.room_id
  where bp.user_id=v_uid and br.status in ('waiting_for_player','book_selection','rps_round','question_open','question_reveal')
  order by br.updated_at desc limit 1;
  if not found then return pg_catalog.jsonb_build_object('active',false); end if;
  perform private.battle_advance_room(r.room_id);
  select * into r from private.battle_rooms where room_id=r.room_id;
  result:=private.battle_state(r.room_id,v_uid);
  if r.host_user_id=v_uid and r.status='waiting_for_player' then
    select * into request_row from private.battle_room_creation_requests where room_id=r.room_id and user_id=v_uid;
    if found then
      select decrypted_secret into key_value from vault.decrypted_secrets where name='battle_room_code_'||request_row.encryption_key_version;
      if key_value is not null then
        result:=pg_catalog.jsonb_set(result,'{room_code}',to_jsonb(extensions.pgp_sym_decrypt(request_row.encrypted_room_code,key_value)),true);
      end if;
    end if;
  end if;
  return pg_catalog.jsonb_set(result,'{active}',to_jsonb(true),true);
end;
$function$;

create function public.battle_forfeit(p_room_id uuid)
returns jsonb language plpgsql security definer set search_path = ''
as $function$
declare v_uid uuid:=auth.uid(); r private.battle_rooms%rowtype; slot_no smallint;
begin
  if v_uid is null then raise exception 'Authentication required'; end if;
  select * into r from private.battle_rooms where room_id=p_room_id for update;
  select slot into slot_no from private.battle_participants where room_id=p_room_id and user_id=v_uid;
  if slot_no is null then raise exception 'Not a Battle participant'; end if;
  if r.status='waiting_for_player' then
    update private.battle_rooms set status='expired',room_code_hash=null,updated_at=pg_catalog.clock_timestamp(),state_version=state_version+1 where room_id=p_room_id returning * into r;
    perform private.battle_emit_state(p_room_id,r.state_version);
  elsif r.status in ('completed','forfeited','expired','abandoned') then
    null;
  else
    perform private.battle_finish(p_room_id,case when slot_no=1 then 'forfeit_player_1' else 'forfeit_player_2' end,3-slot_no);
  end if;
  return private.battle_state(p_room_id,v_uid);
end;
$function$;

create function public.battle_get_my_stats()
returns jsonb language plpgsql stable security definer set search_path = ''
as $function$
declare v_uid uuid:=auth.uid(); s private.battle_stats%rowtype;
begin
  if v_uid is null then raise exception 'Authentication required'; end if;
  select * into s from private.battle_stats where user_id=v_uid;
  return pg_catalog.jsonb_build_object('matches_played',coalesce(s.matches_played,0),'wins',coalesce(s.wins,0),
    'draws',coalesce(s.draws,0),'losses',coalesce(s.losses,0),'correct_answers',coalesce(s.correct_answers,0));
end;
$function$;

create function public.battle_get_leaderboard(p_limit integer default 50)
returns table(username text,matches_played bigint,wins bigint,draws bigint,losses bigint,correct_answers bigint)
language plpgsql stable security definer set search_path = ''
as $function$
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  return query select p.username,s.matches_played,s.wins,s.draws,s.losses,s.correct_answers
    from private.battle_stats s join public.profiles p on p.user_id=s.user_id and p.leaderboard_opt_in
    order by s.wins desc,s.correct_answers desc,s.user_id limit greatest(1,least(coalesce(p_limit,50),100));
end;
$function$;

revoke all on function private.battle_emit_state(uuid,bigint) from public,anon,authenticated;
revoke all on function private.battle_finish(uuid,text,smallint,boolean) from public,anon,authenticated;
revoke all on function private.battle_start_questions(uuid,text) from public,anon,authenticated;
revoke all on function private.battle_resolve_rps(uuid,boolean) from public,anon,authenticated;
revoke all on function private.battle_advance_room(uuid) from public,anon,authenticated;
revoke all on function private.battle_state(uuid,uuid) from public,anon,authenticated;
revoke all on function public.battle_get_eligible_books(text,smallint) from public,anon;
revoke all on function public.battle_create_room(text,smallint,uuid) from public,anon;
revoke all on function public.battle_join_room(text) from public,anon;
revoke all on function public.battle_choose_book(uuid,text,boolean) from public,anon;
revoke all on function public.battle_submit_rps(uuid,text) from public,anon;
revoke all on function public.battle_submit_answer(uuid,smallint,smallint) from public,anon;
revoke all on function public.battle_heartbeat(uuid) from public,anon;
revoke all on function public.battle_get_state(uuid) from public,anon;
revoke all on function public.battle_resume_room() from public,anon;
revoke all on function public.battle_forfeit(uuid) from public,anon;
revoke all on function public.battle_get_my_stats() from public,anon;
revoke all on function public.battle_get_leaderboard(integer) from public,anon;
grant execute on function public.battle_get_eligible_books(text,smallint) to authenticated;
grant execute on function public.battle_create_room(text,smallint,uuid) to authenticated;
grant execute on function public.battle_join_room(text) to authenticated;
grant execute on function public.battle_choose_book(uuid,text,boolean) to authenticated;
grant execute on function public.battle_submit_rps(uuid,text) to authenticated;
grant execute on function public.battle_submit_answer(uuid,smallint,smallint) to authenticated;
grant execute on function public.battle_heartbeat(uuid) to authenticated;
grant execute on function public.battle_get_state(uuid) to authenticated;
grant execute on function public.battle_resume_room() to authenticated;
grant execute on function public.battle_forfeit(uuid) to authenticated;
grant execute on function public.battle_get_my_stats() to authenticated;
grant execute on function public.battle_get_leaderboard(integer) to authenticated;
