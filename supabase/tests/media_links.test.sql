begin;
select plan(11);

insert into auth.users (id, email, email_confirmed_at, is_anonymous) values
  ('00000000-0000-0000-0000-0000000000e0', 'media-host@example.com', now(), false),
  ('00000000-0000-0000-0000-0000000000e1', null, null, true); -- a player
insert into public.allowed_emails (email) values ('media-host@example.com');

create function pg_temp.as_user(id text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', id, 'role', 'authenticated')::text, true);
$$;
create temp table t (id uuid, code text, k text);
grant all on t to authenticated, anon;
insert into t default values;
set local role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e0');

-- links survive a save and a load
update t set id = public.save_set(null, 'Media', '[
  {"kind":"open","prompt":"Which show?","answer":"A","image":" https://img.example/a.png ","plain":true},
  {"kind":"open","prompt":"Which song?","answer":"B","audio":"https://youtu.be/abcdefghijk","start":"83"},
  {"kind":"open","prompt":"Plain","answer":"C","image":"","audio":"","start":"5"}]');
select is((public.get_set((select id from t))->'questions'->0)::jsonb - 'distractors' - 'note',
  '{"kind":"open","prompt":"Which show?","answer":"A","image":"https://img.example/a.png","audio":null,"start":null,"plain":true}',
  'a picture link is trimmed and kept with its plain switch');
select is((public.get_set((select id from t))->'questions'->1->>'start')::int, 83, 'the music start time is kept');
select is((public.get_set((select id from t))->'questions'->2)::jsonb->'image', 'null'::jsonb, 'blank links are stored as none');
select is((public.get_set((select id from t))->'questions'->2)::jsonb->'start', 'null'::jsonb, 'no start time without music');

-- only https links
select throws_ok($$ select public.save_set(null, 'x', '[{"kind":"open","prompt":"p","answer":"a","image":"javascript:alert(1)"}]') $$,
  '23514', null, 'a javascript: link is refused');
select throws_ok($$ select public.save_set(null, 'x', '[{"kind":"open","prompt":"p","answer":"a","audio":"http://x.example/a.mp3"}]') $$,
  '23514', null, 'a plain http link is refused');

-- the screen gets the links, phones do not; only the host replays
insert into t (code) select public.create_room();
update t set k = public.room_state(code)->>'screen_key' where code is not null;
select public.start_game((select code from t where code is not null), 100, 0, 0);
select public.next_question((select code from t where code is not null), 0,
  '{"p":"Which song?","n":"note","open":true,"au":"https://youtu.be/abcdefghijk","at":83,"img":"https://img.example/a.png","o":[{"t":"B","ok":true}]}');
select public.replay_media((select code from t where code is not null), 1);
select public.replay_media((select code from t where code is not null), 0); -- stale: nothing
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1');
select public.join_room((select code from t where code is not null), 'P');
select ok(not (public.room_state((select code from t where code is not null))::jsonb->'question' ?| array['au', 'img', 'at']),
  'a phone never gets the links');
select throws_ok($$ select public.replay_media((select code from t where code is not null), 1) $$, '42501', null, 'a player cannot replay');

reset role;
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
select is(public.screen_state((select code from t where code is not null), (select k from t where code is not null))::jsonb->'question'->>'au',
  'https://youtu.be/abcdefghijk', 'the screen gets the music link');
select ok(public.screen_state((select code from t where code is not null), (select k from t where code is not null))->'question'->>'n' is null,
  'but not the note');
select is((public.screen_state((select code from t where code is not null), (select k from t where code is not null))->>'media_seq')::int,
  1, 'one replay counted, the stale one ignored');

select * from finish();
rollback;
