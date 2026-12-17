-- Mobile Battle improvements: six-character room codes and a synchronized RPS reveal.
-- Existing 12-character waiting-room codes remain joinable.

alter table private.battle_rooms
  drop constraint battle_rooms_status_check,
  add constraint battle_rooms_status_check check (status in (
    'waiting_for_player', 'book_selection', 'rps_round', 'rps_reveal',
    'question_open', 'question_reveal', 'completed', 'forfeited', 'expired', 'abandoned'
  )),
  add column rps_result text check (rps_result in ('draw', 'player_1', 'player_2')),
  add column rps_winner_slot smallint check (rps_winner_slot in (1, 2));

create or replace function private.battle_start_questions(p_room_id uuid, p_book_id text)
returns void language plpgsql security definer set search_path = ''
as $function$
declare r private.battle_rooms%rowtype; now_at timestamptz := pg_catalog.clock_timestamp();
begin
  select * into r from private.battle_rooms where room_id=p_room_id for update;
  if not found or r.status not in ('rps_round','rps_reveal') then return; end if;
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
    rps_result=null,rps_winner_slot=null,state_version=state_version+1
    where room_id=p_room_id returning * into r;
  perform private.battle_emit_state(p_room_id,r.state_version);
end;
$function$;

create or replace function private.battle_resolve_rps(p_room_id uuid, p_due boolean default false)
returns void language plpgsql security definer set search_path = ''
as $function$
declare
  r private.battle_rooms%rowtype; p1 private.battle_participants%rowtype; p2 private.battle_participants%rowtype;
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
    if r.rps_no_submission_rounds >= 1 then perform private.battle_finish(p_room_id,'abandoned',null,false); return; end if;
    update private.battle_rooms set rps_no_submission_rounds=rps_no_submission_rounds+1,
      current_rps_round=current_rps_round+1,deadline_at=now_at+interval '15 seconds',
      state_version=state_version+1,updated_at=now_at where room_id=p_room_id returning * into r;
    perform private.battle_emit_state(p_room_id,r.state_version); return;
  end if;
  if m1 is null and m2 is not null then chosen:=2;
  elsif m2 is null and m1 is not null then chosen:=1;
  elsif m1=m2 then
    update private.battle_rooms set status='rps_reveal',rps_result='draw',rps_winner_slot=null,
      deadline_at=now_at+interval '4 seconds',state_version=state_version+1,updated_at=now_at
      where room_id=p_room_id returning * into r;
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
  update private.battle_rooms set status='rps_reveal',rps_result=case when chosen=1 then 'player_1' else 'player_2' end,
    rps_winner_slot=chosen,selected_book_id=selected_book,deadline_at=now_at+interval '4 seconds',
    state_version=state_version+1,updated_at=now_at where room_id=p_room_id returning * into r;
  perform private.battle_emit_state(p_room_id,r.state_version);
end;
$function$;

create or replace function private.battle_advance_room(p_room_id uuid)
returns void language plpgsql security definer set search_path = ''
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
  if r.status in ('book_selection','rps_round','rps_reveal','question_open','question_reveal') then
    select * into p1 from private.battle_participants where room_id=p_room_id and slot=1;
    select * into p2 from private.battle_participants where room_id=p_room_id and slot=2;
    fresh1 := p1.user_id is not null and p1.server_last_seen_at > n-interval '30 seconds';
    fresh2 := p2.user_id is not null and p2.server_last_seen_at > n-interval '30 seconds';
    if not fresh1 and not fresh2 then perform private.battle_finish(p_room_id,'abandoned',null); return; end if;
    if fresh1 and not fresh2 then perform private.battle_finish(p_room_id,'forfeit_player_2',1); return; end if;
    if fresh2 and not fresh1 then perform private.battle_finish(p_room_id,'forfeit_player_1',2); return; end if;
  end if;
  if r.status='rps_round' and r.deadline_at<=n then perform private.battle_resolve_rps(p_room_id,true); return; end if;
  if r.status='rps_reveal' and r.deadline_at<=n then
    if r.rps_result='draw' then
      delete from private.battle_rps_submissions where room_id=p_room_id and round_no=r.current_rps_round;
      update private.battle_rooms set status='rps_round',current_rps_round=current_rps_round+1,
        rps_result=null,rps_winner_slot=null,selected_book_id=null,deadline_at=n+interval '15 seconds',
        state_version=state_version+1,updated_at=n where room_id=p_room_id returning * into r;
      perform private.battle_emit_state(p_room_id,r.state_version); return;
    end if;
    perform private.battle_start_questions(p_room_id,r.selected_book_id); return;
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

create or replace function private.battle_state(p_room_id uuid, p_user_id uuid)
returns jsonb language plpgsql security definer set search_path = ''
as $function$
declare
  r private.battle_rooms%rowtype; mine private.battle_participants%rowtype; other_p private.battle_participants%rowtype;
  q private.battle_questions%rowtype; answer_idx smallint; my_correct boolean; scores jsonb; q_json jsonb; result jsonb;
  mine_move text; other_move text; now_at timestamptz:=pg_catalog.clock_timestamp();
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
  if r.status='rps_reveal' then
    select choice into mine_move from private.battle_rps_submissions where room_id=p_room_id and round_no=r.current_rps_round and user_id=mine.user_id;
    select choice into other_move from private.battle_rps_submissions where room_id=p_room_id and round_no=r.current_rps_round and user_id=other_p.user_id;
  end if;
  q_json:=null;
  if r.current_question_no is not null then
    select qrow.* into q from private.battle_match_questions mq join private.battle_questions qrow
      on qrow.bank_version=mq.bank_version and qrow.question_id=mq.question_id
      where mq.room_id=p_room_id and mq.question_no=r.current_question_no;
    select a.selected_option,a.is_correct into answer_idx,my_correct from private.battle_answers a
      where a.room_id=p_room_id and a.question_no=r.current_question_no and a.user_id=p_user_id;
    q_json:=pg_catalog.jsonb_build_object('number',r.current_question_no,
      'prompt',case when r.language='en' then q.question_en else q.question_fil end,
      'options',case when r.language='en' then to_jsonb(q.options_en) else to_jsonb(q.options_fil) end,
      'selected_option',answer_idx,'deadline_at',r.deadline_at,
      'revealed',r.status='question_reveal' or r.status in ('completed','forfeited','abandoned'),
      'correct_option',case when r.status='question_reveal' or r.status in ('completed','forfeited','abandoned') then q.answer_index else null end,
      'is_correct',case when r.status='question_reveal' or r.status in ('completed','forfeited','abandoned') then my_correct else null end,
      'explanation',case when r.status='question_reveal' or r.status in ('completed','forfeited','abandoned') then case when r.language='en' then q.explanation_en else q.explanation_fil end else null end);
  end if;
  result:=pg_catalog.jsonb_build_object(
    'room_id',r.room_id,'status',r.status,'language',r.language,'question_count',r.question_count,
    'current_question_no',r.current_question_no,'current_rps_round',r.current_rps_round,
    'selected_book_id',r.selected_book_id,'result_outcome',r.result_outcome,'state_version',r.state_version,
    'deadline_at',r.deadline_at,'waiting_expires_at',r.waiting_expires_at,
    'slot',mine.slot,'my_book_id',mine.selected_book_id,'my_random',mine.selected_random,
    'opponent_book_id',case when r.status='rps_reveal' then other_p.selected_book_id else null end,
    'opponent_random',case when r.status='rps_reveal' and other_p.user_id is not null then other_p.selected_random else null end,
    'my_connected',mine.server_last_seen_at>now_at-interval '30 seconds',
    'opponent_connected',other_p.user_id is not null and other_p.server_last_seen_at>now_at-interval '30 seconds',
    'rps_result',case when r.status='rps_reveal' then r.rps_result else null end,
    'rps_winner_slot',case when r.status='rps_reveal' then r.rps_winner_slot else null end,
    'my_rps_choice',mine_move,'opponent_rps_choice',other_move,
    'opponent_book_selected',other_p.selected_book_id is not null or other_p.selected_random,
    'opponent_random',case when other_p.selected_book_id is not null or other_p.selected_random then other_p.selected_random else null end,
    'my_rps_submitted',exists(select 1 from private.battle_rps_submissions s where s.room_id=p_room_id and s.round_no=r.current_rps_round and s.user_id=p_user_id),
    'opponent_rps_submitted',exists(select 1 from private.battle_rps_submissions s where s.room_id=p_room_id and s.round_no=r.current_rps_round and s.user_id=other_p.user_id),
    'scores',scores,'question',q_json,'room_code',null);
  return result;
end;
$function$;

create or replace function public.battle_create_room(p_language text,p_question_count smallint,p_request_id uuid)
returns jsonb language plpgsql security definer set search_path = ''
as $function$
declare
  v_uid uuid:=auth.uid(); v_bank text; v_key text; v_code text:=''; v_alphabet text:='ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  v_bytes bytea; v_b integer; v_row private.battle_rooms%rowtype; v_existing private.battle_room_creation_requests%rowtype;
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
  delete from private.battle_match_questions mq using private.battle_rooms r
    where mq.room_id=r.room_id and r.finished_at<pg_catalog.clock_timestamp()-interval '30 days';
  delete from private.battle_join_attempts where attempted_at<pg_catalog.clock_timestamp()-interval '10 minutes';
  loop
    tries:=tries+1; v_code:=''; v_bytes:=extensions.gen_random_bytes(24);
    for i in 0..23 loop
      v_b:=pg_catalog.get_byte(v_bytes,i);
      if v_b<224 and pg_catalog.length(v_code)<6 then v_code:=v_code||substr(v_alphabet,(v_b%32)+1,1); end if;
    end loop;
    if pg_catalog.length(v_code)=6 then
      begin
        insert into private.battle_rooms(room_code_hash,host_user_id,bank_version,language,question_count,status)
        values(extensions.digest(pg_catalog.convert_to(v_code,'UTF8'),'sha256'),v_uid,v_bank,p_language,p_question_count,'waiting_for_player') returning * into v_row;
        exit;
      exception when unique_violation then
        if tries>=20 then raise exception 'Could not allocate a unique room code'; end if;
      end;
    end if;
    if tries>=20 then raise exception 'Could not allocate a unique room code'; end if;
  end loop;
  insert into private.battle_participants(room_id,slot,user_id) values(v_row.room_id,1,v_uid);
  insert into private.battle_room_creation_requests(user_id,request_id,room_id,encrypted_room_code,encryption_key_version)
  values(v_uid,p_request_id,v_row.room_id,extensions.pgp_sym_encrypt(v_code,v_key,'cipher-algo=aes256'),'v1');
  perform private.battle_emit_state(v_row.room_id,v_row.state_version);
  return pg_catalog.jsonb_build_object('room_id',v_row.room_id,'room_code',v_code,'state',private.battle_state(v_row.room_id,v_uid));
end;
$function$;

create or replace function public.battle_join_room(p_room_code text)
returns jsonb language plpgsql security definer set search_path = ''
as $function$
declare v_uid uuid:=auth.uid(); v_hash bytea; r private.battle_rooms%rowtype; n timestamptz:=pg_catalog.clock_timestamp(); normalized_code text;
begin
  if v_uid is null then raise exception 'Authentication required'; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_uid::text,0));
  delete from private.battle_join_attempts where user_id=v_uid and attempted_at<n-interval '1 minute';
  if (select pg_catalog.count(*) from private.battle_join_attempts where user_id=v_uid and attempted_at>n-interval '1 minute')>=5 then
    return pg_catalog.jsonb_build_object('error','rate_limited');
  end if;
  normalized_code:=pg_catalog.upper(pg_catalog.btrim(p_room_code));
  if normalized_code is null or normalized_code !~ '^([A-HJ-NP-Z2-9]{6}|[A-HJ-NP-Z2-9]{12})$' then
    insert into private.battle_join_attempts(user_id,attempted_at) values(v_uid,n);
    return pg_catalog.jsonb_build_object('error','invalid_code');
  end if;
  v_hash:=extensions.digest(pg_catalog.convert_to(normalized_code,'UTF8'),'sha256');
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

