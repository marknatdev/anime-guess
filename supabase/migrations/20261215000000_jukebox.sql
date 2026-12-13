-- Music queue (CONTEXT: Music queue, docs/adr/0007, 0008).
-- Guests scan a QR, add YouTube songs; the owner's phone controls; the player screen plays and reports when a song ends.
-- Same pattern as the show: tables closed to clients, security definer RPCs, an empty ping on `jukebox:CODE`.

create table public.jukeboxes (
  id uuid primary key default gen_random_uuid(),
  code text not null unique check (code ~ '^[A-Z0-9]{5}$'), -- 5 letters: never a show room's 4
  owner uuid not null references auth.users on delete cascade,
  screen_key text not null default replace(gen_random_uuid()::text, '-', ''),
  approval boolean not null default false,
  song_limit int not null default 2 check (song_limit between 1 and 20),
  paused boolean not null default false,
  updated_at timestamptz not null default now()
);

create table public.jukebox_guests (
  jukebox_id uuid not null references public.jukeboxes on delete cascade,
  user_id uuid not null references auth.users on delete cascade,
  name text not null check (length(name) between 1 and 24),
  joined_at timestamptz not null default now(),
  primary key (jukebox_id, user_id)
);

create table public.requests (
  id uuid primary key default gen_random_uuid(),
  jukebox_id uuid not null references public.jukeboxes on delete cascade,
  user_id uuid not null references auth.users on delete cascade,
  name text not null,                      -- who asked, as shown in the queue
  video text not null check (video ~ '^[A-Za-z0-9_-]{11}$'),
  title text not null check (length(title) between 1 and 200),
  status text not null check (status in ('pending', 'queued', 'playing')), -- a played or removed request is deleted
  pos double precision not null,           -- order: the request time, until the owner moves it
  asked_at timestamptz not null default now()
);
create index on public.requests (jukebox_id, pos);
create unique index requests_one_playing on public.requests (jukebox_id) where status = 'playing';

-- Search limit and cache (docs/adr/0008)
create table public.searches (user_id uuid not null, at timestamptz not null default now());
create index on public.searches (user_id, at);
create table public.search_cache (q text primary key, results jsonb not null, at timestamptz not null default now());

alter table public.jukeboxes enable row level security;
alter table public.jukebox_guests enable row level security;
alter table public.requests enable row level security;
alter table public.searches enable row level security;
alter table public.search_cache enable row level security;
revoke all on public.jukeboxes, public.jukebox_guests, public.requests, public.searches, public.search_cache from anon, authenticated;

/* ---------- change pings ---------- */
create trigger jukeboxes_touch before update on public.jukeboxes
  for each row execute function public._room_touch();

create function public._jukebox_changed() returns trigger
language plpgsql security definer set search_path = '' as $$
declare c text;
begin
  if tg_table_name = 'jukeboxes' then
    c := coalesce(new.code, old.code);
  else
    select code into c from public.jukeboxes where id = coalesce(new.jukebox_id, old.jukebox_id);
  end if;
  if c is not null then
    perform realtime.send('{}'::jsonb, 'changed', 'jukebox:' || c, false);
  end if;
  return null;
end $$;

create trigger jukeboxes_changed after insert or update on public.jukeboxes
  for each row execute function public._jukebox_changed();
create trigger jukebox_guests_changed after insert or update or delete on public.jukebox_guests
  for each row execute function public._jukebox_changed();
create trigger requests_changed after insert or update or delete on public.requests
  for each row execute function public._jukebox_changed();

/* ---------- helpers ---------- */
create function public._jukebox(p_code text) returns public.jukeboxes
language plpgsql security definer set search_path = '' as $$
declare j public.jukeboxes;
begin
  select * into j from public.jukeboxes where code = upper(p_code) for update;
  if not found then
    raise exception 'jukebox not found' using errcode = 'P0002';
  end if;
  return j;
end $$;

create function public._jukebox_owned(p_code text) returns public.jukeboxes
language plpgsql security definer set search_path = '' as $$
declare j public.jukeboxes := public._jukebox(p_code);
begin
  if j.owner is distinct from auth.uid() then
    raise exception 'only the owner can do this' using errcode = '42501';
  end if;
  return j;
end $$;

-- When nothing is playing, the first queued request starts. Every change that can free the player calls this.
create function public._jukebox_promote(p_id uuid) returns void
language sql security definer set search_path = '' as $$
  update public.requests set status = 'playing'
   where id = (select id from public.requests where jukebox_id = p_id and status = 'queued' order by pos, asked_at limit 1)
     and not exists (select 1 from public.requests where jukebox_id = p_id and status = 'playing');
$$;

-- The playing request p_req is over (ended, failed or skipped): drop it and start the next.
-- Nothing happens unless p_req is still the one playing, so a late "ended" or a double skip never skips two songs.
create function public._jukebox_finish(p_id uuid, p_req uuid) returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.requests where id = p_req and jukebox_id = p_id and status = 'playing';
  if not found then
    return false;
  end if;
  update public.jukeboxes set updated_at = now() where id = p_id; -- a jukebox in use is not cleaned up
  perform public._jukebox_promote(p_id);
  return true;
end $$;

create function public._request_json(q public.requests) returns jsonb
language sql immutable set search_path = '' as $$
  select jsonb_build_object('id', q.id, 'video', q.video, 'title', q.title, 'name', q.name, 'user', q.user_id, 'status', q.status)
$$;

/* ---------- owner ---------- */
create function public.jukebox_open() returns text
language plpgsql security definer set search_path = '' as $$
declare c text;
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  delete from public.jukeboxes where updated_at < now() - interval '2 days';
  loop
    c := (select string_agg(substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', 1 + floor(random() * 32)::int, 1), '')
          from generate_series(1, 5));
    begin
      insert into public.jukeboxes (code, owner) values (c, auth.uid());
      return c;
    exception when unique_violation then
      -- code taken: draw another
    end;
  end loop;
end $$;

-- Approval switch and song limit. Turning approval off queues everything pending.
create function public.jukebox_settings(p_code text, p_approval boolean, p_song_limit int) returns void
language plpgsql security definer set search_path = '' as $$
declare j public.jukeboxes := public._jukebox_owned(p_code);
begin
  update public.jukeboxes set approval = p_approval, song_limit = p_song_limit where id = j.id;
  if not p_approval then
    update public.requests set status = 'queued' where jukebox_id = j.id and status = 'pending';
    perform public._jukebox_promote(j.id);
  end if;
end $$;

create function public.jukebox_pause(p_code text, p_paused boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare j public.jukeboxes := public._jukebox_owned(p_code);
begin
  update public.jukeboxes set paused = p_paused where id = j.id;
end $$;

-- p_req is the song the owner saw playing.
create function public.jukebox_skip(p_code text, p_req uuid) returns boolean
language plpgsql security definer set search_path = '' as $$
declare j public.jukeboxes := public._jukebox_owned(p_code);
begin
  return public._jukebox_finish(j.id, p_req);
end $$;

create function public.jukebox_approve(p_code text, p_req uuid, p_ok boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare j public.jukeboxes := public._jukebox_owned(p_code);
begin
  if p_ok then
    update public.requests set status = 'queued' where id = p_req and jukebox_id = j.id and status = 'pending';
    perform public._jukebox_promote(j.id);
  else
    delete from public.requests where id = p_req and jukebox_id = j.id and status = 'pending';
  end if;
end $$;

-- Moves a waiting request to place p_to (0 = next to play) among the waiting ones, pending included.
-- ↑/↓, "play next" and drag all come here.
create function public.jukebox_move(p_code text, p_req uuid, p_to int) returns void
language plpgsql security definer set search_path = '' as $$
declare j public.jukeboxes := public._jukebox_owned(p_code);
begin
  if not exists (select 1 from public.requests where id = p_req and jukebox_id = j.id and status <> 'playing') then
    return;
  end if;
  with others as (
    select id, row_number() over (order by pos, asked_at) as n
      from public.requests where jukebox_id = j.id and status <> 'playing' and id <> p_req
  ), placed as (
    select id, case when n <= greatest(p_to, 0) then n else n + 1 end as n from others
    union all
    select p_req, least(greatest(p_to, 0), (select count(*) from others)) + 1
  )
  update public.requests r set pos = placed.n from placed where r.id = placed.id;
end $$;

/* ---------- owner or guest ---------- */
-- The owner removes any waiting request; a guest only their own.
create function public.jukebox_remove(p_code text, p_req uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare j public.jukeboxes := public._jukebox(p_code);
begin
  delete from public.requests
   where id = p_req and jukebox_id = j.id and status <> 'playing'
     and (j.owner = auth.uid() or user_id = auth.uid());
end $$;

create function public.jukebox_join(p_code text, p_name text) returns void
language plpgsql security definer set search_path = '' as $$
declare j public.jukeboxes := public._jukebox(p_code);
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  insert into public.jukebox_guests (jukebox_id, user_id, name) values (j.id, auth.uid(), btrim(p_name))
  on conflict (jukebox_id, user_id) do update set name = excluded.name;
  update public.requests set name = btrim(p_name) where jukebox_id = j.id and user_id = auth.uid();
end $$;

-- Adds a song. Returns 'queued', 'pending' (approval is on), 'limit' (song limit reached)
-- or 'duplicate' (already waiting or playing; nothing added unless p_force).
create function public.jukebox_add(p_code text, p_video text, p_title text, p_force boolean) returns text
language plpgsql security definer set search_path = '' as $$
declare
  j public.jukeboxes := public._jukebox(p_code); -- locked: two quick taps cannot pass the limit together
  g public.jukebox_guests;
begin
  select * into g from public.jukebox_guests where jukebox_id = j.id and user_id = auth.uid();
  if not found then
    raise exception 'join first' using errcode = '42501';
  end if;
  if (select count(*) from public.requests where jukebox_id = j.id and user_id = auth.uid() and status <> 'playing') >= j.song_limit then
    return 'limit';
  end if;
  if not p_force and exists (select 1 from public.requests where jukebox_id = j.id and video = p_video) then
    return 'duplicate';
  end if;
  insert into public.requests (jukebox_id, user_id, name, video, title, status, pos)
  values (j.id, auth.uid(), g.name, p_video, left(btrim(p_title), 200),
          case when j.approval then 'pending' else 'queued' end, extract(epoch from clock_timestamp()));
  update public.jukeboxes set updated_at = now() where id = j.id; -- a jukebox in use is not cleaned up
  perform public._jukebox_promote(j.id);
  return case when j.approval then 'pending' else 'queued' end;
end $$;

-- What the owner and guests see. Pending requests show only to the owner and the guest who asked.
create function public.jukebox_state(p_code text) returns json
language sql stable security definer set search_path = '' as $$
  select json_build_object(
    'code', j.code, 'approval', j.approval, 'song_limit', j.song_limit, 'paused', j.paused,
    'me', auth.uid(), 'is_owner', j.owner = auth.uid(),
    'screen_key', case when j.owner = auth.uid() then j.screen_key end,
    'name', (select name from public.jukebox_guests where jukebox_id = j.id and user_id = auth.uid()),
    'guests', (select count(*) from public.jukebox_guests where jukebox_id = j.id),
    'playing', (select public._request_json(q) from public.requests q where q.jukebox_id = j.id and q.status = 'playing'),
    'queue', (select coalesce(jsonb_agg(public._request_json(q) order by q.pos, q.asked_at), '[]') from public.requests q
               where q.jukebox_id = j.id and (q.status = 'queued' or (q.status = 'pending' and (j.owner = auth.uid() or q.user_id = auth.uid())))))
  from public.jukeboxes j where j.code = upper(p_code)
$$;

/* ---------- player screen: no login, the key from the owner's link (docs/adr/0006) ---------- */
create function public.jukebox_screen(p_code text, p_key text) returns json
language sql stable security definer set search_path = '' as $$
  select json_build_object(
    'code', j.code, 'paused', j.paused,
    'playing', (select public._request_json(q) - 'user' from public.requests q where q.jukebox_id = j.id and q.status = 'playing'),
    'queue', (select coalesce(jsonb_agg(public._request_json(q) - 'user' order by q.pos, q.asked_at), '[]') from public.requests q
               where q.jukebox_id = j.id and q.status = 'queued'))
  from public.jukeboxes j where j.code = upper(p_code) and j.screen_key = p_key
$$;

-- The screen's song ended or could not play.
create function public.jukebox_ended(p_code text, p_key text, p_req uuid) returns boolean
language plpgsql security definer set search_path = '' as $$
declare j public.jukeboxes;
begin
  select * into j from public.jukeboxes where code = upper(p_code) and screen_key = p_key for update;
  if not found then
    return false;
  end if;
  return public._jukebox_finish(j.id, p_req);
end $$;

/* ---------- search (docs/adr/0008): the Edge Function asks first, stores after ---------- */
-- Called with the searcher's token. Returns {"results": [...]} from the cache, or {"go": true} when the
-- function may call YouTube. Raises 'search limit' (P0001) after 10 searches in an hour.
create function public.search_gate(p_code text, p_q text) returns json
language plpgsql security definer set search_path = '' as $$
declare
  v_q text := lower(btrim(regexp_replace(p_q, '\s+', ' ', 'g')));
  hit jsonb;
begin
  if v_q = '' or length(v_q) > 100 then
    raise exception 'bad search' using errcode = '22023';
  end if;
  if not exists (select 1 from public.jukeboxes j where j.code = upper(p_code)
                  and (j.owner = auth.uid() or exists (select 1 from public.jukebox_guests g where g.jukebox_id = j.id and g.user_id = auth.uid()))) then
    raise exception 'join first' using errcode = '42501';
  end if;
  delete from public.search_cache where at < now() - interval '24 hours';
  delete from public.searches where at < now() - interval '1 hour';
  select results into hit from public.search_cache where q = v_q;
  if found then
    return json_build_object('results', hit);
  end if;
  if (select count(*) from public.searches where user_id = auth.uid()) >= 10 then
    raise exception 'search limit' using errcode = 'P0001';
  end if;
  insert into public.searches (user_id) values (auth.uid());
  return json_build_object('go', true, 'q', v_q);
end $$;

-- Only the Edge Function (service role) stores results, so nobody can plant fake ones.
create function public.search_store(p_q text, p_results jsonb) returns void
language sql security definer set search_path = '' as $$
  insert into public.search_cache (q, results) values (p_q, p_results)
  on conflict (q) do update set results = excluded.results, at = now();
$$;

-- Supabase grants new functions to anon and authenticated by default; take that back.
revoke all on function
  public._jukebox(text), public._jukebox_owned(text), public._jukebox_promote(uuid), public._jukebox_finish(uuid, uuid),
  public._request_json(public.requests), public._jukebox_changed(),
  public.jukebox_open(), public.jukebox_settings(text, boolean, int), public.jukebox_pause(text, boolean),
  public.jukebox_skip(text, uuid), public.jukebox_approve(text, uuid, boolean), public.jukebox_move(text, uuid, int),
  public.jukebox_remove(text, uuid), public.jukebox_join(text, text), public.jukebox_add(text, text, text, boolean),
  public.jukebox_state(text), public.jukebox_screen(text, text), public.jukebox_ended(text, text, uuid),
  public.search_gate(text, text), public.search_store(text, jsonb)
from public, anon, authenticated;
grant execute on function
  public.jukebox_open(), public.jukebox_settings(text, boolean, int), public.jukebox_pause(text, boolean),
  public.jukebox_skip(text, uuid), public.jukebox_approve(text, uuid, boolean), public.jukebox_move(text, uuid, int),
  public.jukebox_remove(text, uuid), public.jukebox_join(text, text), public.jukebox_add(text, text, text, boolean),
  public.jukebox_state(text), public.search_gate(text, text)
to authenticated;
grant execute on function public.jukebox_screen(text, text), public.jukebox_ended(text, text, uuid) to anon, authenticated;
grant execute on function public.search_store(text, jsonb) to service_role;
