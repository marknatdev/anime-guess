-- Music queue volume: the owner's phone sets the player screen's volume and mute.
-- YouTube's embedded player only offers volume 0-100 and mute; nothing can reach its sound (no EQ).

alter table public.jukeboxes
  add column volume int not null default 100 check (volume between 0 and 100),
  add column muted boolean not null default false;

create function public.jukebox_volume(p_code text, p_volume int, p_muted boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare j public.jukeboxes := public._jukebox_owned(p_code);
begin
  update public.jukeboxes set volume = least(100, greatest(0, p_volume)), muted = p_muted where id = j.id;
end $$;

revoke execute on function public.jukebox_volume(text, int, boolean) from public, anon, authenticated;
grant execute on function public.jukebox_volume(text, int, boolean) to authenticated;

-- Same as before, plus volume and muted.
create or replace function public.jukebox_state(p_code text) returns json
language sql stable security definer set search_path = '' as $$
  select json_build_object(
    'code', j.code, 'approval', j.approval, 'song_limit', j.song_limit, 'paused', j.paused,
    'volume', j.volume, 'muted', j.muted,
    'me', auth.uid(), 'is_owner', j.owner = auth.uid(),
    'screen_key', case when j.owner = auth.uid() then j.screen_key end,
    'name', (select name from public.jukebox_guests where jukebox_id = j.id and user_id = auth.uid()),
    'guests', (select count(*) from public.jukebox_guests where jukebox_id = j.id),
    'playing', (select public._request_json(q) from public.requests q where q.jukebox_id = j.id and q.status = 'playing'),
    'queue', (select coalesce(jsonb_agg(public._request_json(q) order by q.pos, q.asked_at), '[]') from public.requests q
               where q.jukebox_id = j.id and (q.status = 'queued' or (q.status = 'pending' and (j.owner = auth.uid() or q.user_id = auth.uid())))))
  from public.jukeboxes j where j.code = upper(p_code)
$$;

create or replace function public.jukebox_screen(p_code text, p_key text) returns json
language sql stable security definer set search_path = '' as $$
  select json_build_object(
    'code', j.code, 'paused', j.paused, 'volume', j.volume, 'muted', j.muted,
    'playing', (select public._request_json(q) - 'user' from public.requests q where q.jukebox_id = j.id and q.status = 'playing'),
    'queue', (select coalesce(jsonb_agg(public._request_json(q) - 'user' order by q.pos, q.asked_at), '[]') from public.requests q
               where q.jukebox_id = j.id and q.status = 'queued'))
  from public.jukeboxes j where j.code = upper(p_code) and j.screen_key = p_key
$$;
