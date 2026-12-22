-- Universes (CONTEXT: Universe): the built-in deck is split into anime and Marvel films, and one game never mixes them.
-- solo_deck() with no argument stays anime only, so pages cached before this change never see a film.

alter table public.series add column universe text not null default 'anime' check (universe in ('anime', 'marvel'));

-- Dropped, not overloaded: a second solo_deck with a default argument would make solo_deck() ambiguous.
drop function public.solo_deck();
create function public.solo_deck(p_universe text default 'anime') returns json
language sql stable security definer set search_path = '' as $$
  with s as (select * from public.series where universe = p_universe)
  select json_build_object(
    'TT', (select coalesce(json_object_agg(key, json_build_array(th, en) order by ord), '{}') from s),
    'S',  (select coalesce(json_agg(json_build_array(x.series_key, x.body, x.level) order by x.ord), '[]')
             from public.synopses x join s on s.key = x.series_key),
    'C',  (select coalesce(json_agg(json_build_array(x.name, x.series_key, x.level) order by x.ord), '[]')
             from public.characters x join s on s.key = x.series_key),
    'Q',  (select coalesce(json_agg(json_build_array(x.body, x.series_key, x.speaker, x.level) order by x.ord), '[]')
             from public.quotes x join s on s.key = x.series_key),
    'TR', (select coalesce(json_agg(json_build_array(x.question, x.answer, x.distractors, x.note, x.level) order by x.ord), '[]')
             from public.trivia x join s on s.key = x.series_key),
    'TRK',(select coalesce(json_agg(x.series_key order by x.ord), '[]') from public.trivia x join s on s.key = x.series_key),
    'A',  (select coalesce(json_object_agg(series_key, rows order by first_ord), '{}') from (
             select x.series_key, min(x.ord) as first_ord,
                    json_agg(json_build_array(x.question, x.answer, x.distractors, x.spoiler, x.level) order by x.ord) as rows
             from public.series_questions x join s on s.key = x.series_key group by x.series_key) a),
    'EM', (select coalesce(json_object_agg(key, emoji order by ord), '{}') from s where emoji is not null),
    'EL', (select coalesce(json_object_agg(key, emoji_level order by ord), '{}') from s where emoji is not null)
  )
$$;
revoke all on function public.solo_deck(text) from public;
grant execute on function public.solo_deck(text) to anon, authenticated;

-- Same as before, plus the series' universe. When none is sent, a new series is anime and an existing one keeps its own.
create or replace function public.deck_save(p_kind text, p_row jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  rid bigint := (p_row ->> 'id')::bigint;
begin
  perform public._require_allowed(true);
  case p_kind
  when 'series' then
    if exists (select 1 from public.series where key = p_row ->> 'key') then
      update public.series set th = public._text(p_row, 'th'), en = public._text(p_row, 'en'),
             emoji = nullif(trim(p_row ->> 'emoji'), ''), emoji_level = public._level(p_row, 'emoji_level'),
             universe = coalesce(nullif(p_row ->> 'universe', ''), universe)
       where key = p_row ->> 'key';
    else
      if coalesce(p_row ->> 'key', '') !~ '^[a-z0-9_]{2,40}$' then
        raise exception 'key must be 2-40 of a-z, 0-9, _' using errcode = '22023';
      end if;
      insert into public.series (key, th, en, emoji, emoji_level, universe, ord)
      values (p_row ->> 'key', public._text(p_row, 'th'), public._text(p_row, 'en'), nullif(trim(p_row ->> 'emoji'), ''),
              public._level(p_row, 'emoji_level'), coalesce(nullif(p_row ->> 'universe', ''), 'anime'), (select coalesce(max(ord), 0) + 1 from public.series));
    end if;
    return;
  when 'synopses' then
    if rid is null then
      insert into public.synopses (series_key, body, level, ord)
      values (public._text(p_row, 'series_key'), public._text(p_row, 'body'), public._level(p_row),
              (select coalesce(max(ord), 0) + 1 from public.synopses));
    else
      update public.synopses set series_key = public._text(p_row, 'series_key'), body = public._text(p_row, 'body'),
             level = public._level(p_row) where id = rid;
    end if;
  when 'characters' then
    if rid is null then
      insert into public.characters (series_key, name, level, ord)
      values (public._text(p_row, 'series_key'), public._text(p_row, 'name'), public._level(p_row),
              (select coalesce(max(ord), 0) + 1 from public.characters));
    else
      update public.characters set series_key = public._text(p_row, 'series_key'), name = public._text(p_row, 'name'),
             level = public._level(p_row) where id = rid;
    end if;
  when 'quotes' then
    if rid is null then
      insert into public.quotes (series_key, body, speaker, level, ord)
      values (public._text(p_row, 'series_key'), public._text(p_row, 'body'), public._text(p_row, 'speaker'), public._level(p_row),
              (select coalesce(max(ord), 0) + 1 from public.quotes));
    else
      update public.quotes set series_key = public._text(p_row, 'series_key'), body = public._text(p_row, 'body'),
             speaker = public._text(p_row, 'speaker'), level = public._level(p_row) where id = rid;
    end if;
  when 'trivia' then
    if rid is null then
      insert into public.trivia (series_key, question, answer, distractors, note, level, ord)
      values (public._text(p_row, 'series_key'), public._text(p_row, 'question'), public._text(p_row, 'answer'),
              public._choices(p_row), coalesce(trim(p_row ->> 'note'), ''), public._level(p_row),
              (select coalesce(max(ord), 0) + 1 from public.trivia));
    else
      update public.trivia set series_key = public._text(p_row, 'series_key'), question = public._text(p_row, 'question'),
             answer = public._text(p_row, 'answer'), distractors = public._choices(p_row), note = coalesce(trim(p_row ->> 'note'), ''),
             level = public._level(p_row)
       where id = rid;
    end if;
  when 'series_questions' then
    if rid is null then
      insert into public.series_questions (series_key, question, answer, distractors, spoiler, level, ord)
      values (public._text(p_row, 'series_key'), public._text(p_row, 'question'), public._text(p_row, 'answer'),
              public._choices(p_row), coalesce((p_row ->> 'spoiler')::boolean, false), public._level(p_row),
              (select coalesce(max(ord), 0) + 1 from public.series_questions));
    else
      update public.series_questions set series_key = public._text(p_row, 'series_key'), question = public._text(p_row, 'question'),
             answer = public._text(p_row, 'answer'), distractors = public._choices(p_row),
             spoiler = coalesce((p_row ->> 'spoiler')::boolean, false), level = public._level(p_row)
       where id = rid;
    end if;
  else
    raise exception 'unknown kind %', p_kind using errcode = '22023';
  end case;
  if rid is not null and not found then
    raise exception 'row not found' using errcode = 'P0002';
  end if;
end $$;
