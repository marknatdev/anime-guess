-- Built-in deck: tables mirror the old questions.js shape (see docs/adr/0003).
-- `ord` keeps the original order, which decides the order of the series picker.

create function public.valid_choices(answer text, distractors text[]) returns boolean
language sql immutable as $$
  select cardinality(distractors) = 3
     and answer <> all(distractors)
     and distractors[1] <> distractors[2]
     and distractors[1] <> distractors[3]
     and distractors[2] <> distractors[3]
$$;

create table public.series (
  key text primary key,
  th text not null,
  en text not null,
  emoji text,
  ord int not null unique
);

create table public.synopses (
  id bigint generated always as identity primary key,
  series_key text not null references public.series,
  body text not null,
  ord int not null unique
);

create table public.characters (
  id bigint generated always as identity primary key,
  series_key text not null references public.series,
  name text not null,
  ord int not null unique
);

create table public.quotes (
  id bigint generated always as identity primary key,
  series_key text not null references public.series,
  body text not null,
  speaker text not null,
  ord int not null unique
);

create table public.trivia (
  id bigint generated always as identity primary key,
  series_key text not null references public.series,
  question text not null,
  answer text not null,
  distractors text[] not null check (public.valid_choices(answer, distractors)),
  note text not null,
  ord int not null unique
);

create table public.series_questions (
  id bigint generated always as identity primary key,
  series_key text not null references public.series,
  question text not null,
  answer text not null,
  distractors text[] not null check (public.valid_choices(answer, distractors)),
  spoiler boolean not null default false,
  ord int not null unique
);

-- Nobody reads the tables directly; solo_deck() is the only way in.
alter table public.series enable row level security;
alter table public.synopses enable row level security;
alter table public.characters enable row level security;
alter table public.quotes enable row level security;
alter table public.trivia enable row level security;
alter table public.series_questions enable row level security;
revoke all on public.series, public.synopses, public.characters, public.quotes, public.trivia, public.series_questions
  from anon, authenticated;

-- The whole deck as JSON in the shape questions.js's build() expects.
-- json (not jsonb) keeps key order, which the series picker relies on.
create function public.solo_deck() returns json
language sql stable security definer set search_path = '' as $$
  select json_build_object(
    'TT', (select json_object_agg(key, json_build_array(th, en) order by ord) from public.series),
    'S',  (select coalesce(json_agg(json_build_array(series_key, body) order by ord), '[]') from public.synopses),
    'C',  (select coalesce(json_agg(json_build_array(name, series_key) order by ord), '[]') from public.characters),
    'Q',  (select coalesce(json_agg(json_build_array(body, series_key, speaker) order by ord), '[]') from public.quotes),
    'TR', (select coalesce(json_agg(json_build_array(question, answer, distractors, note) order by ord), '[]') from public.trivia),
    'TRK',(select coalesce(json_agg(series_key order by ord), '[]') from public.trivia),
    'A',  (select coalesce(json_object_agg(series_key, rows order by first_ord), '{}') from (
             select series_key, min(ord) as first_ord,
                    json_agg(json_build_array(question, answer, distractors, spoiler) order by ord) as rows
             from public.series_questions group by series_key) a),
    'EM', (select coalesce(json_object_agg(key, emoji order by ord), '{}') from public.series where emoji is not null)
  )
$$;

revoke all on function public.solo_deck() from public;
grant execute on function public.solo_deck() to anon, authenticated;
