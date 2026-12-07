-- Teams and steal rules (CONTEXT: Team, Steal).
-- teams = 0 is a solo show; 2-4 teams use preset names the host can rename.
-- steal 'open': after a wrong answer buzzing reopens. steal 'queue': phones keep buzzing to line up,
-- and the next eligible contestant in the queue answers; when the queue runs out buzzing reopens.
-- A wrong answer puts the contestant out, and in a team show the whole team, for that question.

alter table public.rooms
  add column teams int not null default 0 check (teams = 0 or teams between 2 and 4),
  add column team_names text[] not null default '{ทีมแดง,ทีมน้ำเงิน,ทีมเขียว,ทีมเหลือง}'
    check (cardinality(team_names) = 4 and '' <> all (team_names)),
  add column steal text not null default 'open' check (steal in ('open', 'queue')),
  add column out_teams int[] not null default '{}';

alter table public.players add column team int check (team between 1 and 4);

-- Accepted buzzes for the current game; id order is buzz order (taken under the room's row lock).
create table public.buzzes (
  id bigint generated always as identity primary key,
  room_id uuid not null references public.rooms on delete cascade,
  q_no int not null,
  user_id uuid not null,
  unique (room_id, q_no, user_id)
);
alter table public.buzzes enable row level security;
revoke all on public.buzzes from anon, authenticated;

-- May this player buzz on the room's current question?
create function public._eligible(r public.rooms, p_user uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.players p
                  where p.room_id = r.id and p.user_id = p_user
                    and p.user_id <> all (r.out)
                    and (r.teams = 0 or p.team is null or p.team <> all (r.out_teams)))
$$;

/* ---------- host settings ---------- */
-- Fewer teams than before sends the players of the dropped teams back to pick again.
create function public.room_settings(p_code text, p_teams int, p_steal text, p_names text[]) returns void
language plpgsql security definer set search_path = '' as $$
declare r public.rooms := public._host_room(p_code);
begin
  update public.rooms
     set teams = p_teams, steal = p_steal,
         team_names = (select array_agg(left(coalesce(nullif(trim(n), ''), d), 24) order by i)
                         from unnest(coalesce(p_names, '{}'::text[]) || array_fill(''::text, array[4]),
                                     '{ทีมแดง,ทีมน้ำเงิน,ทีมเขียว,ทีมเหลือง}'::text[]) with ordinality u(n, d, i)
                        where i <= 4)
   where id = r.id;
  update public.players set team = null where room_id = r.id and team > p_teams;
end $$;

create function public.move_player(p_code text, p_user uuid, p_team int) returns void
language plpgsql security definer set search_path = '' as $$
declare r public.rooms := public._host_room(p_code);
begin
  if p_team is not null and (r.teams = 0 or p_team not between 1 and r.teams) then
    raise exception 'no such team' using errcode = '22023';
  end if;
  update public.players set team = p_team where room_id = r.id and user_id = p_user;
end $$;

create or replace function public.start_game(p_code text, p_pts int, p_pen int, p_count int) returns void
language plpgsql security definer set search_path = '' as $$
declare r public.rooms := public._host_room(p_code);
begin
  delete from public.buzzes where room_id = r.id;
  update public.rooms
     set pts = p_pts, pen = p_pen, count = p_count, phase = 'count', q_no = 0,
         question = null, buzzer = null, out = '{}', out_teams = '{}', result = null
   where id = r.id;
end $$;

create or replace function public.next_question(p_code text, p_q_no int, p_question jsonb) returns text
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
     set q_no = q_no + 1, phase = 'open', question = p_question, buzzer = null, out = '{}', out_teams = '{}', result = null
   where id = r.id;
  return 'open';
end $$;

create or replace function public.reset_room(p_code text, p_keep uuid[]) returns void
language plpgsql security definer set search_path = '' as $$
declare r public.rooms := public._host_room(p_code);
begin
  delete from public.buzzes where room_id = r.id;
  delete from public.players where room_id = r.id and user_id <> all (coalesce(p_keep, '{}'));
  update public.players set score = 0 where room_id = r.id;
  update public.rooms
     set phase = 'lobby', q_no = 0, question = null, buzzer = null, out = '{}', out_teams = '{}', result = null
   where id = r.id;
end $$;

/* ---------- judging ---------- */
create or replace function public.judge(p_code text, p_q_no int, p_ok boolean) returns boolean
language plpgsql security definer set search_path = '' as $$
declare
  r public.rooms := public._host_room(p_code);
  pl public.players;
  gain int;
  nxt uuid;
begin
  if r.phase <> 'locked' or r.q_no <> p_q_no then
    return false;
  end if;
  gain := case when p_ok then r.pts else -r.pen end;
  update public.players set score = score + gain
   where room_id = r.id and user_id = r.buzzer
  returning * into pl;
  if p_ok then
    update public.rooms
       set result = jsonb_build_object('user', r.buzzer, 'name', pl.name, 'team', pl.team, 'ok', true, 'gain', gain), phase = 'reveal'
     where id = r.id;
    return true;
  end if;
  -- wrong: the contestant, and in a team show their team, is out for this question
  r.out := r.out || r.buzzer;
  if r.teams > 0 and pl.team is not null then
    r.out_teams := r.out_teams || pl.team;
  end if;
  if r.steal = 'queue' then
    select b.user_id into nxt from public.buzzes b
     where b.room_id = r.id and b.q_no = r.q_no and public._eligible(r, b.user_id)
     order by b.id limit 1;
  end if;
  update public.rooms
     set result = jsonb_build_object('user', r.buzzer, 'name', pl.name, 'team', pl.team, 'ok', false, 'gain', gain),
         out = r.out, out_teams = r.out_teams, buzzer = nxt,
         phase = case
           when nxt is not null then 'locked'
           when exists (select 1 from public.players p where p.room_id = r.id and public._eligible(r, p.user_id)) then 'open'
           else 'reveal' end
   where id = r.id;
  return true;
end $$;

/* ---------- phones ---------- */
drop function public.join_room(text, text);
-- Joining again keeps the score. A team is only set when one is given and the show has it.
create function public.join_room(p_code text, p_name text, p_team int default null) returns void
language plpgsql security definer set search_path = '' as $$
declare r public.rooms;
begin
  if auth.uid() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  select * into r from public.rooms where code = upper(p_code);
  if r.id is null then
    raise exception 'room not found' using errcode = 'P0002';
  end if;
  if p_team is not null and (r.teams = 0 or p_team not between 1 and r.teams) then
    raise exception 'no such team' using errcode = '22023';
  end if;
  insert into public.players (room_id, user_id, name, team) values (r.id, auth.uid(), trim(p_name), p_team)
  on conflict (room_id, user_id) do update set name = excluded.name, team = coalesce(excluded.team, public.players.team);
end $$;

-- The room row lock orders buzzes. 'open': only the first buzz counts. 'queue': later buzzes line up.
create or replace function public.buzz(p_code text, p_q_no int) returns boolean
language plpgsql security definer set search_path = '' as $$
declare r public.rooms;
begin
  select * into r from public.rooms where code = upper(p_code) for update;
  if r.id is null or r.q_no <> p_q_no or not public._eligible(r, auth.uid())
     or not (r.phase = 'open' or (r.phase = 'locked' and r.steal = 'queue' and r.buzzer <> auth.uid())) then
    return false;
  end if;
  insert into public.buzzes (room_id, q_no, user_id) values (r.id, r.q_no, auth.uid()) on conflict do nothing;
  if r.phase = 'open' then
    update public.rooms set phase = 'locked', buzzer = auth.uid() where id = r.id;
  else
    perform realtime.send('{}'::jsonb, 'changed', 'room:' || r.code, false); -- the queue changed, the room row did not
  end if;
  return true;
end $$;

create or replace function public.room_state(p_code text) returns json
language sql stable security definer set search_path = '' as $$
  select json_build_object(
    'code', r.code, 'phase', r.phase, 'q_no', r.q_no, 'pts', r.pts, 'pen', r.pen, 'count', r.count,
    'teams', r.teams, 'team_names', r.team_names, 'steal', r.steal,
    'me', auth.uid(), 'is_host', r.host = auth.uid(),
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

revoke all on function public._eligible(public.rooms, uuid), public.room_settings(text, int, text, text[]),
  public.move_player(text, uuid, int), public.join_room(text, text, int)
  from public, anon, authenticated;
grant execute on function public.room_settings(text, int, text, text[]), public.move_player(text, uuid, int),
  public.join_room(text, text, int) to authenticated;
