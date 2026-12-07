begin;
select plan(28);

insert into auth.users (id) values
  ('00000000-0000-0000-0000-00000000000a'), -- host
  ('00000000-0000-0000-0000-00000000000b'), -- player A
  ('00000000-0000-0000-0000-00000000000c'); -- player B

create function pg_temp.as_user(id text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', id, 'role', 'authenticated')::text, true);
$$;
create temp table t (code text);
grant all on t to authenticated;
set local role authenticated;

-- host opens a room
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a');
insert into t select public.create_room();
select matches((select code from t), '^[A-Z0-9]{4}$', 'create_room returns a 4-character code');

-- two phones join
select pg_temp.as_user('00000000-0000-0000-0000-00000000000b');
select lives_ok($$ select public.join_room((select code from t), 'อาย') $$, 'player A joins');
select throws_ok($$ select public.join_room('ZZZZ', 'อาย') $$, 'P0002', 'room not found', 'joining a missing room fails');
select throws_ok($$ select public.start_game((select code from t), 100, 50, 2) $$, '42501', null, 'a player cannot start the game');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000c');
select lives_ok($$ select public.join_room((select code from t), 'บี') $$, 'player B joins');
select throws_ok($$ select * from public.players $$, '42501', null, 'tables are closed to clients');

-- host starts and shows question 1
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a');
select public.start_game((select code from t), 100, 50, 2);
select is(public.next_question((select code from t), 0,
  '{"p":"P1","ask":"A1","tag":"T","o":[{"t":"right","ok":true},{"t":"w1"},{"t":"w2"},{"t":"w3"}],"n":"note"}'),
  'open', 'question 1 opens');
select is(public.next_question((select code from t), 0, '{"p":"again"}'), 'open', 'a stale next does nothing');
select is((public.room_state((select code from t))->>'q_no')::int, 1, 'still on question 1');
select ok(public.room_state((select code from t))::jsonb->'question' ? 'o', 'the host sees the options');

-- phones see the prompt but never the options or the answer while it is open
select pg_temp.as_user('00000000-0000-0000-0000-00000000000b');
select is(public.room_state((select code from t))->'question'->>'p', 'P1', 'a phone sees the prompt');
select ok(not (public.room_state((select code from t))::jsonb->'question' ? 'o')
          and public.room_state((select code from t))->>'answer' is null, 'a phone gets no options or answer');

-- buzzer race: A first, B loses
select ok(public.buzz((select code from t), 1), 'A buzzes first');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000c');
select ok(not public.buzz((select code from t), 1), 'B buzzes second and loses');
select throws_ok($$ select public.judge((select code from t), 1, true) $$, '42501', null, 'a player cannot judge');

-- A is wrong: loses 50, is out, the question reopens
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a');
select ok(public.judge((select code from t), 1, false), 'host marks A wrong');
select is(public.room_state((select code from t))->>'phase', 'open', 'the question reopens');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000b');
select ok(not public.buzz((select code from t), 1), 'A is out for this question');

-- B buzzes and is right; a double click does not score twice
select pg_temp.as_user('00000000-0000-0000-0000-00000000000c');
select ok(public.buzz((select code from t), 1), 'B buzzes');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a');
select ok(public.judge((select code from t), 1, true), 'host marks B right');
select ok(not public.judge((select code from t), 1, true), 'a second click changes nothing');
select is((select json_object_agg(p->>'name', (p->>'score')::int)::text from json_array_elements(public.room_state((select code from t))->'players') p),
  '{ "บี" : 100, "อาย" : -50 }', 'scores: B +100, A -50');

-- after the reveal phones get the answer; the game ends after 2 questions
select pg_temp.as_user('00000000-0000-0000-0000-00000000000b');
select is(public.room_state((select code from t))->>'answer', 'right', 'phones get the answer at the reveal');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a');
select public.next_question((select code from t), 1, '{"p":"P2","o":[{"t":"x","ok":true}]}');
select is(public.next_question((select code from t), 2, '{"p":"P3"}'), 'end', 'the game ends after the chosen count');

-- only the host adjusts or resets; a reset keeps the listed players at 0 and drops the rest
select pg_temp.as_user('00000000-0000-0000-0000-00000000000b');
select throws_ok($$ select public.adjust_score((select code from t), '00000000-0000-0000-0000-00000000000b', 500) $$, '42501', null, 'a player cannot change scores');
select throws_ok($$ select public.reset_room((select code from t), '{}') $$, '42501', null, 'a player cannot reset the room');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a');
select public.reset_room((select code from t), '{00000000-0000-0000-0000-00000000000c}');
select is((public.room_state((select code from t))->'players')::jsonb,
  '[{"id":"00000000-0000-0000-0000-00000000000c","name":"บี","score":0,"team":null}]', 'reset keeps B at 0 and drops A');
select is(public.room_state((select code from t))->>'phase', 'lobby', 'reset goes back to the lobby');

select * from finish();
rollback;
