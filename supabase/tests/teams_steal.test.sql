begin;
select plan(17);

insert into auth.users (id) values
  ('00000000-0000-0000-0000-0000000000c0'), -- host
  ('00000000-0000-0000-0000-0000000000c1'), -- A, red
  ('00000000-0000-0000-0000-0000000000c2'), -- B, red
  ('00000000-0000-0000-0000-0000000000c3'); -- C, blue

create function pg_temp.as_user(id text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', id, 'role', 'authenticated')::text, true);
$$;
create temp table t (code text);
create function pg_temp.st() returns json language sql as $$ select public.room_state((select code from t)) $$;
grant all on t to authenticated;
set local role authenticated;

select pg_temp.as_user('00000000-0000-0000-0000-0000000000c0');
insert into t select public.create_room();
select lives_ok($$ select public.room_settings((select code from t), 2, 'queue', '{ทีมเสือ,""}') $$, 'host sets 2 teams and queue steals');
select is(pg_temp.st()->'team_names'->>0 || ',' || (pg_temp.st()->'team_names'->>1), 'ทีมเสือ,ทีมน้ำเงิน', 'a blank name falls back to the preset');

select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1');
select throws_ok($$ select public.room_settings((select code from t), 3, 'open', null) $$, '42501', null, 'a player cannot change settings');
select throws_ok($$ select public.join_room((select code from t), 'A', 3) $$, '22023', null, 'there is no team 3');
select public.join_room((select code from t), 'A', 1);
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c2');
select public.join_room((select code from t), 'B', 1);
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c3');
select public.join_room((select code from t), 'C', 2);
select public.join_room((select code from t), 'C again');
select is((select (p->>'team')::int from json_array_elements(pg_temp.st()->'players') p where p->>'name' = 'C again'), 2, 'rejoining without a team keeps the team');

select pg_temp.as_user('00000000-0000-0000-0000-0000000000c0');
select public.start_game((select code from t), 100, 50, 0);
select public.next_question((select code from t), 0, '{"p":"Q","o":[{"t":"x","ok":true}]}');

-- A buzzes first; B and C line up behind
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1');
select ok(public.buzz((select code from t), 1), 'A buzzes first');
select ok(not public.buzz((select code from t), 1), 'the answerer cannot queue behind themself');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c2');
select ok(public.buzz((select code from t), 1), 'B joins the queue');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c3');
select ok(public.buzz((select code from t), 1), 'C joins the queue');
select is(json_array_length(pg_temp.st()->'queue'), 2, 'two in the queue');

-- A is wrong: team 1 is out, so B is skipped and C answers
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c0');
select public.judge((select code from t), 1, false);
select is(pg_temp.st()->>'buzzer', '00000000-0000-0000-0000-0000000000c3', 'the queue skips the wrong team and C answers');
select is(pg_temp.st()->>'phase', 'locked', 'still locked for C');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c2');
select ok(not public.buzz((select code from t), 1), 'B''s team is out');

-- C is wrong too: nobody is left, so the host reveals
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c0');
select public.judge((select code from t), 1, false);
select is(pg_temp.st()->>'phase', 'reveal', 'every team out: reveal');

-- the host moves A to team 2 between questions; dropping to solo is allowed
select throws_ok($$ select public.move_player((select code from t), '00000000-0000-0000-0000-0000000000c1', 3) $$, '22023', null, 'no team 3 to move to');
select public.move_player((select code from t), '00000000-0000-0000-0000-0000000000c1', 2);
select is((select json_agg(p->>'name' order by p->>'name')::text from json_array_elements(pg_temp.st()->'players') p where (p->>'team')::int = 2),
  '["A", "C again"]', 'A moved to team 2');
select public.next_question((select code from t), 1, '{"p":"Q2","o":[{"t":"x","ok":true}]}');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c2');
select ok(public.buzz((select code from t), 2), 'a new question lets everyone buzz again');

select * from finish();
rollback;
