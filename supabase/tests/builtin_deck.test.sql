begin;
select plan(12);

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

-- universes never mix, and the old call without an argument stays anime only
select ok(public.solo_deck() -> 'TT' -> 'ironman' is null and public.solo_deck()::text not like '%Iron Man%', 'solo_deck() has no films');
select ok(public.solo_deck('marvel') -> 'TT' -> 'naruto' is null, 'the Marvel deck has no anime');
select is(public.solo_deck('marvel') -> 'TT' -> 'ironman' ->> 1, 'Iron Man', 'the Marvel deck has films');
select is(public.solo_deck('marvel') ->> 'TRK', '[]', 'trivia rows follow their series');
select is(public.solo_deck('nope') ->> 'TT', '{}', 'an unknown universe is empty');

select * from finish();
rollback;
