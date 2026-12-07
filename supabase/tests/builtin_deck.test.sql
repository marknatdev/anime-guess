begin;
select plan(7);

-- choice rule: exactly three distinct distractors, answer not among them
select ok(public.valid_choices('a', array['b','c','d']), 'three distinct distractors pass');
select ok(not public.valid_choices('a', array['a','c','d']), 'answer among distractors fails');
select ok(not public.valid_choices('a', array['b','b','d']), 'duplicate distractor fails');
select ok(not public.valid_choices('a', array['b','c']), 'two distractors fail');
select throws_ok(
  $$insert into public.trivia (series_key, question, answer, distractors, note, ord)
    values ('naruto', 'q', 'a', array['a','b','c'], 'n', 9999)$$,
  '23514', null, 'table check rejects a bad row');

-- the deck is readable by anonymous visitors only through solo_deck()
set local role anon;
select throws_ok('select * from public.trivia', '42501', null, 'anon cannot read tables directly');
select ok((public.solo_deck() -> 'TT' -> 'naruto' ->> 1) = 'Naruto', 'anon gets the deck from solo_deck()');

select * from finish();
rollback;
