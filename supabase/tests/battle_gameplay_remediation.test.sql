-- Runtime regressions for the seven-function remediation. All fixtures roll back.
begin;
select no_plan();

insert into auth.users(id,email) values
 ('7b020000-0000-4000-8000-000000000001','p2b2-a@local.test'),
 ('7b020000-0000-4000-8000-000000000002','p2b2-b@local.test'),
 ('7b020000-0000-4000-8000-000000000003','p2b2-outsider@local.test');

create function pg_temp.room(phase text) returns uuid language plpgsql as $$
declare rid uuid:=gen_random_uuid(); bank text;
begin
 select active_bank_version into bank from private.battle_question_bank_control where singleton;
 insert into private.battle_rooms(room_id,host_user_id,bank_version,language,question_count,status,
   current_question_no,current_rps_round,deadline_at)
 values(rid,'7b020000-0000-4000-8000-000000000001',bank,'en',5,phase,
   case when phase like 'question_%' then 2 end,1,clock_timestamp()+interval '5 minutes');
 insert into private.battle_participants(room_id,slot,user_id) values
 (rid,1,'7b020000-0000-4000-8000-000000000001'),(rid,2,'7b020000-0000-4000-8000-000000000002');
 if phase like 'question_%' then
   insert into private.battle_match_questions(room_id,question_no,bank_version,question_id,opened_at,deadline_at,revealed_at)
   select rid,n::smallint,bank,q.question_id,clock_timestamp()-interval '1 second',
     clock_timestamp()+interval '5 minutes',case when n=1 then clock_timestamp() end
   from (select question_id from private.battle_questions where bank_version=bank order by question_id limit 1) q
   cross join generate_series(1,2) n;
   insert into private.battle_answers(room_id,question_no,user_id,selected_option,is_correct)
   select rid,mq.question_no,'7b020000-0000-4000-8000-000000000001',q.answer_index,false
   from private.battle_match_questions mq join private.battle_questions q using(bank_version,question_id)
   where mq.room_id=rid;
 end if;
 return rid;
end $$;

create temp table rooms(label text primary key,id uuid);
insert into rooms values ('score',pg_temp.room('question_open')),('random',pg_temp.room('book_selection')),
 ('resume',pg_temp.room('rps_reveal')),('forfeit1',pg_temp.room('book_selection')),
 ('forfeit2',pg_temp.room('book_selection')),('stale1',pg_temp.room('book_selection')),
 ('stale2',pg_temp.room('book_selection')),('book',pg_temp.room('book_selection'));

select set_config('request.jwt.claims','{"sub":"7b020000-0000-4000-8000-000000000001","role":"authenticated"}',true);

-- B1: current-answer correctness must not affect public totals before reveal.
select is((private.battle_state((select id from rooms where label='score'),auth.uid())#>>'{scores,player1}')::int,1,
 'score disclosure: only the previously revealed correct answer counts');
select is(private.battle_state((select id from rooms where label='score'),auth.uid())#>'{question,is_correct}','null'::jsonb,
 'current correctness stays hidden');

-- B2: deliberately use the typed private finalizer to isolate scoring from B5.
select private.battle_finish((select id from rooms where label='score'),'forfeit_player_1',2::smallint);
select is((select player_1_correct::int from private.battle_match_results where room_id=(select id from rooms where label='score')),1,
 'terminal scoring: exclude accepted but unrevealed current answers');
select is((select correct_answers::int from private.battle_match_awards where room_id=(select id from rooms where label='score') and slot=1),1,
 'terminal awards use the same revealed-only total');
select is((select correct_answers::int from private.battle_stats where user_id=auth.uid()),1,
 'terminal statistics use the same revealed-only total');
select is(private.battle_state((select id from rooms where label='score'),auth.uid())#>'{question,revealed}','false'::jsonb,
 'early terminal state does not reveal the unfinished question');
select is(private.battle_state((select id from rooms where label='score'),auth.uid())#>'{question,correct_option}','null'::jsonb,
 'early terminal state keeps the answer key hidden');
select is(private.battle_state((select id from rooms where label='score'),auth.uid())#>'{question,explanation}','null'::jsonb,
 'early terminal state keeps the explanation hidden');
select is(private.battle_state((select id from rooms where label='score'),auth.uid())#>'{question,is_correct}','null'::jsonb,
 'early terminal state keeps current correctness hidden');
select ok((select revealed_at is null from private.battle_match_questions where room_id=(select id from rooms where label='score') and question_no=2),
 'early finalization does not fabricate a reveal timestamp');
select is((select winner_slot::int from private.battle_match_results where room_id=(select id from rooms where label='score')),2,
 'forfeit winner remains the opposite slot despite a lower revealed score');
select private.battle_finish((select id from rooms where label='score'),'forfeit_player_1',2::smallint);
select is((select correct_answers::int from private.battle_stats where user_id=auth.uid()),1,
 'repeated finish does not award twice');
update private.battle_match_results set player_1_correct=4,player_2_correct=3
 where room_id=(select id from rooms where label='score');
delete from private.battle_match_questions where room_id=(select id from rooms where label='score');
select is((private.battle_state((select id from rooms where label='score'),auth.uid())#>>'{scores,player1}')::int,4,
 'historical terminal totals survive pruned question/answer details');
select is(private.battle_state((select id from rooms where label='score'),auth.uid())->'question','null'::jsonb,
 'pruned current question is null');

-- B3: Random is private until the RPS reveal phase.
update private.battle_participants set selected_random=true
 where room_id=(select id from rooms where label='random') and slot=2;
select is(private.battle_state((select id from rooms where label='random'),auth.uid())->'opponent_random','null'::jsonb,
 'Random disclosure: opponent Random stays hidden during selection');
update private.battle_rooms set status='rps_reveal' where room_id=(select id from rooms where label='random');
select is(private.battle_state((select id from rooms where label='random'),auth.uid())->'opponent_random','true'::jsonb,
 'opponent Random is available during authorized reveal');

-- B4: make reveal the newest active room so lookup has a deterministic answer.
update private.battle_rooms set updated_at=clock_timestamp()+interval '1 minute'
 where room_id=(select id from rooms where label='resume');
select is(public.battle_resume_room()->>'room_id',(select id::text from rooms where label='resume'),
 'resume: the current RPS reveal room is found');
select set_config('request.jwt.claims','{"sub":"7b020000-0000-4000-8000-000000000002","role":"authenticated"}',true);
select is(public.battle_resume_room()->>'room_id',(select id::text from rooms where label='resume'),
 'resume: slot two also finds the RPS reveal room');

-- B5: exercise each previously untyped winner expression.
select set_config('request.jwt.claims','{"sub":"7b020000-0000-4000-8000-000000000001","role":"authenticated"}',true);
select lives_ok($$select public.battle_forfeit((select id from rooms where label='forfeit1'))$$,
 'winner type: slot one can surrender');
select set_config('request.jwt.claims','{"sub":"7b020000-0000-4000-8000-000000000002","role":"authenticated"}',true);
select lives_ok($$select public.battle_forfeit((select id from rooms where label='forfeit2'))$$,
 'winner type: slot two can surrender');
update private.battle_participants set server_last_seen_at=clock_timestamp()-interval '1 minute'
 where (room_id=(select id from rooms where label='stale1') and slot=1)
    or (room_id=(select id from rooms where label='stale2') and slot=2);
select lives_ok($$select private.battle_advance_room((select id from rooms where label='stale1'))$$,
 'winner type: slot one disconnect resolves');
select lives_ok($$select private.battle_advance_room((select id from rooms where label='stale2'))$$,
 'winner type: slot two disconnect resolves');
select is((select winner_slot::int from private.battle_match_results where room_id=(select id from rooms where label='stale1')),2,
 'slot two wins when only slot one is stale');
select is((select winner_slot::int from private.battle_match_results where room_id=(select id from rooms where label='stale2')),1,
 'slot one wins when only slot two is stale');

-- B7: first confirmation wins, including an acknowledgement retry after advancement.
select set_config('request.jwt.claims','{"sub":"7b020000-0000-4000-8000-000000000001","role":"authenticated"}',true);
select public.battle_choose_book((select id from rooms where label='book'),null,true);
select lives_ok($$select public.battle_choose_book((select id from rooms where label='book'),null,true)$$,
 'same Random confirmation is safe');
select throws_ok($$select public.battle_choose_book((select id from rooms where label='book'),
 (select book_id from private.battle_book_eligibility where language='en' and available_question_count>=5 order by book_id limit 1),false)$$,
 'P0001','Book selection is already confirmed', 'book confirmation: different second choice is rejected');
select ok((select selected_random from private.battle_participants where room_id=(select id from rooms where label='book') and slot=1),
 'book confirmation: accepted Random choice cannot be overwritten');
select set_config('request.jwt.claims','{"sub":"7b020000-0000-4000-8000-000000000002","role":"authenticated"}',true);
select public.battle_choose_book((select id from rooms where label='book'),null,true);
select lives_ok($$select public.battle_choose_book((select id from rooms where label='book'),null,true)$$,
 'same confirmation retry is safe after both confirmations advance the phase');

select throws_ok($$select private.battle_state((select id from rooms where label='book'),'7b020000-0000-4000-8000-000000000003')$$,
 'P0001','Not a Battle participant','outsider cannot read state');
select ok(not has_function_privilege('authenticated','private.battle_state(uuid,uuid)','execute'), 'state helper stays private');
select ok(not has_function_privilege('authenticated','private.battle_finish(uuid,text,smallint,boolean)','execute'), 'finish helper stays private');
select ok(has_function_privilege('authenticated','public.battle_create_room(text,smallint,uuid)','execute'), 'actual create RPC remains available to authenticated clients');
select * from finish();
rollback;
