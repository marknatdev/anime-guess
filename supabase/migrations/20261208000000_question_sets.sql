-- Allowlist and hosts' own question sets (CONTEXT: Admin, Question set; docs/adr/0005).
-- The first admin is added by the owner in the dashboard: emails never go in the repo.

create table public.allowed_emails (
  email text primary key check (email = lower(email) and email like '_%@_%'),
  is_admin boolean not null default false,
  added_at timestamptz not null default now()
);

create table public.question_sets (
  id uuid primary key default gen_random_uuid(),
  owner uuid not null references auth.users on delete cascade,
  title text not null check (length(title) between 1 and 80),
  updated_at timestamptz not null default now()
);

-- kind 'mc': the host reads four options aloud. kind 'open': the host judges the spoken answer.
create table public.set_questions (
  id bigint generated always as identity primary key,
  set_id uuid not null references public.question_sets on delete cascade,
  ord int not null,
  kind text not null check (kind in ('mc', 'open')),
  prompt text not null check (length(prompt) between 1 and 500),
  answer text not null check (length(answer) between 1 and 200),
  distractors text[] check (case kind
    when 'mc' then distractors is not null and public.valid_choices(answer, distractors) and '' <> all (distractors)
    else distractors is null end),
  note text check (length(note) <= 500),
  unique (set_id, ord)
);

alter table public.allowed_emails enable row level security;
alter table public.question_sets enable row level security;
alter table public.set_questions enable row level security;
revoke all on public.allowed_emails, public.question_sets, public.set_questions from anon, authenticated;

/* ---------- who is calling ---------- */
-- The caller's allowlist row. Only a confirmed, non-anonymous email matches: Google confirms it,
-- and production turns the email/password provider off so nobody can claim an address.
create function public._allowed() returns public.allowed_emails
language sql stable security definer set search_path = '' as $$
  select a.* from auth.users u join public.allowed_emails a on a.email = lower(u.email)
   where u.id = auth.uid() and u.email_confirmed_at is not null and not u.is_anonymous
$$;

create function public._require_allowed(p_admin boolean) returns void
language plpgsql stable security definer set search_path = '' as $$
declare a public.allowed_emails := public._allowed();
begin
  if a.email is null then
    raise exception 'not on the allowlist' using errcode = '42501';
  end if;
  if p_admin and not a.is_admin then
    raise exception 'admins only' using errcode = '42501';
  end if;
end $$;

create function public.me() returns json
language sql stable security definer set search_path = '' as $$
  select json_build_object('email', case when u.is_anonymous then null else u.email end,
                           'allowed', a.email is not null, 'admin', coalesce(a.is_admin, false))
    from auth.users u left join lateral (select * from public._allowed()) a on true
   where u.id = auth.uid()
$$;

/* ---------- admins: the allowlist ---------- */
create function public.list_allowed() returns json
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._require_allowed(true);
  return (select coalesce(json_agg(json_build_object('email', email, 'admin', is_admin) order by email), '[]')
            from public.allowed_emails);
end $$;

create function public.allow_email(p_email text, p_admin boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public._require_allowed(true);
  if lower(trim(p_email)) = (public._allowed()).email and not p_admin then
    raise exception 'you cannot remove your own admin rights' using errcode = '22023';
  end if;
  insert into public.allowed_emails (email, is_admin) values (lower(trim(p_email)), p_admin)
  on conflict (email) do update set is_admin = excluded.is_admin;
end $$;

create function public.disallow_email(p_email text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public._require_allowed(true);
  if lower(trim(p_email)) = (public._allowed()).email then
    raise exception 'you cannot remove yourself' using errcode = '22023';
  end if;
  delete from public.allowed_emails where email = lower(trim(p_email));
end $$;

/* ---------- hosts: their own sets ---------- */
create function public.list_sets() returns json
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._require_allowed(false);
  return (select coalesce(json_agg(json_build_object('id', s.id, 'title', s.title, 'updated_at', s.updated_at,
                                                     'count', (select count(*) from public.set_questions q where q.set_id = s.id))
                                   order by s.updated_at desc), '[]')
            from public.question_sets s where s.owner = auth.uid());
end $$;

create function public.get_set(p_id uuid) returns json
language plpgsql stable security definer set search_path = '' as $$
declare r json;
begin
  perform public._require_allowed(false);
  select json_build_object('id', s.id, 'title', s.title,
           'questions', (select coalesce(json_agg(json_build_object('kind', q.kind, 'prompt', q.prompt, 'answer', q.answer,
                                                                    'distractors', q.distractors, 'note', q.note) order by q.ord), '[]')
                           from public.set_questions q where q.set_id = s.id))
    into r from public.question_sets s where s.id = p_id and s.owner = auth.uid();
  if r is null then
    raise exception 'set not found' using errcode = 'P0002';
  end if;
  return r;
end $$;

-- Saves the whole set at once (the editor works on a copy). Returns the set id.
create function public.save_set(p_id uuid, p_title text, p_questions jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare sid uuid := p_id;
begin
  perform public._require_allowed(false);
  if jsonb_typeof(p_questions) <> 'array' or jsonb_array_length(p_questions) > 500 then
    raise exception 'a set holds up to 500 questions' using errcode = '22023';
  end if;
  if sid is null then
    insert into public.question_sets (owner, title) values (auth.uid(), trim(p_title)) returning id into sid;
  else
    update public.question_sets set title = trim(p_title), updated_at = now() where id = sid and owner = auth.uid();
    if not found then
      raise exception 'set not found' using errcode = 'P0002';
    end if;
    delete from public.set_questions where set_id = sid;
  end if;
  insert into public.set_questions (set_id, ord, kind, prompt, answer, distractors, note)
  select sid, q.ord, q.v ->> 'kind', trim(q.v ->> 'prompt'), trim(q.v ->> 'answer'),
         case when q.v ->> 'kind' = 'mc' then
           array(select trim(d.x) from jsonb_array_elements_text(q.v -> 'distractors') with ordinality d(x, i) order by d.i) end,
         nullif(trim(q.v ->> 'note'), '')
    from jsonb_array_elements(p_questions) with ordinality q(v, ord);
  return sid;
end $$;

create function public.delete_set(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public._require_allowed(false);
  delete from public.question_sets where id = p_id and owner = auth.uid();
end $$;

/* ---------- access ---------- */
revoke all on function
  public._allowed(), public._require_allowed(boolean), public.me(),
  public.list_allowed(), public.allow_email(text, boolean), public.disallow_email(text),
  public.list_sets(), public.get_set(uuid), public.save_set(uuid, text, jsonb), public.delete_set(uuid)
  from public, anon, authenticated;
grant execute on function
  public.me(), public.list_allowed(), public.allow_email(text, boolean), public.disallow_email(text),
  public.list_sets(), public.get_set(uuid), public.save_set(uuid, text, jsonb), public.delete_set(uuid)
  to authenticated;
