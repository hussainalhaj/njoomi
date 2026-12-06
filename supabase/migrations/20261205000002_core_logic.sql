-- NJOOMI – Migration 2: internal helpers, ledger posting, scheduling and bonus logic.
-- Schema "app" is NOT exposed through the API. Its functions are called by the
-- public RPCs (migration 3) and by RLS policies (migration 4).
-- Errors are raised with stable English codes; the app maps them to Arabic.

create schema if not exists app;

-- Global, read-only templates (not family data).
create table public.activity_templates (
  key             text primary key,
  category_key    text not null,
  name            text not null,
  icon            text not null,
  kind            text not null,
  default_points  int not null,
  max_per_period  int not null default 1,
  period          text not null default 'day',
  school_days_only boolean not null default false,
  target_value    numeric,
  target_unit     text,
  prayer_key      text,
  is_mosque_bonus boolean not null default false,
  sort_order      int not null default 0
);

create table public.reward_templates (
  key        text primary key,
  name       text not null,
  icon       text not null,
  cost       int not null,
  sort_order int not null default 0
);

create table public.achievement_templates (
  key          text primary key,
  name         text not null,
  description  text not null,
  icon         text not null,
  rule_type    text not null,
  rule_param   text,
  threshold    int not null,
  bonus_points int not null default 0,
  sort_order   int not null default 0
);

-- ------------------------------------------------------------ identity helpers
create or replace function app.uid() returns uuid language sql stable set search_path = public as $$
  select auth.uid()
$$;

create or replace function app.is_anon() returns boolean language sql stable set search_path = public as $$
  select coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false)
$$;

create or replace function app.parent_family() returns uuid
language sql stable security definer set search_path = public as $$
  select family_id from public.family_members where user_id = auth.uid()
$$;

create or replace function app.is_parent(fid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.family_members where family_id = fid and user_id = auth.uid())
$$;

create or replace function app.is_owner(fid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.family_members
                 where family_id = fid and user_id = auth.uid() and role = 'owner')
$$;

create or replace function app.child_family(cid uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select family_id from public.children where id = cid
$$;

-- Device is paired to this child and the pairing is not revoked.
create or replace function app.child_authorized(cid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.child_devices d
    join public.children c on c.id = d.child_id and c.family_id = d.family_id
    where d.user_id = auth.uid() and d.child_id = cid
      and d.revoked_at is null and c.status = 'active')
$$;

-- The device may act as this child right now: paired, and if the device is shared
-- between several children and the child has a PIN, it must be unlocked.
create or replace function app.child_actor(cid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select app.child_authorized(cid) and (
    (select pin_hash is null from public.children where id = cid)
    or (select count(*) from public.child_devices
         where user_id = auth.uid() and revoked_at is null) = 1
    or exists (select 1 from public.child_unlocks
                where user_id = auth.uid() and child_id = cid and expires_at > now()))
$$;

-- Children the current device may act as.
create or replace function app.actor_child_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select d.child_id from public.child_devices d
  where d.user_id = auth.uid() and d.revoked_at is null and app.child_actor(d.child_id)
$$;

create or replace function app.can_view_child(cid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select app.is_parent(app.child_family(cid)) or app.child_actor(cid)
$$;

-- Family of any device-paired child (used for read access to family-level rows).
create or replace function app.device_family() returns uuid
language sql stable security definer set search_path = public as $$
  select family_id from public.child_devices where user_id = auth.uid() and revoked_at is null limit 1
$$;

create or replace function app.require_parent(fid uuid) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if fid is null or not app.is_parent(fid) then
    raise exception 'FORBIDDEN' using errcode = '42501';
  end if;
end $$;

create or replace function app.require_owner(fid uuid) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if fid is null or not app.is_owner(fid) then
    raise exception 'FORBIDDEN' using errcode = '42501';
  end if;
end $$;

-- Parent of the child's family, or the child's own device.
create or replace function app.require_child_access(cid uuid) returns uuid
language plpgsql stable security definer set search_path = public as $$
declare fid uuid := app.child_family(cid);
begin
  if fid is null then raise exception 'NOT_FOUND'; end if;
  if not (app.is_parent(fid) or app.child_actor(cid)) then
    raise exception 'FORBIDDEN' using errcode = '42501';
  end if;
  return fid;
end $$;

create or replace function app.local_date(fid uuid) returns date
language sql stable security definer set search_path = public as $$
  select (now() at time zone f.time_zone)::date from public.families f where f.id = fid
$$;

create or replace function app.week_start(d date) returns date language sql immutable set search_path = public as $$
  select d - extract(dow from d)::int   -- weeks start on Sunday
$$;

create or replace function app.audit(fid uuid, act text, ent text, eid uuid, det jsonb default '{}')
returns void language sql security definer set search_path = public as $$
  insert into public.audit_logs(family_id, actor, action, entity, entity_id, details)
  values (fid, auth.uid(), act, ent, eid, coalesce(det, '{}'))
$$;

create or replace function app.child_name(cid uuid) returns text
language sql stable security definer set search_path = public as $$
  select coalesce(nullif(nickname, ''), name) from public.children where id = cid
$$;

-- ------------------------------------------------------------ notifications
create or replace function app.notify_parents(fid uuid, k text, t text, b text, d jsonb default '{}')
returns void language sql security definer set search_path = public as $$
  insert into public.notifications(family_id, recipient_user_id, kind, title, body, data)
  select fid, m.user_id, k, t, b, coalesce(d, '{}') from public.family_members m where m.family_id = fid
$$;

create or replace function app.notify_child(cid uuid, k text, t text, b text, d jsonb default '{}')
returns void language sql security definer set search_path = public as $$
  insert into public.notifications(family_id, recipient_child_id, kind, title, body, data)
  select c.family_id, c.id, k, t, b, coalesce(d, '{}') from public.children c where c.id = cid
$$;

-- ------------------------------------------------------------ points ledger
create or replace function app.lock_account(cid uuid) returns public.points_accounts
language plpgsql security definer set search_path = public as $$
declare acc public.points_accounts;
begin
  insert into public.points_accounts(child_id, family_id)
  select id, family_id from public.children where id = cid
  on conflict (child_id) do nothing;
  select * into acc from public.points_accounts where child_id = cid for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  return acc;
end $$;

-- The only path that writes to the ledger. Idempotent on source_event.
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
      when p_type in ('activity_credit','daily_bonus','achievement_bonus','manual_bonus','correction')
      then p_amount else 0 end,
    lifetime_redeemed = lifetime_redeemed + case
      when p_type = 'redemption_debit' then -p_amount
      when p_type = 'redemption_refund' then -p_amount else 0 end,
    updated_at = now()
  where child_id = p_child;
  return new_id;
end $$;

-- ------------------------------------------------------------ scheduling
create or replace function app.is_holiday(fid uuid, d date) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.holidays where family_id = fid and d between start_date and end_date)
$$;

-- Is this activity scheduled for this child on this date (ignoring excused marks)?
create or replace function app.applies(a public.activities, asg public.activity_assignments, d date)
returns boolean language plpgsql stable security definer set search_path = public as $$
declare s public.family_settings;
begin
  if a.archived_at is not null or not a.is_active or asg.id is null
     or not asg.is_active or asg.paused then return false; end if;
  if a.start_date is not null and d < a.start_date then return false; end if;
  if a.end_date is not null and d > a.end_date then return false; end if;
  if a.kind = 'weekdays' and not (extract(dow from d)::int = any(coalesce(a.weekdays, '{}'))) then
    return false; end if;
  if a.school_days_only then
    select * into s from public.family_settings where family_id = a.family_id;
    if not (extract(dow from d)::int = any(s.school_days)) or app.is_holiday(a.family_id, d) then
      return false; end if;
  end if;
  return true;
end $$;

create or replace function app.day_status(cid uuid, aid uuid, d date) returns text
language sql stable security definer set search_path = public as $$
  select status from public.activity_instances where child_id = cid and activity_id = aid and local_date = d
$$;

create or replace function app.points_for(a public.activities, asg public.activity_assignments)
returns int language sql immutable set search_path = public as $$
  select coalesce(asg.points_override, a.default_points)
$$;

-- Live (pending or approved) submissions in the activity's limit window.
create or replace function app.period_count(cid uuid, a public.activities, d date) returns int
language sql stable security definer set search_path = public as $$
  select count(*)::int from public.activity_submissions s
  where s.child_id = cid and s.activity_id = a.id and s.status in ('pending','approved')
    and case a.period
          when 'day'  then s.local_date = d
          when 'week' then s.local_date between app.week_start(d) and app.week_start(d) + 6
          else true end
$$;

-- ------------------------------------------------------------ five-prayer bonus
create or replace function app.recompute_prayer_bonus(cid uuid, d date)
returns void language plpgsql security definer set search_path = public as $$
declare
  fid uuid := app.child_family(cid);
  s public.family_settings;
  n_sched int; n_done int;
  complete boolean;
  grant_tx public.points_transactions;
  n_grants int;
begin
  select * into s from public.family_settings where family_id = fid;

  select count(distinct a.prayer_key),
         count(distinct a.prayer_key) filter (where exists (
           select 1 from public.activity_submissions x
           where x.child_id = cid and x.activity_id = a.id and x.local_date = d and x.status = 'approved'))
    into n_sched, n_done
  from public.activities a
  join public.activity_assignments asg on asg.activity_id = a.id and asg.child_id = cid
  where a.family_id = fid and a.prayer_key is not null
    and app.applies(a, asg, d) and app.day_status(cid, a.id, d) is null;

  complete := s.five_prayer_bonus_enabled and s.five_prayer_bonus_points > 0
              and n_sched = 5 and n_done = 5;

  -- Active grant = a bonus grant for this day that has not been corrected.
  select t.* into grant_tx from public.points_transactions t
  where t.child_id = cid and t.type = 'daily_bonus' and t.local_date = d and t.amount > 0
    and t.source_event like 'prayer5:%'
    and not exists (select 1 from public.points_transactions r where r.correction_of = t.id)
  order by t.created_at desc limit 1;

  if complete and grant_tx.id is null then
    select count(*) into n_grants from public.points_transactions t
      where t.child_id = cid and t.type = 'daily_bonus' and t.local_date = d and t.source_event like 'prayer5:%';
    perform app.post_tx(cid, 'daily_bonus', s.five_prayer_bonus_points,
      'prayer5:' || cid || ':' || d || ':' || (n_grants + 1),
      'مكافأة إتمام الصلوات الخمس', d);
    perform app.notify_child(cid, 'bonus', 'ما شاء الله!',
      'أتممت الصلوات الخمس وحصلت على ' || s.five_prayer_bonus_points || ' نجمة إضافية.', '{}');
  elsif not complete and grant_tx.id is not null then
    perform app.post_tx(cid, 'correction', -grant_tx.amount, 'rev:' || grant_tx.id,
      'تعديل مكافأة الصلوات الخمس', d, p_correction_of => grant_tx.id);
  end if;
end $$;

-- ------------------------------------------------------------ achievements
create or replace function app.day_complete(cid uuid, d date) returns boolean
language sql stable security definer set search_path = public as $$
  with sched as (
    select a.id from public.activities a
    join public.activity_assignments asg on asg.activity_id = a.id and asg.child_id = cid
    where a.family_id = app.child_family(cid) and a.period = 'day' and not a.is_mosque_bonus
      and a.kind not in ('bonus') and app.applies(a, asg, d) and app.day_status(cid, a.id, d) is null)
  select count(*) > 0 and bool_and(exists (
      select 1 from public.activity_submissions s where s.child_id = cid and s.activity_id = sched.id
        and s.local_date = d and s.status = 'approved'))
  from sched
$$;

create or replace function app.day_scheduled_count(cid uuid, d date) returns int
language sql stable security definer set search_path = public as $$
  select count(*)::int from public.activities a
  join public.activity_assignments asg on asg.activity_id = a.id and asg.child_id = cid
  where a.family_id = app.child_family(cid) and a.period = 'day' and not a.is_mosque_bonus
    and app.applies(a, asg, d) and app.day_status(cid, a.id, d) is null
$$;

-- Days with at least one approval count; days with nothing scheduled (holidays,
-- excused, paused) are skipped and do not break the streak.
create or replace function app.active_streak(cid uuid) returns int
language plpgsql stable security definer set search_path = public as $$
declare
  d date := app.local_date(app.child_family(cid));
  streak int := 0; i int;
  has_approval boolean;
begin
  for i in 0..90 loop
    select exists (select 1 from public.activity_submissions where child_id = cid
                   and local_date = d - i and status = 'approved') into has_approval;
    if has_approval then streak := streak + 1;
    elsif i = 0 then null;                                   -- today is still in progress
    elsif app.day_scheduled_count(cid, d - i) = 0 then null; -- neutral day
    else exit; end if;
  end loop;
  return streak;
end $$;

create or replace function app.evaluate_achievements(cid uuid, d date default null)
returns void language plpgsql security definer set search_path = public as $$
declare
  fid uuid := app.child_family(cid);
  ach public.achievements;
  val int; ca_id uuid;
begin
  if not (select achievements_enabled from public.family_settings where family_id = fid) then return; end if;
  for ach in select * from public.achievements a where a.family_id = fid and a.is_enabled
      and not exists (select 1 from public.child_achievements c where c.child_id = cid and c.achievement_id = a.id)
  loop
    val := case ach.rule_type
      when 'first_reward' then (select count(*) from public.reward_redemptions
                                where child_id = cid and status in ('approved','delivered'))
      when 'total_approved' then (select count(*) from public.activity_submissions
                                  where child_id = cid and status = 'approved')
      when 'category_approved' then (select count(*) from public.activity_submissions s
                                     join public.activities a on a.id = s.activity_id
                                     join public.activity_categories c on c.id = a.category_id
                                     where s.child_id = cid and s.status = 'approved' and c.key = ach.rule_param)
      when 'excellent_behavior' then (select count(*) from public.behavior_assessments
                                      where child_id = cid and rating = 'excellent')
      when 'all_done_day' then case when d is not null and app.day_complete(cid, d) then ach.threshold else 0 end
      when 'active_streak' then app.active_streak(cid)
      else 0 end;
    if val >= ach.threshold then
      insert into public.child_achievements(family_id, child_id, achievement_id)
      values (fid, cid, ach.id) on conflict do nothing returning id into ca_id;
      if ca_id is not null then
        if ach.bonus_points > 0 then
          perform app.post_tx(cid, 'achievement_bonus', ach.bonus_points, 'ach:' || ca_id,
            'مكافأة إنجاز: ' || ach.name);
        end if;
        perform app.notify_child(cid, 'achievement', 'إنجاز جديد!',
          'حصلت على وسام «' || ach.name || '». أحسنت!', jsonb_build_object('achievement_id', ach.id));
      end if;
    end if;
  end loop;
end $$;

-- ------------------------------------------------------------ crediting a submission
create or replace function app.credit_submission(sid uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  s public.activity_submissions;
  a public.activities;
begin
  select * into s from public.activity_submissions where id = sid;
  select * into a from public.activities where id = s.activity_id;
  if s.points_snapshot > 0 then
    perform app.post_tx(s.child_id, 'activity_credit', s.points_snapshot, 'sub:' || s.id,
      a.name, s.local_date, p_activity => a.id, p_submission => s.id, p_approved_by => s.reviewed_by);
  end if;
  if a.prayer_key is not null then
    perform app.recompute_prayer_bonus(s.child_id, s.local_date);
  end if;
  perform app.evaluate_achievements(s.child_id, s.local_date);
end $$;

-- ------------------------------------------------------------ creating a submission
-- Shared by child submissions, parent recordings and behavior evaluations.
create or replace function app.create_submission(
  p_child uuid, p_activity uuid, p_idem uuid, p_date date, p_source text,
  p_details jsonb, p_approve boolean)
returns public.activity_submissions
language plpgsql security definer set search_path = public as $$
declare
  fid uuid := app.child_family(p_child);
  a public.activities;
  asg public.activity_assignments;
  prayer public.activities;
  s public.activity_submissions;
  live int; slot int; pts int;
  st public.family_settings;
begin
  select * into s from public.activity_submissions where idempotency_key = p_idem;
  if found then
    if s.child_id <> p_child or s.activity_id <> p_activity then raise exception 'IDEMPOTENCY_CONFLICT'; end if;
    return s;
  end if;

  select * into a from public.activities where id = p_activity and family_id = fid;
  if not found then raise exception 'NOT_FOUND'; end if;
  -- Lock the assignment row: serializes concurrent submissions for this child + activity.
  select * into asg from public.activity_assignments
    where activity_id = p_activity and child_id = p_child for update;
  if not found or not app.applies(a, asg, p_date) then raise exception 'NOT_SCHEDULED'; end if;
  if app.day_status(p_child, p_activity, p_date) is not null then raise exception 'EXCUSED'; end if;

  if a.is_mosque_bonus then
    select * into st from public.family_settings where family_id = fid;
    select * into prayer from public.activities
      where id = (p_details ->> 'prayer_activity_id')::uuid and family_id = fid and prayer_key is not null;
    if not found then raise exception 'PRAYER_REQUIRED'; end if;
    if (select count(*) from public.activity_submissions where child_id = p_child
         and prayer_activity_id is not null and local_date = p_date
         and status in ('pending','approved')) >= st.mosque_max_per_day then
      raise exception 'LIMIT_REACHED';
    end if;
    if exists (select 1 from public.activity_submissions where child_id = p_child
               and prayer_activity_id = prayer.id and local_date = p_date
               and status in ('pending','approved')) then
      raise exception 'DUPLICATE';
    end if;
  end if;

  live := app.period_count(p_child, a, p_date);
  if live >= a.max_per_period then raise exception 'LIMIT_REACHED'; end if;

  select min(g) into slot from generate_series(1, a.max_per_period + 1) g
  where g not in (select seq from public.activity_submissions where child_id = p_child
                  and activity_id = p_activity and local_date = p_date and status in ('pending','approved'));

  if a.kind = 'evaluated' then
    pts := coalesce((a.rating_points ->> (p_details ->> 'evaluation'))::int, 0);
  else
    pts := app.points_for(a, asg);
  end if;

  begin
    insert into public.activity_submissions(family_id, child_id, activity_id, local_date, seq, status,
      source, quantity, duration_minutes, book_title, pages, notes, prayer_activity_id, evaluation,
      points_snapshot, idempotency_key, submitted_by, reviewed_by, reviewed_at)
    values (fid, p_child, p_activity, p_date, slot,
      case when p_approve then 'approved' else 'pending' end, p_source,
      (p_details ->> 'quantity')::numeric, (p_details ->> 'duration_minutes')::int,
      nullif(p_details ->> 'book_title', ''), (p_details ->> 'pages')::int,
      nullif(p_details ->> 'notes', ''), prayer.id, p_details ->> 'evaluation',
      pts, p_idem, auth.uid(),
      case when p_approve then auth.uid() end, case when p_approve then now() end)
    returning * into s;
  exception when unique_violation then
    raise exception 'DUPLICATE';
  end;

  if p_approve then perform app.credit_submission(s.id); end if;
  return s;
end $$;

revoke all on all functions in schema app from public, anon, authenticated;
grant usage on schema app to authenticated;
grant execute on function app.is_parent(uuid), app.is_owner(uuid), app.child_family(uuid),
  app.child_authorized(uuid), app.child_actor(uuid), app.actor_child_ids(), app.can_view_child(uuid),
  app.device_family(), app.parent_family(), app.uid(), app.is_anon() to authenticated;
