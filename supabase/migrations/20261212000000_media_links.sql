-- Picture and music round (CONTEXT: Picture/music question). A question in a set may carry a picture link
-- and a music link (YouTube or a direct audio file). Links only, no uploads. Only https links are stored,
-- so a link can never be javascript: or data:. The big screen shows and plays them; phones never get them.

alter table public.set_questions
  add column image text check (image ~ '^https://[^\s"''<>]+$' and length(image) <= 1000),
  add column audio text check (audio ~ '^https://[^\s"''<>]+$' and length(audio) <= 1000),
  add column audio_start int check (audio_start between 0 and 36000),
  add column plain boolean not null default false; -- show the picture as is instead of blurred

-- Bumped by the host's replay button; the big screen restarts the music when it changes.
alter table public.rooms add column media_seq int not null default 0;

create or replace function public.get_set(p_id uuid) returns json
language plpgsql stable security definer set search_path = '' as $$
declare r json;
begin
  perform public._require_allowed(false);
  select json_build_object('id', s.id, 'title', s.title,
           'questions', (select coalesce(json_agg(json_build_object('kind', q.kind, 'prompt', q.prompt, 'answer', q.answer,
                                                                    'distractors', q.distractors, 'note', q.note,
                                                                    'image', q.image, 'audio', q.audio, 'start', q.audio_start,
                                                                    'plain', q.plain) order by q.ord), '[]')
                           from public.set_questions q where q.set_id = s.id))
    into r from public.question_sets s where s.id = p_id and s.owner = auth.uid();
  if r is null then
    raise exception 'set not found' using errcode = 'P0002';
  end if;
  return r;
end $$;

create or replace function public.save_set(p_id uuid, p_title text, p_questions jsonb) returns uuid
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
  insert into public.set_questions (set_id, ord, kind, prompt, answer, distractors, note, image, audio, audio_start, plain)
  select sid, q.ord, q.v ->> 'kind', trim(q.v ->> 'prompt'), trim(q.v ->> 'answer'),
         case when q.v ->> 'kind' = 'mc' then
           array(select trim(d.x) from jsonb_array_elements_text(q.v -> 'distractors') with ordinality d(x, i) order by d.i) end,
         nullif(trim(q.v ->> 'note'), ''),
         nullif(trim(q.v ->> 'image'), ''), nullif(trim(q.v ->> 'audio'), ''),
         case when nullif(trim(q.v ->> 'audio'), '') is not null then (q.v ->> 'start')::int end,
         coalesce((q.v ->> 'plain')::boolean, false)
    from jsonb_array_elements(p_questions) with ordinality q(v, ord);
  return sid;
end $$;

create function public.replay_media(p_code text, p_q_no int) returns void
language plpgsql security definer set search_path = '' as $$
declare r public.rooms := public._host_room(p_code);
begin
  if r.q_no = p_q_no and r.phase in ('open', 'locked', 'reveal') then
    update public.rooms set media_seq = media_seq + 1 where id = r.id;
  end if;
end $$;

-- As in 20261211000000_big_screen.sql, plus media_seq. Media keys (img, au, at, plain) pass through in the question.
create or replace function public.screen_state(p_code text, p_key text) returns json
language sql stable security definer set search_path = '' as $$
  select json_build_object(
    'code', r.code, 'phase', r.phase, 'q_no', r.q_no, 'pts', r.pts, 'pen', r.pen, 'count', r.count,
    'teams', r.teams, 'team_names', r.team_names, 'steal', r.steal, 'media_seq', r.media_seq,
    'buzzer', r.buzzer, 'out', r.out, 'out_teams', r.out_teams, 'result', r.result,
    'queue', (select coalesce(json_agg(b.user_id order by b.id), '[]') from public.buzzes b
               where b.room_id = r.id and b.q_no = r.q_no and b.user_id is distinct from r.buzzer
                 and r.phase in ('open', 'locked') and public._eligible(r, b.user_id)),
    'question', case
      when r.question is null then null
      when r.phase = 'reveal' then r.question
      else (r.question - 'n') || jsonb_build_object('o', case
        when (r.question ->> 'open')::boolean then '[]'::jsonb
        else (select coalesce(jsonb_agg(o - 'ok' order by i), '[]') from jsonb_array_elements(r.question -> 'o') with ordinality x(o, i)) end) end,
    'players', (select coalesce(json_agg(json_build_object('id', p.user_id, 'name', p.name, 'score', p.score, 'team', p.team)
                                          order by p.score desc, p.joined_at), '[]')
                  from public.players p where p.room_id = r.id))
  from public.rooms r where r.code = upper(p_code) and r.screen_key = p_key
$$;

revoke all on function public.replay_media(text, int) from public, anon, authenticated;
grant execute on function public.replay_media(text, int) to authenticated;
