-- Admins edit the built-in deck on admin.html (docs/adr/0003, 0005).
-- Every change is logged; undo is by hand from the old row.

create table public.deck_changes (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  actor uuid,
  kind text not null,
  op text not null,
  old_row jsonb,
  new_row jsonb
);
alter table public.deck_changes enable row level security;
revoke all on public.deck_changes from anon, authenticated;

create function public._log_deck_change() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.deck_changes (actor, kind, op, old_row, new_row)
  values (auth.uid(), tg_table_name, lower(tg_op),
          case when tg_op <> 'INSERT' then to_jsonb(old) end,
          case when tg_op <> 'DELETE' then to_jsonb(new) end);
  return null;
end $$;

-- Created after the seed, so only edits are logged.
create trigger log_change after insert or update or delete on public.series for each row execute function public._log_deck_change();
create trigger log_change after insert or update or delete on public.synopses for each row execute function public._log_deck_change();
create trigger log_change after insert or update or delete on public.characters for each row execute function public._log_deck_change();
create trigger log_change after insert or update or delete on public.quotes for each row execute function public._log_deck_change();
create trigger log_change after insert or update or delete on public.trivia for each row execute function public._log_deck_change();
create trigger log_change after insert or update or delete on public.series_questions for each row execute function public._log_deck_change();

-- Every row with its id, for the editor. About 800 rows: the page filters them itself.
create function public.admin_deck() returns json
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._require_allowed(true);
  return json_build_object(
    'series', (select coalesce(json_agg(to_json(r) order by ord), '[]') from public.series r),
    'synopses', (select coalesce(json_agg(to_json(r) order by ord), '[]') from public.synopses r),
    'characters', (select coalesce(json_agg(to_json(r) order by ord), '[]') from public.characters r),
    'quotes', (select coalesce(json_agg(to_json(r) order by ord), '[]') from public.quotes r),
    'trivia', (select coalesce(json_agg(to_json(r) order by ord), '[]') from public.trivia r),
    'series_questions', (select coalesce(json_agg(to_json(r) order by ord), '[]') from public.series_questions r));
end $$;

-- Text the editor sent, trimmed; empty is refused.
create function public._text(p_row jsonb, p_field text) returns text
language plpgsql immutable as $$
declare v text := trim(p_row ->> p_field);
begin
  if v is null or v = '' then
    raise exception '% is required', p_field using errcode = '22023';
  end if;
  return v;
end $$;

create function public._choices(p_row jsonb) returns text[]
language sql immutable as $$
  select array(select trim(d.x) from jsonb_array_elements_text(p_row -> 'distractors') with ordinality d(x, i) order by d.i)
$$;

-- Insert (no id) or update (id) one row of one kind. Series are keyed by `key`, which cannot change once made.
-- One fixed statement per kind: the kind name never becomes SQL.
create function public.deck_save(p_kind text, p_row jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  rid bigint := (p_row ->> 'id')::bigint;
  nxt int;
begin
  perform public._require_allowed(true);
  case p_kind
  when 'series' then
    if exists (select 1 from public.series where key = p_row ->> 'key') then
      update public.series set th = public._text(p_row, 'th'), en = public._text(p_row, 'en'),
             emoji = nullif(trim(p_row ->> 'emoji'), '')
       where key = p_row ->> 'key';
    else
      if coalesce(p_row ->> 'key', '') !~ '^[a-z0-9_]{2,40}$' then
        raise exception 'key must be 2-40 of a-z, 0-9, _' using errcode = '22023';
      end if;
      insert into public.series (key, th, en, emoji, ord)
      values (p_row ->> 'key', public._text(p_row, 'th'), public._text(p_row, 'en'), nullif(trim(p_row ->> 'emoji'), ''),
              (select coalesce(max(ord), 0) + 1 from public.series));
    end if;
    return;
  when 'synopses' then
    if rid is null then
      insert into public.synopses (series_key, body, ord)
      values (public._text(p_row, 'series_key'), public._text(p_row, 'body'), (select coalesce(max(ord), 0) + 1 from public.synopses));
    else
      update public.synopses set series_key = public._text(p_row, 'series_key'), body = public._text(p_row, 'body') where id = rid;
    end if;
  when 'characters' then
    if rid is null then
      insert into public.characters (series_key, name, ord)
      values (public._text(p_row, 'series_key'), public._text(p_row, 'name'), (select coalesce(max(ord), 0) + 1 from public.characters));
    else
      update public.characters set series_key = public._text(p_row, 'series_key'), name = public._text(p_row, 'name') where id = rid;
    end if;
  when 'quotes' then
    if rid is null then
      insert into public.quotes (series_key, body, speaker, ord)
      values (public._text(p_row, 'series_key'), public._text(p_row, 'body'), public._text(p_row, 'speaker'),
              (select coalesce(max(ord), 0) + 1 from public.quotes));
    else
      update public.quotes set series_key = public._text(p_row, 'series_key'), body = public._text(p_row, 'body'),
             speaker = public._text(p_row, 'speaker') where id = rid;
    end if;
  when 'trivia' then
    if rid is null then
      insert into public.trivia (series_key, question, answer, distractors, note, ord)
      values (public._text(p_row, 'series_key'), public._text(p_row, 'question'), public._text(p_row, 'answer'),
              public._choices(p_row), coalesce(trim(p_row ->> 'note'), ''), (select coalesce(max(ord), 0) + 1 from public.trivia));
    else
      update public.trivia set series_key = public._text(p_row, 'series_key'), question = public._text(p_row, 'question'),
             answer = public._text(p_row, 'answer'), distractors = public._choices(p_row), note = coalesce(trim(p_row ->> 'note'), '')
       where id = rid;
    end if;
  when 'series_questions' then
    if rid is null then
      insert into public.series_questions (series_key, question, answer, distractors, spoiler, ord)
      values (public._text(p_row, 'series_key'), public._text(p_row, 'question'), public._text(p_row, 'answer'),
              public._choices(p_row), coalesce((p_row ->> 'spoiler')::boolean, false),
              (select coalesce(max(ord), 0) + 1 from public.series_questions));
    else
      update public.series_questions set series_key = public._text(p_row, 'series_key'), question = public._text(p_row, 'question'),
             answer = public._text(p_row, 'answer'), distractors = public._choices(p_row),
             spoiler = coalesce((p_row ->> 'spoiler')::boolean, false)
       where id = rid;
    end if;
  else
    raise exception 'unknown kind %', p_kind using errcode = '22023';
  end case;
  if rid is not null and not found then
    raise exception 'row not found' using errcode = 'P0002';
  end if;
end $$;

-- A series with content cannot be deleted (foreign keys raise 23503).
create function public.deck_delete(p_kind text, p_id text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public._require_allowed(true);
  case p_kind
  when 'series' then delete from public.series where key = p_id;
  when 'synopses' then delete from public.synopses where id = p_id::bigint;
  when 'characters' then delete from public.characters where id = p_id::bigint;
  when 'quotes' then delete from public.quotes where id = p_id::bigint;
  when 'trivia' then delete from public.trivia where id = p_id::bigint;
  when 'series_questions' then delete from public.series_questions where id = p_id::bigint;
  else raise exception 'unknown kind %', p_kind using errcode = '22023';
  end case;
end $$;

revoke all on function public._log_deck_change(), public._text(jsonb, text), public._choices(jsonb),
  public.admin_deck(), public.deck_save(text, jsonb), public.deck_delete(text, text)
  from public, anon, authenticated;
grant execute on function public.admin_deck(), public.deck_save(text, jsonb), public.deck_delete(text, text) to authenticated;
