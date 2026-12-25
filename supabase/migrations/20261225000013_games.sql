-- NJOOMI games (Premium): "Ali's Star Blocks", a block puzzle in the children's app.
-- Children earn a few bonus stars a day from play; each parent chooses how many (0-10, default 3)
-- and can switch games off per child. Stars are worked out and posted by the server, capped per day,
-- so a modified device cannot hand out more than the parent allowed.

-- ------------------------------------------------------------ settings per child
alter table public.children
  add column if not exists game_enabled     boolean not null default true,
  add column if not exists game_daily_stars int     not null default 3 check (game_daily_stars between 0 and 10);

-- ------------------------------------------------------------ ledger type
do $$
declare c record;
begin
  for c in select conname from pg_constraint
           where conrelid = 'public.points_transactions'::regclass and contype = 'c'
             and pg_get_constraintdef(oid) like '%activity_credit%'
  loop
    execute format('alter table public.points_transactions drop constraint %I', c.conname);
  end loop;
end $$;
alter table public.points_transactions add constraint points_transactions_type_check check (type in
  ('activity_credit','daily_bonus','achievement_bonus','manual_bonus','game_bonus',
   'redemption_debit','redemption_refund','correction'));

-- Game stars count towards lifetime stars like any other bonus.
create or replace function app.post_tx(
  p_child uuid, p_type text, p_amount int, p_source text, p_description text,
  p_local_date date default null, p_activity uuid default null, p_reward uuid default null,
  p_submission uuid default null, p_redemption uuid default null,
  p_correction_of uuid default null, p_approved_by uuid default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  acc public.points_accounts;
  new_id uuid;
begin
  if p_amount = 0 then return null; end if;
  acc := app.lock_account(p_child);

  select id into new_id from public.points_transactions where source_event = p_source;
  if found then return new_id; end if;   -- already posted: never double-post

  if acc.posted_balance + p_amount - acc.reserved < 0 then
    raise exception 'INSUFFICIENT_POINTS' using errcode = 'P0001';
  end if;

  insert into public.points_transactions(family_id, child_id, type, amount, activity_id, reward_id,
    submission_id, redemption_id, source_event, description, local_date, created_by,
    approved_by, correction_of)
  values (acc.family_id, p_child, p_type, p_amount, p_activity, p_reward, p_submission,
    p_redemption, p_source, p_description, p_local_date, auth.uid(),
    coalesce(p_approved_by, auth.uid()), p_correction_of)
  returning id into new_id;

  update public.points_accounts set
    posted_balance = posted_balance + p_amount,
    lifetime_earned = lifetime_earned + case
      when p_type in ('activity_credit','daily_bonus','achievement_bonus','manual_bonus','game_bonus','correction')
      then p_amount else 0 end,
    lifetime_redeemed = lifetime_redeemed + case
      when p_type = 'redemption_debit' then -p_amount
      when p_type = 'redemption_refund' then -p_amount else 0 end,
    updated_at = now()
  where child_id = p_child;
  return new_id;
end $$;

-- ------------------------------------------------------------ game sessions
create table if not exists public.game_sessions (
  id          uuid primary key default gen_random_uuid(),
  family_id   uuid not null references public.families(id) on delete cascade,
  child_id    uuid not null,
  game        text not null default 'blocks' check (game in ('blocks')),
  local_date  date not null,
  started_at  timestamptz not null default now(),
  finished_at timestamptz,
  score       int check (score >= 0),
  lines       int check (lines >= 0),
  stars       int not null default 0 check (stars >= 0),
  foreign key (child_id, family_id) references public.children(id, family_id) on delete cascade
);
create index if not exists game_sessions_child_day on public.game_sessions(child_id, local_date);

alter table public.game_sessions enable row level security;
drop policy if exists game_sessions_read on public.game_sessions;
create policy game_sessions_read on public.game_sessions for select
  using (app.can_view_child(child_id));
-- No insert/update/delete policies: sessions are written only by the functions below.

-- Lines a child clears for each bonus star.
create or replace function app.game_lines_per_star() returns int language sql immutable as $$ select 10 $$;

create or replace function app.game_stars_today(cid uuid, d date) returns int
language sql stable security definer set search_path = public as $$
  select coalesce(sum(amount), 0)::int from public.points_transactions
  where child_id = cid and type = 'game_bonus' and local_date = d and amount > 0
$$;

-- ------------------------------------------------------------ RPCs
-- What the child's app (or a parent) needs to show the game card.
create or replace function public.game_status(p_child uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare fid uuid := app.require_child_access(p_child); c public.children; d date;
begin
  select * into c from public.children where id = p_child;
  d := app.local_date(fid);
  return jsonb_build_object(
    'premium', app.is_premium(fid),
    'enabled', c.game_enabled,
    'daily_stars', c.game_daily_stars,
    'stars_today', app.game_stars_today(p_child, d),
    'lines_per_star', app.game_lines_per_star(),
    'best_score', coalesce((select max(score) from public.game_sessions where child_id = p_child), 0),
    'games_today', (select count(*) from public.game_sessions where child_id = p_child and local_date = d and finished_at is not null)
  );
end $$;

-- The child's device starts a game. Returns the session id.
create or replace function public.start_game(p_child uuid, p_game text default 'blocks') returns uuid
language plpgsql security definer set search_path = public as $$
declare fid uuid := app.child_family(p_child); sid uuid;
begin
  if fid is null then raise exception 'NOT_FOUND'; end if;
  if not app.child_actor(p_child) then raise exception 'FORBIDDEN' using errcode = '42501'; end if;
  perform app.require_premium(fid);
  if not (select game_enabled from public.children where id = p_child) then
    raise exception 'GAME_OFF' using errcode = 'P0001';
  end if;
  -- No more than 40 games a day per child (a safety valve, far above real play).
  if (select count(*) from public.game_sessions where child_id = p_child and local_date = app.local_date(fid)) >= 40 then
    raise exception 'RATE_LIMITED' using errcode = 'P0001';
  end if;
  insert into public.game_sessions(family_id, child_id, game, local_date)
  values (fid, p_child, coalesce(p_game, 'blocks'), app.local_date(fid))
  returning id into sid;
  return sid;
end $$;

-- The game ends: record the result and award stars (1 per 10 lines, up to the parent's daily limit).
-- A result is accepted once, and only if it is plausible for the time played.
create or replace function public.finish_game(p_session uuid, p_score int, p_lines int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare g public.game_sessions; secs numeric; allowed int; today_stars int; won int := 0; lim int;
begin
  select * into g from public.game_sessions where id = p_session for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  if not app.child_actor(g.child_id) then raise exception 'FORBIDDEN' using errcode = '42501'; end if;
  if g.finished_at is not null then
    return jsonb_build_object('stars', g.stars, 'stars_today', app.game_stars_today(g.child_id, g.local_date),
                              'daily_stars', (select game_daily_stars from public.children where id = g.child_id),
                              'already', true);
  end if;
  if p_score is null or p_lines is null or p_score < 0 or p_lines < 0 or p_lines > 500 or p_score > 100000 then
    raise exception 'INVALID_INPUT' using errcode = 'P0001';
  end if;
  secs := extract(epoch from now() - g.started_at);
  -- Clearing a line takes at least a couple of moves; faster results earn no stars.
  select game_daily_stars into lim from public.children where id = g.child_id;
  if secs >= greatest(p_lines * 2, 5) and app.is_premium(g.family_id)
     and (select game_enabled from public.children where id = g.child_id) then
    today_stars := app.game_stars_today(g.child_id, g.local_date);
    allowed := greatest(lim - today_stars, 0);
    won := least(p_lines / app.game_lines_per_star(), allowed);
  end if;
  update public.game_sessions set finished_at = now(), score = p_score, lines = p_lines, stars = won
  where id = p_session;
  if won > 0 then
    perform app.post_tx(g.child_id, 'game_bonus', won, 'game:' || g.id,
      'نجوم لعبة مكعبات علي', g.local_date);
  end if;
  return jsonb_build_object('stars', won, 'stars_today', app.game_stars_today(g.child_id, g.local_date),
                            'daily_stars', lim, 'already', false);
end $$;

-- A parent turns games on/off for a child and sets the daily stars (0-10).
create or replace function public.set_child_game(p_child uuid, p_enabled boolean, p_daily_stars int) returns void
language plpgsql security definer set search_path = public as $$
declare fid uuid := app.child_family(p_child);
begin
  perform app.require_parent(fid);
  perform app.require_premium(fid);
  if p_daily_stars is null or p_daily_stars < 0 or p_daily_stars > 10 then
    raise exception 'INVALID_INPUT' using errcode = 'P0001';
  end if;
  update public.children set game_enabled = coalesce(p_enabled, game_enabled), game_daily_stars = p_daily_stars
  where id = p_child;
  perform app.audit(fid, 'child.game', 'child', p_child,
    jsonb_build_object('enabled', p_enabled, 'daily_stars', p_daily_stars));
end $$;

revoke all on function public.game_status(uuid) from public, anon;
revoke all on function public.start_game(uuid, text) from public, anon;
revoke all on function public.finish_game(uuid, int, int) from public, anon;
revoke all on function public.set_child_game(uuid, boolean, int) from public, anon;
grant execute on function public.game_status(uuid) to authenticated;
grant execute on function public.start_game(uuid, text) to authenticated;
grant execute on function public.finish_game(uuid, int, int) to authenticated;
grant execute on function public.set_child_game(uuid, boolean, int) to authenticated;
