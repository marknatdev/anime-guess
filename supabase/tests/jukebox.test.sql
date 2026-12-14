begin;
select plan(41);

insert into auth.users (id) values
  ('00000000-0000-0000-0000-0000000000e0'), -- owner
  ('00000000-0000-0000-0000-0000000000e1'), -- guest A
  ('00000000-0000-0000-0000-0000000000e2'), -- guest B
  ('00000000-0000-0000-0000-0000000000e3'); -- stranger

create function pg_temp.as_user(id text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', id, 'role', 'authenticated')::text, true);
$$;
create temp table t (code text, k text, h text);
grant all on t to authenticated, anon;
set local role authenticated;

-- owner opens
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e0');
insert into t (code) select public.jukebox_open();
select ok((select code from t) ~ '^[A-Z0-9]{5}$', 'a jukebox code has 5 letters');
update t set k = public.jukebox_state(code)->>'screen_key', h = public.jukebox_state(code)->>'host_key';
select ok(length((select k from t)) = 32, 'the owner gets the screen key');

-- guests
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
select throws_ok($$select public.jukebox_add((select code from t), 'aaaaaaaaaaa', 'Song A1', false)$$, '42501', 'join first', 'adding needs a name first');
select public.jukebox_join((select code from t), 'Ann');
select ok(public.jukebox_state((select code from t))->>'screen_key' is null, 'a guest never gets the screen key');
select is(public.jukebox_add((select code from t), 'aaaaaaaaaaa', 'Song A1', false), 'queued', 'a song is queued');
select is(public.jukebox_state((select code from t))->'playing'->>'title', 'Song A1', 'with nothing playing it starts at once');
select is(public.jukebox_add((select code from t), 'aaaaaaaaaa2', 'Song A2', false), 'queued', 'second song');
select is(public.jukebox_add((select code from t), 'aaaaaaaaaa3', 'Song A3', false), 'queued', 'the playing song does not count toward the limit');
select is(public.jukebox_add((select code from t), 'aaaaaaaaaa4', 'Song A4', false), 'limit', 'two waiting songs is the limit');

select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
select public.jukebox_join((select code from t), 'Ben');
select is(public.jukebox_add((select code from t), 'aaaaaaaaaa2', 'Song A2 again', false), 'duplicate', 'a song already waiting warns');
select is(public.jukebox_add((select code from t), 'aaaaaaaaaaa', 'Song A1 again', false), 'duplicate', 'so does the one playing');
select is(public.jukebox_add((select code from t), 'aaaaaaaaaa2', 'Song A2 again', true), 'queued', 'confirming adds it anyway');
select is((select string_agg(e->>'title', ',') from json_array_elements(public.jukebox_state((select code from t))->'queue') e),
  'Song A2,Song A3,Song A2 again', 'the queue is in request order with who asked');
select throws_ok($$select public.jukebox_skip((select code from t), null)$$, '42501', 'only the owner can do this', 'a guest cannot skip');

-- guests remove only their own waiting songs
select public.jukebox_remove((select code from t), (select (e->>'id')::uuid from json_array_elements(public.jukebox_state((select code from t))->'queue') e where e->>'title' = 'Song A3'));
select is(json_array_length(public.jukebox_state((select code from t))->'queue'), 3, 'someone else''s song stays');
select public.jukebox_remove((select code from t), (select (e->>'id')::uuid from json_array_elements(public.jukebox_state((select code from t))->'queue') e where e->>'title' = 'Song A2 again'));
select is(json_array_length(public.jukebox_state((select code from t))->'queue'), 2, 'my own song goes');

-- the screen ends songs; a stale id does nothing
reset role;
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
select ok(public.jukebox_screen((select code from t), 'wrong') is null, 'a wrong key gets nothing');
create temp table p as select (public.jukebox_screen(code, k)->'playing'->>'id')::uuid id from t;
select ok(public.jukebox_ended((select code from t), (select k from t), (select id from p)), 'the screen ends the song');
select ok(not public.jukebox_ended((select code from t), (select k from t), (select id from p)), 'ending it again does nothing');
select is(public.jukebox_screen((select code from t), (select k from t))->'playing'->>'title', 'Song A2', 'the next song plays');
select ok(not (public.jukebox_screen((select code from t), (select k from t))::jsonb->'playing' ? 'user'), 'the screen gets no user ids');

-- owner: move, approval, pause
reset role;
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e0');
select public.jukebox_settings((select code from t), true, 2);
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
select is(public.jukebox_add((select code from t), 'bbbbbbbbbb1', 'Song B1', false), 'pending', 'with approval on a song waits');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
select is((select string_agg(e->>'title', ',') from json_array_elements(public.jukebox_state((select code from t))->'queue') e),
  'Song A3', 'other guests do not see pending songs');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e0');
select is((select string_agg(e->>'title' || ':' || (e->>'status'), ',') from json_array_elements(public.jukebox_state((select code from t))->'queue') e),
  'Song A3:queued,Song B1:pending', 'the owner sees them in request order');
select public.jukebox_move((select code from t), (select (e->>'id')::uuid from json_array_elements(public.jukebox_state((select code from t))->'queue') e where e->>'title' = 'Song B1'), 0);
select is((select string_agg(e->>'title', ',') from json_array_elements(public.jukebox_state((select code from t))->'queue') e),
  'Song B1,Song A3', 'play next moves a song to the front');
select public.jukebox_approve((select code from t), (select (e->>'id')::uuid from json_array_elements(public.jukebox_state((select code from t))->'queue') e where e->>'title' = 'Song B1'), true);
select is((select string_agg(e->>'status', ',') from json_array_elements(public.jukebox_state((select code from t))->'queue') e),
  'queued,queued', 'approving queues it in place');
select ok(public.jukebox_skip((select code from t), (public.jukebox_state((select code from t))->'playing'->>'id')::uuid), 'the owner skips');
select is(public.jukebox_state((select code from t))->'playing'->>'title', 'Song B1', 'the moved song plays next');
select public.jukebox_pause((select code from t), true);
select ok((public.jukebox_state((select code from t))->>'paused')::boolean, 'pause is kept on the jukebox');
select public.jukebox_volume((select code from t), 30, true);
select is((select jsonb_build_object('v', s->'volume', 'm', s->'muted') from (select public.jukebox_screen((select code from t), (select k from t))::jsonb s) x),
  '{"v": 30, "m": true}', 'the screen gets volume and mute');
select public.jukebox_volume((select code from t), 150, false);
select is((public.jukebox_state((select code from t))->>'volume')::int, 100, 'volume stays within 0-100');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');
select throws_ok($$select public.jukebox_volume((select code from t), 0, true)$$, '42501', 'only the owner can do this', 'a guest cannot change the volume');

-- search gate
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3');
select throws_ok($$select public.search_gate((select code from t), 'yoasobi')$$, '42501', 'join first', 'only people in the jukebox search');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
select is(public.search_gate((select code from t), '  YOASOBI  idol ')::jsonb, '{"go": true, "q": "yoasobi idol"}', 'a new search may go to YouTube');
reset role;
select public.search_store('yoasobi idol', '[{"video":"ccccccccccc","title":"Idol"}]');
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
select is(public.search_gate((select code from t), 'Yoasobi Idol')->'results'->0->>'title', 'Idol', 'the same search comes from the cache');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
select public.search_gate((select code from t), 'q' || n) from generate_series(1, 9) n;
select throws_ok($$select public.search_gate((select code from t), 'one more')$$, 'P0001', 'search limit', '10 searches an hour per person');

-- a second device of the owner's joins as a host through the QR's key
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2');
select ok(not public.jukebox_claim((select code from t), 'wrong'), 'a wrong host key does nothing');
select ok(not (public.jukebox_state((select code from t))->>'is_owner')::boolean, 'so it is not a host');
select ok(public.jukebox_claim((select code from t), (select h from t)), 'the host key adds a host');
select is(public.jukebox_state((select code from t))->>'screen_key', (select k from t), 'a host gets the screen link');
select public.jukebox_pause((select code from t), false);
select ok(not (public.jukebox_state((select code from t))->>'paused')::boolean, 'a host controls the queue');

select * from finish();
rollback;
