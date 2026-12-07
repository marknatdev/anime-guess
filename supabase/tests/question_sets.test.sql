begin;
select plan(19);

insert into auth.users (id, email, email_confirmed_at, is_anonymous) values
  ('00000000-0000-0000-0000-0000000000a1', 'Admin@Example.com', now(), false),  -- admin
  ('00000000-0000-0000-0000-0000000000a2', 'host@example.com', now(), false),   -- allowlisted host
  ('00000000-0000-0000-0000-0000000000a3', 'other@example.com', now(), false),  -- not allowlisted
  ('00000000-0000-0000-0000-0000000000a4', 'sneaky@example.com', null, false),  -- allowlisted email, never confirmed
  ('00000000-0000-0000-0000-0000000000a5', null, null, true);                   -- anonymous
insert into public.allowed_emails (email, is_admin) values
  ('admin@example.com', true), ('host@example.com', false), ('sneaky@example.com', false);

create function pg_temp.as_user(id text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', id, 'role', 'authenticated')::text, true);
$$;
create temp table t (id uuid);
grant all on t to authenticated;
set local role authenticated;

-- who may do what
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
select is(public.me()::jsonb, '{"email":"Admin@Example.com","allowed":true,"admin":true}', 'admin is recognised, email case ignored');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a4');
select is((public.me()->>'allowed')::boolean, false, 'an unconfirmed email is not allowed');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a5');
select throws_ok($$ select public.list_sets() $$, '42501', 'not on the allowlist', 'an anonymous user has no sets');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3');
select throws_ok($$ select public.save_set(null, 'x', '[]') $$, '42501', 'not on the allowlist', 'a stranger cannot create sets');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a2');
select throws_ok($$ select public.list_allowed() $$, '42501', 'admins only', 'a host cannot see the allowlist');
select throws_ok($$ select * from public.question_sets $$, '42501', null, 'tables are closed to clients');

-- a host saves a set with both kinds of question
insert into t select public.save_set(null, ' Show 1 ', '[
  {"kind":"mc","prompt":"Q1","answer":"A","distractors":["B","C","D"],"note":""},
  {"kind":"open","prompt":"Q2","answer":"Luffy","note":"captain"}]');
select is(public.get_set((select id from t))::jsonb, jsonb_build_object('id', (select id from t), 'title', 'Show 1', 'questions',
  '[{"kind":"mc","prompt":"Q1","answer":"A","distractors":["B","C","D"],"note":null,"image":null,"audio":null,"start":null,"plain":false},
    {"kind":"open","prompt":"Q2","answer":"Luffy","distractors":null,"note":"captain","image":null,"audio":null,"start":null,"plain":false}]'::jsonb), 'the set reads back as saved');
select is((public.list_sets()->0->>'count')::int, 2, 'list_sets counts the questions');
select throws_ok($$ select public.save_set((select id from t), 'x', '[{"kind":"mc","prompt":"Q","answer":"A","distractors":["A","B","C"]}]') $$,
  '23514', null, 'a distractor equal to the answer is refused');
select throws_ok($$ select public.save_set((select id from t), 'x', '[{"kind":"mc","prompt":"Q","answer":"A","distractors":["B","C"]}]') $$,
  '23514', null, 'a multiple-choice question needs three distractors');
select is((public.get_set((select id from t))->>'title'), 'Show 1', 'a failed save leaves the set as it was');
select lives_ok($$ select public.save_set((select id from t), 'Show 1b', '[{"kind":"open","prompt":"Only","answer":"X"}]') $$, 'saving again replaces the questions');
select is(json_array_length(public.get_set((select id from t))->'questions'), 1, 'one question left');

-- sets are private to their owner
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
select throws_ok($$ select public.get_set((select id from t)) $$, 'P0002', 'set not found', 'even an admin cannot read another host''s set');
select throws_ok($$ select public.save_set((select id from t), 'mine now', '[]') $$, 'P0002', 'set not found', 'nor overwrite it');

-- admins manage the allowlist but cannot lock themselves out
select lives_ok($$ select public.allow_email(' New@Example.com ', false) $$, 'admin adds an email');
select is(public.list_allowed()::jsonb @> '[{"email":"new@example.com","admin":false}]', true, 'stored in lower case');
select throws_ok($$ select public.disallow_email('admin@example.com') $$, '22023', null, 'admin cannot remove themself');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
select public.disallow_email('host@example.com');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a2');
select throws_ok($$ select public.list_sets() $$, '42501', null, 'a removed host loses access');

select * from finish();
rollback;
