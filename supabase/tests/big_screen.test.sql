begin;
select plan(11);

insert into auth.users (id) values
  ('00000000-0000-0000-0000-0000000000d0'), -- host
  ('00000000-0000-0000-0000-0000000000d1'); -- player

create function pg_temp.as_user(id text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', id, 'role', 'authenticated')::text, true);
$$;
create temp table t (code text, k text);
grant all on t to authenticated, anon;
set local role authenticated;

select pg_temp.as_user('00000000-0000-0000-0000-0000000000d0');
insert into t (code) select public.create_room();
update t set k = public.room_state(code)->>'screen_key';
select ok(length((select k from t)) = 32, 'the host gets the screen key');
select is(public.my_room(), (select code from t), 'my_room finds the host''s room from another device');
select public.start_game((select code from t), 100, 50, 0);
select public.next_question((select code from t), 0, '{"p":"Q","n":"secret note","o":[{"t":"right","ok":true},{"t":"w1"},{"t":"w2"},{"t":"w3"}]}');

select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1');
select public.join_room((select code from t), 'P');
select ok(public.room_state((select code from t))->>'screen_key' is null, 'a phone never gets the screen key');

-- the screen needs no login, only the key
reset role;
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
select ok(public.screen_state((select code from t), 'wrong') is null, 'a wrong key gets nothing');
select is((select string_agg(o->>'t', ',') from json_array_elements(public.screen_state((select code from t), (select k from t))->'question'->'o') o),
  'right,w1,w2,w3', 'the screen gets the options in order');
select ok(not (public.screen_state((select code from t), (select k from t))::jsonb->'question'->'o' @> '[{"ok":true}]'), 'but not which one is right');
select ok(public.screen_state((select code from t), (select k from t))->'question'->>'n' is null, 'nor the note');

-- an open question shows nothing before the reveal, everything after
reset role;
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d0');
select public.reveal((select code from t), 1);
select public.next_question((select code from t), 1, '{"p":"Q2","open":true,"o":[{"t":"the answer","ok":true}]}');
reset role;
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
select is(json_array_length(public.screen_state((select code from t), (select k from t))->'question'->'o'), 0, 'an open answer stays hidden');
reset role;
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d0');
select public.reveal((select code from t), 2);
reset role;
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
select is(public.screen_state((select code from t), (select k from t))->'question'->'o'->0->>'t', 'the answer', 'and shows at the reveal');
select throws_ok($$ select public.my_room() $$, '42501', null, 'my_room needs a signed-in user');
select throws_ok($$ select public.room_state((select code from t)) $$, '42501', null, 'room_state needs a signed-in user');

select * from finish();
rollback;
