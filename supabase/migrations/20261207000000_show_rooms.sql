-- Show mode rooms (docs/adr/0001, 0002, 0004).
-- The host page and the phones sign in anonymously. The host owns the room; phones only buzz.
-- Every change goes through the functions below; a trigger pings `room:CODE` and clients refetch room_state().

create table public.rooms (
  id uuid primary key default gen_random_uuid(),
  code text not null unique check (code ~ '^[A-Z0-9]{4,6}$'),
  host uuid not null references auth.users on delete cascade,
  pts int not null default 100 check (pts between 0 and 10000),
  pen int not null default 50 check (pen between 0 and 10000),
  count int not null default 10 check (count >= 0), -- 0 = no limit
  phase text not null default 'lobby' check (phase in ('lobby', 'count', 'open', 'locked', 'reveal', 'end')),
  q_no int not null default 0,
  question jsonb,  -- current question as questions.js builds it (options and answer); only the host sees it whole
  buzzer uuid,
  out uuid[] not null default '{}', -- answered wrong on this question
  result jsonb,    -- last judgement: {user, name, ok, gain}
  updated_at timestamptz not null default now()
);

create table public.players (
  room_id uuid not null references public.rooms on delete cascade,
  user_id uuid not null references auth.users on delete cascade,
  name text not null check (length(name) between 1 and 24),
  score int not null default 0,
  joined_at timestamptz not null default now(),
  primary key (room_id, user_id)
);

alter table public.rooms enable row level security;
alter table public.players enable row level security;
revoke all on public.rooms, public.players from anon, authenticated;

/* ---------- change pings ---------- */
create function public._room_touch() returns trigger
language plpgsql as $$
begin
  new.updated_at := now();
  return new;
end $$;

create trigger rooms_touch before update on public.rooms
  for each row execute function public._room_touch();

-- The ping carries no data: room_state() decides what each caller may see.
create function public._room_changed() returns trigger
language plpgsql security definer set search_path = '' as $$
declare c text;
begin
  if tg_table_name = 'rooms' then
    c := coalesce(new.code, old.code);
  else
    select code into c from public.rooms where id = coalesce(new.room_id, old.room_id);
  end if;
  if c is not null then
    perform realtime.send('{}'::jsonb, 'changed', 'room:' || c, false);
  end if;
  return null;
end $$;

create trigger rooms_changed after insert or update on public.rooms
  for each row execute function public._room_changed();
create trigger players_changed after insert or update or delete on public.players
  for each row execute function public._room_changed();

/* ---------- helpers ---------- */
-- The caller's room, locked for update; fails unless the caller hosts it.
create function public._host_room(p_code text) returns public.rooms
language plpgsql security definer set search_path = '' as $$
declare r public.rooms;
begin
  select * into r from public.rooms where code = upper(p_code) for update;
  if not found then
    raise exception 'room not found' using errcode = 'P0002';
  end if;
  if r.host is distinct from auth.uid() then
    raise exception 'only the host can do this' using errcode = '42501';
  end if;
  return r;
end $$;

/* ---------- host ---------- */
create function public.create_room() returns text
language plpgsql security definer set search_path = '' as $$
declare c text;
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  delete from public.rooms where updated_at < now() - interval '2 days';
  loop
    c := (select string_agg(substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', 1 + floor(random() * 32)::int, 1), '')
          from generate_series(1, 4));
    begin
      insert into public.rooms (code, host) values (c, auth.uid());
      return c;
    exception when unique_violation then
      -- code taken: draw another
    end;
  end loop;
end $$;

create function public.start_game(p_code text, p_pts int, p_pen int, p_count int) returns void
language plpgsql security definer set search_path = '' as $$
declare r public.rooms := public._host_room(p_code);
begin
  update public.rooms
     set pts = p_pts, pen = p_pen, count = p_count, phase = 'count', q_no = 0,
         question = null, buzzer = null, out = '{}', result = null
   where id = r.id;
end $$;

-- p_q_no is the question the host is looking at: a stale or double click changes nothing.
create function public.next_question(p_code text, p_q_no int, p_question jsonb) returns text
language plpgsql security definer set search_path = '' as $$
declare r public.rooms := public._host_room(p_code);
begin
  if r.q_no <> p_q_no or r.phase not in ('count', 'open', 'locked', 'reveal') then
    return r.phase;
  end if;
  if r.count > 0 and r.q_no >= r.count then
    update public.rooms set phase = 'end', buzzer = null where id = r.id;
    return 'end';
  end if;
  if jsonb_typeof(p_question) <> 'object' or length(p_question::text) > 8000 then
    raise exception 'bad question' using errcode = '22023';
  end if;
  update public.rooms
     set q_no = q_no + 1, phase = 'open', question = p_question, buzzer = null, out = '{}', result = null
   where id = r.id;
  return 'open';
end $$;

create function public.judge(p_code text, p_q_no int, p_ok boolean) returns boolean
language plpgsql security definer set search_path = '' as $$
declare
  r public.rooms := public._host_room(p_code);
  nm text;
  gain int;
begin
  if r.phase <> 'locked' or r.q_no <> p_q_no then
    return false;
  end if;
  gain := case when p_ok then r.pts else -r.pen end;
  update public.players set score = score + gain
   where room_id = r.id and user_id = r.buzzer
  returning name into nm;
  update public.rooms
     set result = jsonb_build_object('user', r.buzzer, 'name', nm, 'ok', p_ok, 'gain', gain),
         out = case when p_ok then out else out || r.buzzer end,
         buzzer = case when p_ok then buzzer end,
         phase = case
           when p_ok then 'reveal'
           when exists (select 1 from public.players p
                         where p.room_id = r.id and p.user_id <> all (r.out || r.buzzer)) then 'open'
           else 'reveal' end
   where id = r.id;
  return true;
end $$;

create function public.reveal(p_code text, p_q_no int) returns boolean
language plpgsql security definer set search_path = '' as $$
declare r public.rooms := public._host_room(p_code);
begin
  if r.phase not in ('open', 'locked') or r.q_no <> p_q_no then
    return false;
  end if;
  update public.rooms set phase = 'reveal' where id = r.id;
  return true;
end $$;

create function public.end_game(p_code text) returns void
language plpgsql security definer set search_path = '' as $$
declare r public.rooms := public._host_room(p_code);
begin
  update public.rooms set phase = 'end', buzzer = null where id = r.id;
end $$;

create function public.adjust_score(p_code text, p_user uuid, p_delta int) returns void
language plpgsql security definer set search_path = '' as $$
declare r public.rooms := public._host_room(p_code);
begin
  if abs(p_delta) > 10000 then
    raise exception 'bad delta' using errcode = '22023';
  end if;
  update public.players set score = score + p_delta where room_id = r.id and user_id = p_user;
end $$;

-- Back to the lobby with every score at 0. Players not in p_keep (the ones online) leave the board.
create function public.reset_room(p_code text, p_keep uuid[]) returns void
language plpgsql security definer set search_path = '' as $$
declare r public.rooms := public._host_room(p_code);
begin
  delete from public.players where room_id = r.id and user_id <> all (coalesce(p_keep, '{}'));
  update public.players set score = 0 where room_id = r.id;
  update public.rooms
     set phase = 'lobby', q_no = 0, question = null, buzzer = null, out = '{}', result = null
   where id = r.id;
end $$;

/* ---------- phones ---------- */
-- Joining again (a reload, a new name) keeps the score.
create function public.join_room(p_code text, p_name text) returns void
language plpgsql security definer set search_path = '' as $$
declare rid uuid;
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  select id into rid from public.rooms where code = upper(p_code);
  if rid is null then
    raise exception 'room not found' using errcode = 'P0002';
  end if;
  insert into public.players (room_id, user_id, name) values (rid, auth.uid(), trim(p_name))
  on conflict (room_id, user_id) do update set name = excluded.name;
end $$;

-- One statement: of two buzzes at once, the second waits for the row lock, then sees 'locked' and loses.
create function public.buzz(p_code text, p_q_no int) returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  update public.rooms r set phase = 'locked', buzzer = auth.uid()
   where r.code = upper(p_code) and r.phase = 'open' and r.q_no = p_q_no
     and auth.uid() <> all (r.out)
     and exists (select 1 from public.players p where p.room_id = r.id and p.user_id = auth.uid());
  return found;
end $$;

/* ---------- everyone ---------- */
-- What the caller may see. Phones never get the options or the answer before the reveal.
create function public.room_state(p_code text) returns json
language sql stable security definer set search_path = '' as $$
  select json_build_object(
    'code', r.code, 'phase', r.phase, 'q_no', r.q_no, 'pts', r.pts, 'pen', r.pen, 'count', r.count,
    'me', auth.uid(), 'is_host', r.host = auth.uid(),
    'buzzer', r.buzzer, 'out', r.out, 'result', r.result,
    'question', case
      when r.question is null then null
      when r.host = auth.uid() then r.question
      else jsonb_build_object('tag', r.question -> 'tag', 'c', r.question -> 'c', 'sp', r.question -> 'sp',
                              'p', r.question -> 'p', 'ask', r.question -> 'ask', 'big', r.question -> 'big') end,
    'answer', case when r.phase = 'reveal' then
      (select o ->> 't' from jsonb_array_elements(r.question -> 'o') o where (o ->> 'ok')::boolean limit 1) end,
    'players', (select coalesce(json_agg(json_build_object('id', p.user_id, 'name', p.name, 'score', p.score)
                                          order by p.score desc, p.joined_at), '[]')
                  from public.players p where p.room_id = r.id))
  from public.rooms r where r.code = upper(p_code)
$$;

/* ---------- access ---------- */
-- Supabase grants new functions to anon and authenticated by default; take that back.
-- Anonymous sign-ins get the authenticated role, so that is the only role that may call the game.
revoke all on function
  public._room_touch(), public._room_changed(), public._host_room(text),
  public.create_room(), public.start_game(text, int, int, int), public.next_question(text, int, jsonb),
  public.judge(text, int, boolean), public.reveal(text, int), public.end_game(text),
  public.adjust_score(text, uuid, int), public.reset_room(text, uuid[]),
  public.join_room(text, text), public.buzz(text, int), public.room_state(text)
  from public, anon, authenticated;
grant execute on function
  public.create_room(), public.start_game(text, int, int, int), public.next_question(text, int, jsonb),
  public.judge(text, int, boolean), public.reveal(text, int), public.end_game(text),
  public.adjust_score(text, uuid, int), public.reset_room(text, uuid[]),
  public.join_room(text, text), public.buzz(text, int), public.room_state(text)
  to authenticated;
