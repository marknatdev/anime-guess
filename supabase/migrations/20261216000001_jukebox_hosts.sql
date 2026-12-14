-- Control the music queue from more than one device. The owner's page shows a QR with a secret host key;
-- a phone that opens it is added to `hosts` and can do everything the owner can, while the owner keeps control.
-- Each device signs in anonymously, so the key is what links them (like the screen key, docs/adr/0006).

alter table public.jukeboxes
  add column host_key text not null default replace(gen_random_uuid()::text, '-', ''),
  add column hosts uuid[] not null default '{}' check (cardinality(hosts) <= 10);

create or replace function public._jukebox_owned(p_code text) returns public.jukeboxes
language plpgsql security definer set search_path = '' as $$
declare j public.jukeboxes := public._jukebox(p_code);
begin
  if j.owner is distinct from auth.uid() and not (auth.uid() = any(j.hosts)) then
    raise exception 'only the owner can do this' using errcode = '42501';
  end if;
  return j;
end $$;

-- Adds the caller as a host when the key matches. Returns false for a wrong key or a full list.
create function public.jukebox_claim(p_code text, p_key text) returns boolean
language plpgsql security definer set search_path = '' as $$
declare j public.jukeboxes;
begin
  select * into j from public.jukeboxes where code = upper(p_code) and host_key = p_key for update;
  if not found or auth.uid() is null then
    return false;
  end if;
  if j.owner = auth.uid() or auth.uid() = any(j.hosts) then
    return true;
  end if;
  if cardinality(j.hosts) >= 10 then
    return false;
  end if;
  update public.jukeboxes set hosts = hosts || auth.uid() where id = j.id;
  return true;
end $$;

revoke execute on function public.jukebox_claim(text, text) from public, anon, authenticated;
grant execute on function public.jukebox_claim(text, text) to authenticated;

create or replace function public.jukebox_remove(p_code text, p_req uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare j public.jukeboxes := public._jukebox(p_code);
begin
  delete from public.requests
   where id = p_req and jukebox_id = j.id and status <> 'playing'
     and (j.owner = auth.uid() or auth.uid() = any(j.hosts) or user_id = auth.uid());
end $$;

-- Same as before; hosts count as the owner and also get the host key for their own QR.
create or replace function public.jukebox_state(p_code text) returns json
language sql stable security definer set search_path = '' as $$
  select json_build_object(
    'code', j.code, 'approval', j.approval, 'song_limit', j.song_limit, 'paused', j.paused,
    'volume', j.volume, 'muted', j.muted,
    'me', auth.uid(), 'is_owner', o.is,
    'screen_key', case when o.is then j.screen_key end,
    'host_key', case when o.is then j.host_key end,
    'name', (select name from public.jukebox_guests where jukebox_id = j.id and user_id = auth.uid()),
    'guests', (select count(*) from public.jukebox_guests where jukebox_id = j.id),
    'playing', (select public._request_json(q) from public.requests q where q.jukebox_id = j.id and q.status = 'playing'),
    'queue', (select coalesce(jsonb_agg(public._request_json(q) order by q.pos, q.asked_at), '[]') from public.requests q
               where q.jukebox_id = j.id and (q.status = 'queued' or (q.status = 'pending' and (o.is or q.user_id = auth.uid())))))
  from public.jukeboxes j, lateral (select coalesce(j.owner = auth.uid() or auth.uid() = any(j.hosts), false) as is) o
  where j.code = upper(p_code)
$$;
