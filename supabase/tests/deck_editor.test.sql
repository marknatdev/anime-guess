begin;
select plan(14);

insert into auth.users (id, email, email_confirmed_at, is_anonymous) values
  ('00000000-0000-0000-0000-0000000000b1', 'admin@example.com', now(), false),
  ('00000000-0000-0000-0000-0000000000b2', 'host@example.com', now(), false);
insert into public.allowed_emails (email, is_admin) values ('admin@example.com', true), ('host@example.com', false);

create function pg_temp.as_user(id text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', id, 'role', 'authenticated')::text, true);
$$;
set local role authenticated;

-- hosts cannot edit the built-in deck
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b2');
select throws_ok($$ select public.admin_deck() $$, '42501', 'admins only', 'a host cannot read the editor deck');
select throws_ok($$ select public.deck_save('series', '{"key":"zz_x","th":"x","en":"x"}') $$, '42501', 'admins only', 'a host cannot save');
select throws_ok($$ select public.deck_delete('trivia', '1') $$, '42501', 'admins only', 'a host cannot delete');
select throws_ok($$ select * from public.deck_changes $$, '42501', null, 'the change log is closed to clients');

-- an admin adds a series and a question; the solo deck shows them
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1');
select throws_ok($$ select public.deck_save('series', '{"key":"Bad Key","th":"x","en":"x"}') $$, '22023', null, 'series keys are checked');
select lives_ok($$ select public.deck_save('series', '{"key":"zz_test","th":" ทดสอบ ","en":"Test","emoji":"🧪"}') $$, 'admin adds a series');
select lives_ok($$ select public.deck_save('series_questions', '{"series_key":"zz_test","question":"Q?","answer":"A","distractors":["B","C","D"]}') $$, 'admin adds a question');
select is(public.solo_deck()->'TT'->'zz_test'->>0, 'ทดสอบ', 'the solo deck has the new series, trimmed');
select is(public.solo_deck()->'A'->'zz_test'->0->>0, 'Q?', 'and its question');
select throws_ok($$ select public.deck_save('series_questions', '{"series_key":"zz_test","question":"Q2","answer":"A","distractors":["A","C","D"]}') $$,
  '23514', null, 'table checks still refuse bad distractors');
select throws_ok($$ select public.deck_save('quotes', '{"series_key":"zz_test","body":"  ","speaker":"x"}') $$, '22023', null, 'empty text is refused');

-- edits are logged with who and the old row
select public.deck_save('series_questions', jsonb_build_object('id',
  (select (q->>'id')::bigint from json_array_elements(public.admin_deck()->'series_questions') q where q->>'series_key' = 'zz_test'),
  'series_key', 'zz_test', 'question', 'Q edited', 'answer', 'A', 'distractors', '["B","C","D"]'::jsonb, 'spoiler', true));
reset role;
select is((select old_row->>'question' || ' > ' || (new_row->>'question') || ' by ' || actor from public.deck_changes where op = 'update' order by id desc limit 1),
  'Q? > Q edited by 00000000-0000-0000-0000-0000000000b1', 'the log keeps the actor and the old value');
set local role authenticated;

-- a series with content cannot go; once empty it can
select throws_ok($$ select public.deck_delete('series', 'zz_test') $$, '23503', null, 'a series with content cannot be deleted');
select public.deck_delete('series_questions', (select q->>'id' from json_array_elements(public.admin_deck()->'series_questions') q where q->>'series_key' = 'zz_test'));
select public.deck_delete('series', 'zz_test');
select ok(public.solo_deck()->'TT'->'zz_test' is null, 'an empty series is deleted');

select * from finish();
rollback;
