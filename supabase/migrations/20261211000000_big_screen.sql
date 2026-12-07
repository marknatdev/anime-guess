-- The big screen is display only (CONTEXT: Big screen). It needs no login: a secret key in its link
-- lets it read the options, never which one is right before the reveal. Phones still never get options.
-- The host controls from any device signed in to the account that opened the room.

alter table public.rooms add column screen_key text not null default replace(gen_random_uuid()::text, '-', '');

-- What the big screen shows. A wrong key gets null.
create function public.screen_state(p_code text, p_key text) returns json
language sql stable security definer set search_path = '' as $$
  select json_build_object(
    'code', r.code, 'phase', r.phase, 'q_no', r.q_no, 'pts', r.pts, 'pen', r.pen, 'count', r.count,
    'teams', r.teams, 'team_names', r.team_names, 'steal', r.steal,
    'buzzer', r.buzzer, 'out', r.out, 'out_teams', r.out_teams, 'result', r.result,
    'queue', (select coalesce(json_agg(b.user_id order by b.id), '[]') from public.buzzes b
               where b.room_id = r.id and b.q_no = r.q_no and b.user_id is distinct from r.buzzer
                 and r.phase in ('open', 'locked') and public._eligible(r, b.user_id)),
    'question', case
      when r.question is null then null
      when r.phase = 'reveal' then r.question
      -- before the reveal: option texts without the key, no note, and nothing at all for an open question
      else (r.question - 'n') || jsonb_build_object('o', case
        when (r.question ->> 'open')::boolean then '[]'::jsonb
        else (select coalesce(jsonb_agg(o - 'ok' order by i), '[]') from jsonb_array_elements(r.question -> 'o') with ordinality x(o, i)) end) end,
    'players', (select coalesce(json_agg(json_build_object('id', p.user_id, 'name', p.name, 'score', p.score, 'team', p.team)
                                          order by p.score desc, p.joined_at), '[]')
                  from public.players p where p.room_id = r.id))
  from public.rooms r where r.code = upper(p_code) and r.screen_key = p_key
$$;

-- The caller's most recent room, so a second device on the same account controls the same show.
create function public.my_room() returns text
language sql stable security definer set search_path = '' as $$
  select code from public.rooms where host = auth.uid() order by updated_at desc limit 1
$$;

-- The host also gets the screen key, to open the big screen.
create or replace function public.room_state(p_code text) returns json
language sql stable security definer set search_path = '' as $$
  select json_build_object(
    'code', r.code, 'phase', r.phase, 'q_no', r.q_no, 'pts', r.pts, 'pen', r.pen, 'count', r.count,
    'teams', r.teams, 'team_names', r.team_names, 'steal', r.steal,
    'me', auth.uid(), 'is_host', r.host = auth.uid(),
    'screen_key', case when r.host = auth.uid() then r.screen_key end,
    'buzzer', r.buzzer, 'out', r.out, 'out_teams', r.out_teams, 'result', r.result,
    'queue', (select coalesce(json_agg(b.user_id order by b.id), '[]') from public.buzzes b
               where b.room_id = r.id and b.q_no = r.q_no and b.user_id is distinct from r.buzzer
                 and r.phase in ('open', 'locked') and public._eligible(r, b.user_id)),
    'question', case
      when r.question is null then null
      when r.host = auth.uid() then r.question
      else jsonb_build_object('tag', r.question -> 'tag', 'c', r.question -> 'c', 'sp', r.question -> 'sp',
                              'p', r.question -> 'p', 'ask', r.question -> 'ask', 'big', r.question -> 'big') end,
    'answer', case when r.phase = 'reveal' then
      (select o ->> 't' from jsonb_array_elements(r.question -> 'o') o where (o ->> 'ok')::boolean limit 1) end,
    'players', (select coalesce(json_agg(json_build_object('id', p.user_id, 'name', p.name, 'score', p.score, 'team', p.team)
                                          order by p.score desc, p.joined_at), '[]')
                  from public.players p where p.room_id = r.id))
  from public.rooms r where r.code = upper(p_code)
$$;

revoke all on function public.screen_state(text, text), public.my_room() from public, anon, authenticated;
grant execute on function public.screen_state(text, text) to anon, authenticated;
grant execute on function public.my_room() to authenticated;
