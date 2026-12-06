-- NJOOMI – Migration 3: public RPCs (the API surface).
-- Every function is SECURITY DEFINER and checks role, family membership and
-- record ownership itself. Tables have no client write policies at all, so
-- these functions are the only way to change data.

-- ============================================================ family & onboarding
create or replace function public.create_family(p_name text, p_country text default 'QA',
  p_time_zone text default 'Asia/Qatar', p_display_name text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare fid uuid;
begin
  if auth.uid() is null or app.is_anon() then raise exception 'FORBIDDEN' using errcode = '42501'; end if;
  if exists (select 1 from family_members where user_id = auth.uid()) then raise exception 'ALREADY_MEMBER'; end if;
  if not exists (select 1 from pg_timezone_names where name = p_time_zone) then raise exception 'INVALID_TIME_ZONE'; end if;
  if char_length(trim(coalesce(p_name, ''))) = 0 then raise exception 'INVALID_INPUT'; end if;

  insert into families(name, country, time_zone, created_by)
    values (trim(p_name), upper(coalesce(p_country, 'QA')), p_time_zone, auth.uid()) returning id into fid;
  insert into family_members(family_id, user_id, role, display_name) values (fid, auth.uid(), 'owner', p_display_name);
  insert into family_settings(family_id) values (fid);
  insert into achievements(family_id, key, name, description, icon, rule_type, rule_param, threshold, bonus_points)
    select fid, key, name, description, icon, rule_type, rule_param, threshold, bonus_points from achievement_templates;
  perform app.audit(fid, 'family.create', 'family', fid);
  return fid;
end $$;

create or replace function public.update_family(p_patch jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare fid uuid := app.parent_family();
begin
  perform app.require_parent(fid);
  if p_patch ? 'time_zone' and not exists (select 1 from pg_timezone_names where name = p_patch ->> 'time_zone') then
    raise exception 'INVALID_TIME_ZONE'; end if;
  if p_patch ? 'avatar_path' and p_patch ->> 'avatar_path' is not null
     and not (p_patch ->> 'avatar_path' like fid || '/family/%') then raise exception 'INVALID_INPUT'; end if;
  update families set
    name = coalesce(nullif(trim(p_patch ->> 'name'), ''), name),
    country = coalesce(p_patch ->> 'country', country),
    time_zone = coalesce(p_patch ->> 'time_zone', time_zone),
    avatar_preset = case when p_patch ? 'avatar_preset' then p_patch ->> 'avatar_preset' else avatar_preset end,
    avatar_path = case when p_patch ? 'avatar_path' then p_patch ->> 'avatar_path' else avatar_path end
  where id = fid;
  perform app.audit(fid, 'family.update', 'family', fid, p_patch);
end $$;

create or replace function public.update_family_settings(p_patch jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare fid uuid := app.parent_family();
begin
  perform app.require_parent(fid);
  update family_settings set
    five_prayer_bonus_enabled = coalesce((p_patch ->> 'five_prayer_bonus_enabled')::boolean, five_prayer_bonus_enabled),
    five_prayer_bonus_points  = coalesce((p_patch ->> 'five_prayer_bonus_points')::int, five_prayer_bonus_points),
    mosque_max_per_day        = coalesce((p_patch ->> 'mosque_max_per_day')::int, mosque_max_per_day),
    correction_window_days    = coalesce((p_patch ->> 'correction_window_days')::int, correction_window_days),
    achievements_enabled      = coalesce((p_patch ->> 'achievements_enabled')::boolean, achievements_enabled),
    leaderboard_enabled       = coalesce((p_patch ->> 'leaderboard_enabled')::boolean, leaderboard_enabled),
    weekly_summary            = coalesce((p_patch ->> 'weekly_summary')::boolean, weekly_summary),
    reminders_enabled         = coalesce((p_patch ->> 'reminders_enabled')::boolean, reminders_enabled),
    school_days = case when p_patch ? 'school_days'
      then array(select jsonb_array_elements_text(p_patch -> 'school_days')::int) else school_days end,
    quiet_hours_start = case when p_patch ? 'quiet_hours_start' then (p_patch ->> 'quiet_hours_start')::time else quiet_hours_start end,
    quiet_hours_end   = case when p_patch ? 'quiet_hours_end' then (p_patch ->> 'quiet_hours_end')::time else quiet_hours_end end,
    updated_at = now()
  where family_id = fid;
  perform app.audit(fid, 'settings.update', 'family_settings', fid, p_patch);
end $$;

create or replace function public.add_holiday(p_name text, p_start date, p_end date)
returns uuid language plpgsql security definer set search_path = public as $$
declare fid uuid := app.parent_family(); hid uuid;
begin
  perform app.require_parent(fid);
  insert into holidays(family_id, name, start_date, end_date) values (fid, p_name, p_start, p_end) returning id into hid;
  return hid;
end $$;

create or replace function public.delete_holiday(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform app.require_parent(app.parent_family());
  delete from holidays where id = p_id and family_id = app.parent_family();
end $$;

-- Install selected templates as family-owned, editable activities and rewards.
create or replace function public.install_templates(p_activity_keys text[], p_reward_keys text[])
returns jsonb language plpgsql security definer set search_path = public as $$
declare fid uuid := app.parent_family(); n_a int; n_r int;
begin
  perform app.require_parent(fid);
  insert into activities(family_id, category_id, template_key, name, icon, kind, default_points, max_per_period,
    period, school_days_only, target_value, target_unit, prayer_key, is_mosque_bonus, sort_order)
  select fid, c.id, t.key, t.name, t.icon, t.kind, t.default_points, t.max_per_period, t.period,
    t.school_days_only, t.target_value, t.target_unit, t.prayer_key, t.is_mosque_bonus, t.sort_order
  from activity_templates t join activity_categories c on c.key = t.category_key and c.family_id is null
  where t.key = any(coalesce(p_activity_keys, '{}'))
    and not exists (select 1 from activities x where x.family_id = fid and x.template_key = t.key and x.archived_at is null);
  get diagnostics n_a = row_count;
  insert into rewards(family_id, template_key, name, icon, cost, sort_order)
  select fid, t.key, t.name, t.icon, t.cost, t.sort_order from reward_templates t
  where t.key = any(coalesce(p_reward_keys, '{}'))
    and not exists (select 1 from rewards x where x.family_id = fid and x.template_key = t.key and x.archived_at is null);
  get diagnostics n_r = row_count;
  return jsonb_build_object('activities', n_a, 'rewards', n_r);
end $$;

-- ============================================================ guardians
create or replace function public.create_guardian_invite()
returns text language plpgsql security definer set search_path = public, extensions as $$
declare fid uuid := app.parent_family(); code text;
begin
  perform app.require_owner(fid);
  code := upper(substr(translate(encode(gen_random_bytes(12), 'base64'), '+/=0O1IL', 'XYZ23456'), 1, 10));
  insert into family_invites(family_id, code_hash, expires_at, created_by)
    values (fid, encode(digest(code, 'sha256'), 'hex'), now() + interval '72 hours', auth.uid());
  perform app.audit(fid, 'guardian.invite', 'family', fid);
  return code;
end $$;

create or replace function public.accept_guardian_invite(p_code text, p_display_name text default null)
returns uuid language plpgsql security definer set search_path = public, extensions as $$
declare inv family_invites;
begin
  if auth.uid() is null or app.is_anon() then raise exception 'FORBIDDEN' using errcode = '42501'; end if;
  if (select count(*) from auth_attempts where user_id = auth.uid() and kind = 'invite'
      and created_at > now() - interval '15 minutes') >= 10 then raise exception 'RATE_LIMITED'; end if;
  if exists (select 1 from family_members where user_id = auth.uid()) then raise exception 'ALREADY_MEMBER'; end if;
  select * into inv from family_invites where code_hash = encode(digest(upper(trim(p_code)), 'sha256'), 'hex')
    and accepted_at is null and revoked_at is null and expires_at > now() for update;
  if not found then
    -- Return instead of raising: an exception would roll back the attempt record.
    insert into auth_attempts(user_id, kind) values (auth.uid(), 'invite');
    return null;
  end if;
  update family_invites set accepted_by = auth.uid(), accepted_at = now() where id = inv.id;
  insert into family_members(family_id, user_id, role, display_name) values (inv.family_id, auth.uid(), 'guardian', p_display_name);
  perform app.audit(inv.family_id, 'guardian.join', 'family_member', auth.uid());
  return inv.family_id;
end $$;

create or replace function public.remove_guardian(p_user uuid)
returns void language plpgsql security definer set search_path = public as $$
declare fid uuid := app.parent_family();
begin
  perform app.require_owner(fid);
  delete from family_members where family_id = fid and user_id = p_user and role = 'guardian';
  perform app.audit(fid, 'guardian.remove', 'family_member', p_user);
end $$;

-- ============================================================ children
create or replace function public.create_child(p_data jsonb)
returns uuid language plpgsql security definer set search_path = public as $$
declare fid uuid := app.parent_family(); cid uuid;
begin
  perform app.require_parent(fid);
  if (select count(*) from children where family_id = fid) >= 20 then raise exception 'LIMIT_REACHED'; end if;
  insert into children(family_id, name, nickname, age, birth_date, avatar_preset, color, ui_mode, sort_order)
  values (fid, trim(p_data ->> 'name'), nullif(trim(p_data ->> 'nickname'), ''), (p_data ->> 'age')::int,
    (p_data ->> 'birth_date')::date, coalesce(p_data ->> 'avatar_preset', 'star'),
    coalesce(p_data ->> 'color', '#126B59'),
    coalesce(p_data ->> 'ui_mode', case when (p_data ->> 'age')::int <= 5 then 'early'
                                        when (p_data ->> 'age')::int >= 13 then 'teen' else 'standard' end),
    coalesce((p_data ->> 'sort_order')::int, 0))
  returning id into cid;
  insert into points_accounts(child_id, family_id) values (cid, fid);
  perform app.audit(fid, 'child.create', 'child', cid);
  return cid;
end $$;

create or replace function public.update_child(p_child uuid, p_patch jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare fid uuid := app.child_family(p_child);
begin
  perform app.require_parent(fid);
  if p_patch ? 'photo_path' and p_patch ->> 'photo_path' is not null
     and not (p_patch ->> 'photo_path' like fid || '/children/' || p_child || '/%') then
    raise exception 'INVALID_INPUT'; end if;
  update children set
    name          = coalesce(nullif(trim(p_patch ->> 'name'), ''), name),
    nickname      = case when p_patch ? 'nickname' then nullif(trim(p_patch ->> 'nickname'), '') else nickname end,
    age           = case when p_patch ? 'age' then (p_patch ->> 'age')::int else age end,
    birth_date    = case when p_patch ? 'birth_date' then (p_patch ->> 'birth_date')::date else birth_date end,
    avatar_preset = coalesce(p_patch ->> 'avatar_preset', avatar_preset),
    photo_path    = case when p_patch ? 'photo_path' then p_patch ->> 'photo_path' else photo_path end,
    color         = coalesce(p_patch ->> 'color', color),
    ui_mode       = coalesce(p_patch ->> 'ui_mode', ui_mode),
    status        = coalesce(p_patch ->> 'status', status),
    sort_order    = coalesce((p_patch ->> 'sort_order')::int, sort_order)
  where id = p_child;
  if p_patch ->> 'status' = 'archived' then
    update child_devices set revoked_at = now() where child_id = p_child and revoked_at is null;
  end if;
  perform app.audit(fid, 'child.update', 'child', p_child, p_patch - 'photo_path');
end $$;

create or replace function public.set_child_pin(p_child uuid, p_pin text)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare fid uuid := app.child_family(p_child);
begin
  perform app.require_parent(fid);
  if p_pin is not null and p_pin !~ '^[0-9]{4,6}$' then raise exception 'INVALID_PIN'; end if;
  update children set pin_hash = case when p_pin is null then null else crypt(p_pin, gen_salt('bf', 8)) end,
    pin_failed = 0, pin_locked_until = null where id = p_child;
  delete from child_unlocks where child_id = p_child;
  perform app.audit(fid, 'child.pin', 'child', p_child, jsonb_build_object('set', p_pin is not null));
end $$;

-- ============================================================ devices & pairing
create or replace function public.create_pairing_code(p_child_ids uuid[], p_label text default null)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare fid uuid := app.parent_family(); code text; exp timestamptz := now() + interval '10 minutes';
begin
  perform app.require_parent(fid);
  if coalesce(cardinality(p_child_ids), 0) = 0 or exists (
      select 1 from unnest(p_child_ids) x where not exists (
        select 1 from children c where c.id = x and c.family_id = fid and c.status = 'active')) then
    raise exception 'INVALID_INPUT'; end if;
  code := upper(substr(translate(encode(gen_random_bytes(9), 'base64'), '+/=0O1IL', 'XYZ23456'), 1, 8));
  insert into pairing_tokens(family_id, child_ids, code_hash, device_label, expires_at, created_by)
    values (fid, p_child_ids, encode(digest(code, 'sha256'), 'hex'), p_label, exp, auth.uid());
  perform app.audit(fid, 'device.pairing_code', 'family', fid, jsonb_build_object('children', p_child_ids));
  return jsonb_build_object('code', code, 'expires_at', exp);
end $$;

-- Called from the child device after an anonymous sign-in.
create or replace function public.redeem_pairing_code(p_code text, p_label text default null)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare tok pairing_tokens; cid uuid;
begin
  if auth.uid() is null then raise exception 'FORBIDDEN' using errcode = '42501'; end if;
  if exists (select 1 from family_members where user_id = auth.uid()) then raise exception 'PARENT_ACCOUNT'; end if;
  if (select count(*) from auth_attempts where user_id = auth.uid() and kind = 'pairing'
      and created_at > now() - interval '15 minutes') >= 10 then raise exception 'RATE_LIMITED'; end if;
  select * into tok from pairing_tokens
    where code_hash = encode(digest(upper(replace(trim(p_code), ' ', '')), 'sha256'), 'hex')
      and used_at is null and expires_at > now() for update;
  if not found then
    -- Return instead of raising: an exception would roll back the attempt record.
    insert into auth_attempts(user_id, kind) values (auth.uid(), 'pairing');
    return jsonb_build_object('error', 'INVALID_CODE');
  end if;
  if exists (select 1 from child_devices where user_id = auth.uid() and revoked_at is null and family_id <> tok.family_id) then
    raise exception 'OTHER_FAMILY'; end if;
  update pairing_tokens set used_at = now(), used_by = auth.uid() where id = tok.id;
  foreach cid in array tok.child_ids loop
    insert into child_devices(family_id, child_id, user_id, device_label)
    select tok.family_id, cid, auth.uid(), coalesce(p_label, tok.device_label)
    where exists (select 1 from children where id = cid and family_id = tok.family_id and status = 'active')
    on conflict (user_id, child_id) where revoked_at is null do nothing;
  end loop;
  perform app.audit(tok.family_id, 'device.paired', 'device', auth.uid(), jsonb_build_object('children', tok.child_ids));
  return public.get_device_profiles();
end $$;

create or replace function public.get_device_profiles()
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', c.id, 'name', c.name, 'nickname', c.nickname, 'avatar_preset', c.avatar_preset,
    'photo_path', c.photo_path, 'color', c.color, 'ui_mode', c.ui_mode,
    'has_pin', c.pin_hash is not null, 'unlocked', app.child_actor(c.id), 'family_id', c.family_id)
    order by c.sort_order, c.created_at), '[]')
  from child_devices d join children c on c.id = d.child_id
  where d.user_id = auth.uid() and d.revoked_at is null and c.status = 'active'
$$;

create or replace function public.unlock_child(p_child uuid, p_pin text)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
declare c children;
begin
  if not app.child_authorized(p_child) then raise exception 'FORBIDDEN' using errcode = '42501'; end if;
  select * into c from children where id = p_child for update;
  if c.pin_hash is null then return true; end if;
  if c.pin_locked_until is not null and c.pin_locked_until > now() then raise exception 'RATE_LIMITED'; end if;
  if crypt(coalesce(p_pin, ''), c.pin_hash) = c.pin_hash then
    update children set pin_failed = 0, pin_locked_until = null where id = p_child;
    insert into child_unlocks(user_id, child_id, expires_at) values (auth.uid(), p_child, now() + interval '12 hours')
      on conflict (user_id, child_id) do update set expires_at = excluded.expires_at;
    return true;
  end if;
  -- 5 wrong PINs lock the profile for 15 minutes.
  update children set
    pin_locked_until = case when pin_failed + 1 >= 5 then now() + interval '15 minutes' else pin_locked_until end,
    pin_failed = case when pin_failed + 1 >= 5 then 0 else pin_failed + 1 end
  where id = p_child;
  return false;
end $$;

create or replace function public.lock_child(p_child uuid)
returns void language sql security definer set search_path = public as $$
  delete from child_unlocks where user_id = auth.uid() and child_id = p_child
$$;

create or replace function public.revoke_device(p_user uuid)
returns int language plpgsql security definer set search_path = public as $$
declare fid uuid := app.parent_family(); n int;
begin
  perform app.require_parent(fid);
  update child_devices set revoked_at = now() where family_id = fid and user_id = p_user and revoked_at is null;
  get diagnostics n = row_count;
  delete from child_unlocks where user_id = p_user;
  perform app.audit(fid, 'device.revoke', 'device', p_user);
  return n;
end $$;

create or replace function public.device_heartbeat()
returns void language sql security definer set search_path = public as $$
  update child_devices set last_seen_at = now() where user_id = auth.uid() and revoked_at is null
$$;

-- ============================================================ activities
create or replace function public.upsert_activity(p_id uuid, p_data jsonb)
returns uuid language plpgsql security definer set search_path = public as $$
declare fid uuid := app.parent_family(); aid uuid; cat uuid := (p_data ->> 'category_id')::uuid;
begin
  perform app.require_parent(fid);
  if cat is null or not exists (select 1 from activity_categories where id = cat and (family_id is null or family_id = fid)) then
    raise exception 'INVALID_INPUT'; end if;
  if p_id is null then
    insert into activities(family_id, category_id, name, description, icon, kind, default_points, max_per_period, period,
      weekdays, school_days_only, start_date, end_date, target_value, target_unit, requires_approval, rating_points,
      reminder_time, prayer_key, is_mosque_bonus, is_active, sort_order)
    values (fid, cat, trim(p_data ->> 'name'), p_data ->> 'description', coalesce(p_data ->> 'icon', 'star'),
      coalesce(p_data ->> 'kind', 'once_daily'), (p_data ->> 'default_points')::int,
      coalesce((p_data ->> 'max_per_period')::int, 1), coalesce(p_data ->> 'period', 'day'),
      case when p_data ? 'weekdays' then array(select jsonb_array_elements_text(p_data -> 'weekdays')::int) end,
      coalesce((p_data ->> 'school_days_only')::boolean, false), (p_data ->> 'start_date')::date,
      (p_data ->> 'end_date')::date, (p_data ->> 'target_value')::numeric, p_data ->> 'target_unit',
      coalesce((p_data ->> 'requires_approval')::boolean, true),
      coalesce(p_data -> 'rating_points', '{"excellent":20,"very_good":15,"good":10,"needs_improvement":0}'),
      (p_data ->> 'reminder_time')::time, p_data ->> 'prayer_key',
      coalesce((p_data ->> 'is_mosque_bonus')::boolean, false), coalesce((p_data ->> 'is_active')::boolean, true),
      coalesce((p_data ->> 'sort_order')::int, 0))
    returning id into aid;
  else
    -- Edits apply from now on. Submitted points are snapshotted, so history never changes.
    update activities set
      category_id = cat, name = coalesce(nullif(trim(p_data ->> 'name'), ''), name),
      description = case when p_data ? 'description' then p_data ->> 'description' else description end, icon = coalesce(p_data ->> 'icon', icon),
      kind = coalesce(p_data ->> 'kind', kind),
      default_points = coalesce((p_data ->> 'default_points')::int, default_points),
      max_per_period = coalesce((p_data ->> 'max_per_period')::int, max_per_period),
      period = coalesce(p_data ->> 'period', period),
      weekdays = case when p_data ? 'weekdays' then array(select jsonb_array_elements_text(p_data -> 'weekdays')::int) else weekdays end,
      school_days_only = coalesce((p_data ->> 'school_days_only')::boolean, school_days_only),
      start_date = case when p_data ? 'start_date' then (p_data ->> 'start_date')::date else start_date end,
      end_date = case when p_data ? 'end_date' then (p_data ->> 'end_date')::date else end_date end,
      target_value = case when p_data ? 'target_value' then (p_data ->> 'target_value')::numeric else target_value end,
      target_unit = case when p_data ? 'target_unit' then p_data ->> 'target_unit' else target_unit end,
      requires_approval = coalesce((p_data ->> 'requires_approval')::boolean, requires_approval),
      rating_points = coalesce(p_data -> 'rating_points', rating_points),
      reminder_time = case when p_data ? 'reminder_time' then (p_data ->> 'reminder_time')::time else reminder_time end,
      is_active = coalesce((p_data ->> 'is_active')::boolean, is_active),
      sort_order = coalesce((p_data ->> 'sort_order')::int, sort_order),
      updated_at = now()
    where id = p_id and family_id = fid returning id into aid;
    if aid is null then raise exception 'NOT_FOUND'; end if;
  end if;
  perform app.audit(fid, case when p_id is null then 'activity.create' else 'activity.update' end, 'activity', aid, p_data);
  return aid;
end $$;

create or replace function public.archive_activity(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare fid uuid := app.parent_family();
begin
  perform app.require_parent(fid);
  update activities set archived_at = now(), is_active = false where id = p_id and family_id = fid;
  perform app.audit(fid, 'activity.archive', 'activity', p_id);
end $$;

-- p_assignments: [{child_id, points_override, paused}] – children not listed are unassigned.
create or replace function public.set_assignments(p_activity uuid, p_assignments jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare fid uuid := app.parent_family(); r jsonb;
begin
  perform app.require_parent(fid);
  if not exists (select 1 from activities where id = p_activity and family_id = fid) then raise exception 'NOT_FOUND'; end if;
  update activity_assignments set is_active = false where activity_id = p_activity
    and child_id not in (select (x ->> 'child_id')::uuid from jsonb_array_elements(p_assignments) x);
  for r in select * from jsonb_array_elements(p_assignments) loop
    insert into activity_assignments(family_id, activity_id, child_id, points_override, is_active, paused)
    values (fid, p_activity, (r ->> 'child_id')::uuid, (r ->> 'points_override')::int, true,
            coalesce((r ->> 'paused')::boolean, false))
    on conflict (activity_id, child_id) do update set points_override = excluded.points_override,
      is_active = true, paused = excluded.paused;
  end loop;
  perform app.audit(fid, 'activity.assign', 'activity', p_activity, p_assignments);
end $$;

-- Pause / resume (e.g. prayers while excused, homework during holidays). No penalty.
create or replace function public.set_activities_paused(p_activity_ids uuid[], p_child uuid, p_paused boolean)
returns int language plpgsql security definer set search_path = public as $$
declare fid uuid := app.parent_family(); n int;
begin
  perform app.require_parent(fid);
  update activity_assignments set paused = p_paused
  where family_id = fid and activity_id = any(p_activity_ids) and (p_child is null or child_id = p_child);
  get diagnostics n = row_count;
  return n;
end $$;

-- Mark (or clear) excused / not required for a day. Never penalizes.
create or replace function public.set_day_status(p_child uuid, p_activity_ids uuid[], p_date date, p_status text)
returns void language plpgsql security definer set search_path = public as $$
declare fid uuid := app.child_family(p_child); aid uuid; has_prayer boolean := false;
begin
  perform app.require_parent(fid);
  if p_status is not null and p_status not in ('excused','not_required') then raise exception 'INVALID_INPUT'; end if;
  foreach aid in array p_activity_ids loop
    if not exists (select 1 from activities where id = aid and family_id = fid) then raise exception 'NOT_FOUND'; end if;
    if p_status is null then
      delete from activity_instances where child_id = p_child and activity_id = aid and local_date = p_date;
    else
      insert into activity_instances(family_id, child_id, activity_id, local_date, status, created_by)
      values (fid, p_child, aid, p_date, p_status, auth.uid())
      on conflict (child_id, activity_id, local_date) do update set status = excluded.status;
    end if;
    has_prayer := has_prayer or exists (select 1 from activities where id = aid and prayer_key is not null);
  end loop;
  if has_prayer then perform app.recompute_prayer_bonus(p_child, p_date); end if;
end $$;

-- ============================================================ completions
-- Child marks an activity done. Date is decided by the server; an offline
-- submission may carry yesterday's date, which then always needs approval.
create or replace function public.submit_activity(p_child uuid, p_activity uuid, p_idem uuid,
  p_local_date date default null, p_details jsonb default '{}')
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  fid uuid := app.child_family(p_child);
  today date; d date; a activities; s activity_submissions; auto boolean;
begin
  if not app.child_actor(p_child) then raise exception 'FORBIDDEN' using errcode = '42501'; end if;
  today := app.local_date(fid);
  d := coalesce(p_local_date, today);
  if d > today then raise exception 'FUTURE_DATE'; end if;
  if d < today - 1 then raise exception 'DATE_OUT_OF_RANGE'; end if;
  select * into a from activities where id = p_activity and family_id = fid;
  if not found then raise exception 'NOT_FOUND'; end if;
  if a.kind = 'evaluated' then raise exception 'PARENT_ONLY'; end if;
  auto := not a.requires_approval and d = today
          and (a.target_value is null or a.target_unit not in ('minutes','pages')
               or coalesce((p_details ->> 'duration_minutes')::numeric, (p_details ->> 'pages')::numeric,
                           (p_details ->> 'quantity')::numeric, 0) >= a.target_value);
  s := app.create_submission(p_child, p_activity, p_idem, d,
         case when p_local_date is not null and p_local_date <> today then 'offline' else 'child' end,
         coalesce(p_details, '{}') - 'evaluation', auto);
  if s.status = 'pending' and s.submitted_at > now() - interval '5 seconds' then
    perform app.notify_parents(fid, 'submission', 'طلب إتمام نشاط',
      app.child_name(p_child) || ' أرسل طلب إتمام «' || a.name || '».',
      jsonb_build_object('child_id', p_child, 'submission_id', s.id));
  elsif s.status = 'approved' and s.reviewed_at > now() - interval '5 seconds' and s.points_snapshot > 0 then
    perform app.notify_child(p_child, 'credit', 'أحسنت!', 'حصلت على ' || s.points_snapshot || ' نجمة.',
      jsonb_build_object('submission_id', s.id));
  end if;
  return jsonb_build_object('id', s.id, 'status', s.status, 'points', s.points_snapshot, 'local_date', s.local_date);
end $$;

-- Parent records a completion directly (today or within the correction window).
create or replace function public.record_activity(p_child uuid, p_activity uuid, p_idem uuid,
  p_local_date date default null, p_details jsonb default '{}')
returns jsonb language plpgsql security definer set search_path = public as $$
declare fid uuid := app.child_family(p_child); today date; d date; win int; s activity_submissions;
begin
  perform app.require_parent(fid);
  today := app.local_date(fid);
  d := coalesce(p_local_date, today);
  select correction_window_days into win from family_settings where family_id = fid;
  if d > today then raise exception 'FUTURE_DATE'; end if;
  if d < today - win then raise exception 'DATE_OUT_OF_RANGE'; end if;
  if (select kind from activities where id = p_activity) = 'evaluated' and not (p_details ? 'evaluation') then
    raise exception 'INVALID_INPUT'; end if;
  s := app.create_submission(p_child, p_activity, p_idem, d, 'parent', coalesce(p_details, '{}'), true);
  if s.points_snapshot > 0 and s.reviewed_at > now() - interval '5 seconds' then
    perform app.notify_child(p_child, 'credit', 'أحسنت!', 'حصلت على ' || s.points_snapshot || ' نجمة.',
      jsonb_build_object('submission_id', s.id));
  end if;
  return jsonb_build_object('id', s.id, 'status', s.status, 'points', s.points_snapshot, 'local_date', s.local_date);
end $$;

create or replace function public.evaluate_behavior(p_child uuid, p_activity uuid, p_idem uuid, p_rating text,
  p_categories text[] default '{}', p_note text default null, p_local_date date default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r jsonb; fid uuid := app.child_family(p_child);
begin
  if p_rating not in ('excellent','very_good','good','needs_improvement') then raise exception 'INVALID_INPUT'; end if;
  if (select kind from activities where id = p_activity and family_id = fid) is distinct from 'evaluated' then
    raise exception 'INVALID_INPUT'; end if;
  r := public.record_activity(p_child, p_activity, p_idem, p_local_date,
         jsonb_build_object('evaluation', p_rating, 'notes', p_note));
  insert into behavior_assessments(family_id, child_id, submission_id, local_date, rating, categories, note, created_by)
  values (fid, p_child, (r ->> 'id')::uuid, (r ->> 'local_date')::date, p_rating, coalesce(p_categories, '{}'), p_note, auth.uid())
  on conflict (submission_id) do nothing;
  perform app.evaluate_achievements(p_child, (r ->> 'local_date')::date);
  return r;
end $$;

create or replace function public.approve_submissions(p_ids uuid[])
returns int language plpgsql security definer set search_path = public as $$
declare fid uuid := app.parent_family(); s activity_submissions; n int := 0; tot jsonb := '{}';
begin
  perform app.require_parent(fid);
  for s in select * from activity_submissions where id = any(p_ids) and family_id = fid and status = 'pending'
           order by submitted_at for update loop
    update activity_submissions set status = 'approved', reviewed_by = auth.uid(), reviewed_at = now() where id = s.id;
    perform app.credit_submission(s.id);
    tot := jsonb_set(tot, array[s.child_id::text], to_jsonb(coalesce((tot ->> s.child_id::text)::int, 0) + s.points_snapshot));
    n := n + 1;
  end loop;
  perform app.notify_child(k::uuid, 'credit', 'أحسنت!', 'حصلت على ' || v || ' نجمة.', '{}')
    from jsonb_each_text(tot) as t(k, v) where v::int > 0;
  return n;
end $$;

-- action: 'return' (needs review, can resubmit) or 'reject'
create or replace function public.review_submissions(p_ids uuid[], p_action text, p_note text default null)
returns int language plpgsql security definer set search_path = public as $$
declare fid uuid := app.parent_family(); n int; r record;
begin
  perform app.require_parent(fid);
  if p_action not in ('return','reject') then raise exception 'INVALID_INPUT'; end if;
  for r in update activity_submissions set status = case when p_action = 'return' then 'returned' else 'rejected' end,
      reviewed_by = auth.uid(), reviewed_at = now(), review_note = p_note
    where id = any(p_ids) and family_id = fid and status = 'pending' returning child_id, activity_id loop
    perform app.notify_child(r.child_id, 'review', 'يحتاج إلى مراجعة',
      'راجع نشاط «' || (select name from activities where id = r.activity_id) || '» مع ولي أمرك.'
      || coalesce(' ' || p_note, ''), '{}');
  end loop;
  get diagnostics n = row_count;
  return n;
end $$;

create or replace function public.cancel_submission(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare s activity_submissions;
begin
  select * into s from activity_submissions where id = p_id for update;
  if not found or not (app.child_actor(s.child_id) or app.is_parent(s.family_id)) then
    raise exception 'FORBIDDEN' using errcode = '42501'; end if;
  if s.status <> 'pending' then raise exception 'INVALID_STATE'; end if;
  update activity_submissions set status = 'cancelled' where id = p_id;
end $$;

-- ============================================================ points
create or replace function public.grant_manual_points(p_child uuid, p_amount int, p_reason text, p_idem uuid)
returns uuid language plpgsql security definer set search_path = public as $$
declare fid uuid := app.child_family(p_child); tid uuid;
begin
  perform app.require_parent(fid);
  if coalesce(p_amount, 0) = 0 or abs(p_amount) > 100000 then raise exception 'INVALID_INPUT'; end if;
  if char_length(trim(coalesce(p_reason, ''))) < 2 then raise exception 'REASON_REQUIRED'; end if;
  tid := app.post_tx(p_child, case when p_amount > 0 then 'manual_bonus' else 'correction' end, p_amount,
    'manual:' || p_idem, trim(p_reason), app.local_date(fid));
  perform app.audit(fid, 'points.manual', 'points_transaction', tid, jsonb_build_object('amount', p_amount, 'reason', p_reason));
  if p_amount > 0 then
    perform app.notify_child(p_child, 'credit', 'مكافأة خاصة!', 'حصلت على ' || p_amount || ' نجمة: ' || trim(p_reason), '{}');
  end if;
  return tid;
end $$;

create or replace function public.reverse_transaction(p_tx uuid, p_reason text)
returns uuid language plpgsql security definer set search_path = public as $$
declare t points_transactions; tid uuid; sub activity_submissions;
begin
  select * into t from points_transactions where id = p_tx;
  if not found then raise exception 'NOT_FOUND'; end if;
  perform app.require_parent(t.family_id);
  if char_length(trim(coalesce(p_reason, ''))) < 2 then raise exception 'REASON_REQUIRED'; end if;
  if t.type not in ('activity_credit','daily_bonus','achievement_bonus','manual_bonus') or t.amount <= 0 then
    raise exception 'NOT_REVERSIBLE'; end if;
  if exists (select 1 from points_transactions where correction_of = t.id) then raise exception 'ALREADY_REVERSED'; end if;
  tid := app.post_tx(t.child_id, 'correction', -t.amount, 'rev:' || t.id, 'تصحيح: ' || trim(p_reason),
    t.local_date, p_activity => t.activity_id, p_submission => t.submission_id, p_correction_of => t.id);
  if t.submission_id is not null then
    update activity_submissions set status = 'reversed', review_note = trim(p_reason) where id = t.submission_id
      returning * into sub;
    if exists (select 1 from activities where id = sub.activity_id and prayer_key is not null) then
      perform app.recompute_prayer_bonus(sub.child_id, sub.local_date);
    end if;
  end if;
  perform app.audit(t.family_id, 'points.reverse', 'points_transaction', t.id, jsonb_build_object('reason', p_reason));
  return tid;
end $$;

-- ============================================================ rewards
create or replace function public.upsert_reward(p_id uuid, p_data jsonb)
returns uuid language plpgsql security definer set search_path = public as $$
declare fid uuid := app.parent_family(); rid uuid;
begin
  perform app.require_parent(fid);
  if p_data ? 'image_path' and p_data ->> 'image_path' is not null
     and not (p_data ->> 'image_path' like fid || '/rewards/%') then raise exception 'INVALID_INPUT'; end if;
  if p_id is null then
    insert into rewards(family_id, name, description, icon, image_path, cost, all_children, inventory, max_per_child,
      available_from, available_to, requires_approval, fulfillment_note, is_active, sort_order)
    values (fid, trim(p_data ->> 'name'), p_data ->> 'description', coalesce(p_data ->> 'icon', 'gift'),
      p_data ->> 'image_path', (p_data ->> 'cost')::int, coalesce((p_data ->> 'all_children')::boolean, true),
      (p_data ->> 'inventory')::int, (p_data ->> 'max_per_child')::int, (p_data ->> 'available_from')::date,
      (p_data ->> 'available_to')::date, coalesce((p_data ->> 'requires_approval')::boolean, true),
      p_data ->> 'fulfillment_note', coalesce((p_data ->> 'is_active')::boolean, true),
      coalesce((p_data ->> 'sort_order')::int, 0))
    returning id into rid;
  else
    -- Existing requests keep their snapshotted name and cost.
    update rewards set name = coalesce(nullif(trim(p_data ->> 'name'), ''), name),
      description = case when p_data ? 'description' then p_data ->> 'description' else description end, icon = coalesce(p_data ->> 'icon', icon),
      image_path = case when p_data ? 'image_path' then p_data ->> 'image_path' else image_path end,
      cost = coalesce((p_data ->> 'cost')::int, cost),
      all_children = coalesce((p_data ->> 'all_children')::boolean, all_children),
      inventory = case when p_data ? 'inventory' then (p_data ->> 'inventory')::int else inventory end,
      max_per_child = case when p_data ? 'max_per_child' then (p_data ->> 'max_per_child')::int else max_per_child end,
      available_from = case when p_data ? 'available_from' then (p_data ->> 'available_from')::date else available_from end,
      available_to = case when p_data ? 'available_to' then (p_data ->> 'available_to')::date else available_to end,
      requires_approval = coalesce((p_data ->> 'requires_approval')::boolean, requires_approval),
      fulfillment_note = case when p_data ? 'fulfillment_note' then p_data ->> 'fulfillment_note' else fulfillment_note end,
      is_active = coalesce((p_data ->> 'is_active')::boolean, is_active),
      sort_order = coalesce((p_data ->> 'sort_order')::int, sort_order)
    where id = p_id and family_id = fid returning id into rid;
    if rid is null then raise exception 'NOT_FOUND'; end if;
  end if;
  perform app.audit(fid, case when p_id is null then 'reward.create' else 'reward.update' end, 'reward', rid, p_data);
  return rid;
end $$;

create or replace function public.archive_reward(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare fid uuid := app.parent_family();
begin
  perform app.require_parent(fid);
  update rewards set archived_at = now(), is_active = false where id = p_id and family_id = fid;
  delete from child_goals where reward_id = p_id;
end $$;

create or replace function public.set_reward_children(p_reward uuid, p_all boolean, p_child_ids uuid[])
returns void language plpgsql security definer set search_path = public as $$
declare fid uuid := app.parent_family();
begin
  perform app.require_parent(fid);
  if not exists (select 1 from rewards where id = p_reward and family_id = fid) then raise exception 'NOT_FOUND'; end if;
  update rewards set all_children = p_all where id = p_reward;
  delete from reward_assignments where reward_id = p_reward;
  if not p_all then
    insert into reward_assignments(reward_id, child_id, family_id)
    select p_reward, c.id, fid from children c where c.family_id = fid and c.id = any(coalesce(p_child_ids, '{}'));
  end if;
end $$;

create or replace function app.reward_eligible(r public.rewards, cid uuid, d date) returns boolean
language sql stable security definer set search_path = public as $$
  select r.is_active and r.archived_at is null
    and (r.available_from is null or d >= r.available_from)
    and (r.available_to is null or d <= r.available_to)
    and (r.all_children or exists (select 1 from public.reward_assignments x where x.reward_id = r.id and x.child_id = cid))
$$;

create or replace function app.release_redemption(p_id uuid, p_status text)
returns void language plpgsql security definer set search_path = public as $$
declare rd reward_redemptions;
begin
  select * into rd from reward_redemptions where id = p_id;
  perform app.lock_account(rd.child_id);
  update points_accounts set reserved = reserved - rd.cost, updated_at = now() where child_id = rd.child_id;
  update points_reservations set status = 'released', closed_at = now() where redemption_id = p_id and status = 'active';
  update rewards set inventory = inventory + 1 where id = rd.reward_id and inventory is not null;
  update reward_redemptions set status = p_status, decided_by = auth.uid(), decided_at = now() where id = p_id;
end $$;

create or replace function app.approve_redemption_internal(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare rd reward_redemptions;
begin
  select * into rd from reward_redemptions where id = p_id;
  perform app.lock_account(rd.child_id);
  -- Consume the reservation first, then post the debit (balance check stays exact).
  update points_accounts set reserved = reserved - rd.cost where child_id = rd.child_id;
  update points_reservations set status = 'consumed', closed_at = now() where redemption_id = p_id and status = 'active';
  perform app.post_tx(rd.child_id, 'redemption_debit', -rd.cost, 'redeem:' || rd.id, 'استبدال: ' || rd.reward_name,
    app.local_date(rd.family_id), p_reward => rd.reward_id, p_redemption => rd.id);
  update reward_redemptions set status = 'approved', decided_by = auth.uid(), decided_at = now() where id = p_id;
  perform app.evaluate_achievements(rd.child_id);
end $$;

revoke all on function app.reward_eligible(public.rewards, uuid, date), app.release_redemption(uuid, text),
  app.approve_redemption_internal(uuid) from public, anon, authenticated;

create or replace function public.request_redemption(p_child uuid, p_reward uuid, p_idem uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  fid uuid := app.child_family(p_child);
  acc points_accounts; r rewards; rd reward_redemptions;
begin
  if not (app.child_actor(p_child) or app.is_parent(fid)) then raise exception 'FORBIDDEN' using errcode = '42501'; end if;
  select * into rd from reward_redemptions where idempotency_key = p_idem;
  if found then
    if rd.child_id <> p_child then raise exception 'IDEMPOTENCY_CONFLICT'; end if;
    return jsonb_build_object('id', rd.id, 'status', rd.status, 'cost', rd.cost);
  end if;

  acc := app.lock_account(p_child);                                    -- serializes this child's spending
  select * into r from rewards where id = p_reward and family_id = fid for update;  -- serializes inventory
  if not found or not app.reward_eligible(r, p_child, app.local_date(fid)) then raise exception 'NOT_AVAILABLE'; end if;
  if r.inventory is not null and r.inventory <= 0 then raise exception 'OUT_OF_STOCK'; end if;
  if r.max_per_child is not null and (select count(*) from reward_redemptions where child_id = p_child
      and reward_id = r.id and status in ('pending','approved','delivered')) >= r.max_per_child then
    raise exception 'LIMIT_REACHED'; end if;
  if acc.posted_balance - acc.reserved < r.cost then raise exception 'INSUFFICIENT_POINTS'; end if;

  insert into reward_redemptions(family_id, child_id, reward_id, reward_name, cost, idempotency_key, requested_by)
    values (fid, p_child, r.id, r.name, r.cost, p_idem, auth.uid()) returning * into rd;
  insert into points_reservations(family_id, child_id, redemption_id, amount) values (fid, p_child, rd.id, r.cost);
  update points_accounts set reserved = reserved + r.cost, updated_at = now() where child_id = p_child;
  if r.inventory is not null then update rewards set inventory = inventory - 1 where id = r.id; end if;

  if not r.requires_approval then
    perform app.approve_redemption_internal(rd.id);
    select * into rd from reward_redemptions where id = rd.id;
  else
    perform app.notify_parents(fid, 'redemption', 'طلب مكافأة',
      app.child_name(p_child) || ' يرغب في استبدال نجومه بمكافأة «' || r.name || '».',
      jsonb_build_object('child_id', p_child, 'redemption_id', rd.id));
  end if;
  return jsonb_build_object('id', rd.id, 'status', rd.status, 'cost', rd.cost);
end $$;

create or replace function public.decide_redemption(p_id uuid, p_approve boolean, p_note text default null)
returns void language plpgsql security definer set search_path = public as $$
declare rd reward_redemptions;
begin
  select * into rd from reward_redemptions where id = p_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  perform app.require_parent(rd.family_id);
  if rd.status <> 'pending' then raise exception 'INVALID_STATE'; end if;
  if p_approve then
    perform app.approve_redemption_internal(p_id);
    perform app.notify_child(rd.child_id, 'redemption', 'تمت الموافقة على مكافأتك',
      'مكافأة «' || rd.reward_name || '» بانتظار التسليم.', jsonb_build_object('redemption_id', p_id));
  else
    perform app.release_redemption(p_id, 'rejected');
    perform app.notify_child(rd.child_id, 'redemption', 'لم تتم الموافقة على الطلب',
      'أُعيدت نجومك إلى رصيدك.' || coalesce(' ' || p_note, ''), jsonb_build_object('redemption_id', p_id));
  end if;
  update reward_redemptions set note = coalesce(p_note, note) where id = p_id;
  perform app.audit(rd.family_id, case when p_approve then 'redemption.approve' else 'redemption.reject' end, 'redemption', p_id);
end $$;

create or replace function public.cancel_redemption(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare rd reward_redemptions;
begin
  select * into rd from reward_redemptions where id = p_id for update;
  if not found or not (app.child_actor(rd.child_id) or app.is_parent(rd.family_id)) then
    raise exception 'FORBIDDEN' using errcode = '42501'; end if;
  if rd.status <> 'pending' then raise exception 'INVALID_STATE'; end if;
  perform app.release_redemption(p_id, 'cancelled');
end $$;

-- Parent cancels an approved but undelivered reward and returns the stars.
create or replace function public.refund_redemption(p_id uuid, p_reason text)
returns void language plpgsql security definer set search_path = public as $$
declare rd reward_redemptions;
begin
  select * into rd from reward_redemptions where id = p_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  perform app.require_parent(rd.family_id);
  if char_length(trim(coalesce(p_reason, ''))) < 2 then raise exception 'REASON_REQUIRED'; end if;
  if rd.status <> 'approved' then raise exception 'INVALID_STATE'; end if;
  perform app.post_tx(rd.child_id, 'redemption_refund', rd.cost, 'refund:' || rd.id, 'استرجاع: ' || rd.reward_name,
    app.local_date(rd.family_id), p_reward => rd.reward_id, p_redemption => rd.id);
  update rewards set inventory = inventory + 1 where id = rd.reward_id and inventory is not null;
  update reward_redemptions set status = 'refunded', note = trim(p_reason), decided_by = auth.uid(), decided_at = now()
    where id = p_id;
  perform app.notify_child(rd.child_id, 'redemption', 'تم استرجاع النجوم',
    'أُعيدت ' || rd.cost || ' نجمة إلى رصيدك.', jsonb_build_object('redemption_id', p_id));
  perform app.audit(rd.family_id, 'redemption.refund', 'redemption', p_id, jsonb_build_object('reason', p_reason));
end $$;

create or replace function public.confirm_delivery(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare rd reward_redemptions;
begin
  select * into rd from reward_redemptions where id = p_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  perform app.require_parent(rd.family_id);
  if rd.status <> 'approved' then raise exception 'INVALID_STATE'; end if;
  update reward_redemptions set status = 'delivered', delivered_at = now() where id = p_id;
  perform app.notify_child(rd.child_id, 'redemption', 'استمتع بمكافأتك!',
    'تم تسليم «' || rd.reward_name || '».', jsonb_build_object('redemption_id', p_id));
end $$;

create or replace function public.set_child_goal(p_child uuid, p_reward uuid)
returns void language plpgsql security definer set search_path = public as $$
declare fid uuid := app.require_child_access(p_child);
begin
  if p_reward is null then delete from child_goals where child_id = p_child; return; end if;
  if not exists (select 1 from rewards r where r.id = p_reward and r.family_id = fid
                 and app.reward_eligible(r, p_child, app.local_date(fid))) then raise exception 'NOT_AVAILABLE'; end if;
  insert into child_goals(child_id, family_id, reward_id) values (p_child, fid, p_reward)
    on conflict (child_id) do update set reward_id = excluded.reward_id, created_at = now();
end $$;

-- ============================================================ read models
create or replace function public.get_child_day(p_child uuid, p_date date default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare fid uuid := app.require_child_access(p_child); d date;
begin
  d := coalesce(p_date, app.local_date(fid));
  return jsonb_build_object('date', d, 'today', app.local_date(fid), 'activities', coalesce((
    select jsonb_agg(x order by (x ->> 'prayer_order')::int nulls last, (x ->> 'sort_order')::int, x ->> 'name') from (
      select jsonb_build_object(
        'id', a.id, 'name', a.name, 'description', a.description, 'icon', a.icon, 'kind', a.kind,
        'category_id', a.category_id, 'category_key', c.key, 'category_name', c.name,
        'points', case when a.kind = 'evaluated' then (a.rating_points ->> 'excellent')::int else app.points_for(a, asg) end,
        'max_per_period', a.max_per_period, 'period', a.period,
        'target_value', a.target_value, 'target_unit', a.target_unit,
        'requires_approval', a.requires_approval, 'prayer_key', a.prayer_key,
        'prayer_order', array_position(array['fajr','dhuhr','asr','maghrib','isha'], a.prayer_key),
        'is_mosque_bonus', a.is_mosque_bonus, 'sort_order', a.sort_order,
        'rating_points', a.rating_points,
        'day_status', app.day_status(p_child, a.id, d),
        'approved', (select count(*) from activity_submissions s where s.child_id = p_child and s.activity_id = a.id
                      and s.status = 'approved' and case a.period when 'day' then s.local_date = d
                        when 'week' then s.local_date between app.week_start(d) and app.week_start(d) + 6 else true end),
        'pending', (select count(*) from activity_submissions s where s.child_id = p_child and s.activity_id = a.id
                      and s.status = 'pending' and case a.period when 'day' then s.local_date = d
                        when 'week' then s.local_date between app.week_start(d) and app.week_start(d) + 6 else true end),
        'pending_ids', (select coalesce(jsonb_agg(s.id), '[]') from activity_submissions s where s.child_id = p_child
                      and s.activity_id = a.id and s.status = 'pending' and s.local_date = d),
        'mosque_prayers', (select coalesce(jsonb_agg(s.prayer_activity_id), '[]') from activity_submissions s
                      where a.is_mosque_bonus and s.child_id = p_child and s.activity_id = a.id
                      and s.local_date = d and s.status in ('pending','approved')),
        'last_review_note', (select s.review_note from activity_submissions s where s.child_id = p_child
                      and s.activity_id = a.id and s.local_date = d and s.status = 'returned'
                      order by s.reviewed_at desc limit 1)) as x
      from activities a
      join activity_assignments asg on asg.activity_id = a.id and asg.child_id = p_child
      join activity_categories c on c.id = a.category_id
      where a.family_id = fid and app.applies(a, asg, d)
        and (a.period <> 'total' or not exists (select 1 from activity_submissions s where s.child_id = p_child
             and s.activity_id = a.id and s.status = 'approved'
             and (select count(*) from activity_submissions s2 where s2.child_id = p_child and s2.activity_id = a.id
                  and s2.status = 'approved') >= a.max_per_period))
    ) q), '[]'::jsonb));
end $$;

create or replace function public.get_child_summary(p_child uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare fid uuid := app.require_child_access(p_child); d date; acc points_accounts; c children; g jsonb;
begin
  d := app.local_date(fid);
  select * into c from children where id = p_child;
  select * into acc from points_accounts where child_id = p_child;
  select jsonb_build_object('reward_id', r.id, 'name', r.name, 'icon', r.icon, 'image_path', r.image_path, 'cost', r.cost)
    into g from child_goals cg join rewards r on r.id = cg.reward_id where cg.child_id = p_child and r.archived_at is null;
  return jsonb_build_object(
    'child', jsonb_build_object('id', c.id, 'name', c.name, 'nickname', c.nickname, 'avatar_preset', c.avatar_preset,
      'photo_path', c.photo_path, 'color', c.color, 'ui_mode', c.ui_mode, 'age', c.age, 'family_id', c.family_id),
    'posted', coalesce(acc.posted_balance, 0), 'reserved', coalesce(acc.reserved, 0),
    'available', coalesce(acc.posted_balance - acc.reserved, 0),
    'lifetime_earned', coalesce(acc.lifetime_earned, 0), 'lifetime_redeemed', coalesce(acc.lifetime_redeemed, 0),
    'today', d,
    'stars_today', coalesce((select sum(amount) from points_transactions where child_id = p_child and amount > 0
                    and type in ('activity_credit','daily_bonus','achievement_bonus','manual_bonus')
                    and (created_at at time zone (select time_zone from families where id = fid))::date = d), 0),
    'approved_today', (select count(*) from activity_submissions where child_id = p_child and local_date = d and status = 'approved'),
    'pending_today', (select count(*) from activity_submissions where child_id = p_child and local_date = d and status = 'pending'),
    'scheduled_today', app.day_scheduled_count(p_child, d),
    'streak', app.active_streak(p_child),
    'goal', g,
    'unread', (select count(*) from notifications where recipient_child_id = p_child and read_at is null),
    'achievements_enabled', (select achievements_enabled from family_settings where family_id = fid));
end $$;

create or replace function public.get_parent_dashboard()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare fid uuid := app.parent_family(); d date;
begin
  perform app.require_parent(fid);
  d := app.local_date(fid);
  return jsonb_build_object(
    'family', (select jsonb_build_object('id', f.id, 'name', f.name, 'time_zone', f.time_zone, 'country', f.country,
                 'avatar_preset', f.avatar_preset) from families f where f.id = fid),
    'role', (select role from family_members where family_id = fid and user_id = auth.uid()),
    'today', d,
    'pending_submissions', (select count(*) from activity_submissions where family_id = fid and status = 'pending'),
    'pending_redemptions', (select count(*) from reward_redemptions where family_id = fid and status = 'pending'),
    'awaiting_delivery', (select count(*) from reward_redemptions where family_id = fid and status = 'approved'),
    'points_today', coalesce((select sum(amount) from points_transactions where family_id = fid and amount > 0
                      and type in ('activity_credit','daily_bonus','achievement_bonus','manual_bonus')
                      and (created_at at time zone (select time_zone from families where id = fid))::date = d), 0),
    'unread', (select count(*) from notifications where recipient_user_id = auth.uid() and read_at is null),
    'children', coalesce((select jsonb_agg(jsonb_build_object(
        'id', c.id, 'name', c.name, 'nickname', c.nickname, 'avatar_preset', c.avatar_preset, 'photo_path', c.photo_path,
        'color', c.color, 'ui_mode', c.ui_mode, 'age', c.age, 'birth_date', c.birth_date, 'has_pin', c.pin_hash is not null,
        'available', coalesce(a.posted_balance - a.reserved, 0), 'lifetime_earned', coalesce(a.lifetime_earned, 0),
        'approved_today', (select count(*) from activity_submissions s where s.child_id = c.id and s.local_date = d and s.status = 'approved'),
        'pending', (select count(*) from activity_submissions s where s.child_id = c.id and s.status = 'pending'),
        'scheduled_today', app.day_scheduled_count(c.id, d)) order by c.sort_order, c.created_at)
      from children c left join points_accounts a on a.child_id = c.id
      where c.family_id = fid and c.status = 'active'), '[]'),
    'recent', coalesce((select jsonb_agg(r) from (
        select t.id, t.child_id, t.type, t.amount, t.description, t.created_at
        from points_transactions t where t.family_id = fid order by t.created_at desc limit 10) r), '[]'));
end $$;

-- Completion % uses only eligible scheduled daily activities (excused / paused / holidays excluded).
create or replace function public.family_report(p_from date, p_to date, p_child uuid default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare fid uuid := app.parent_family();
begin
  perform app.require_parent(fid);
  if p_to < p_from or p_to - p_from > 370 then raise exception 'INVALID_INPUT'; end if;
  return jsonb_build_object(
    'from', p_from, 'to', p_to,
    'by_child', coalesce((select jsonb_agg(jsonb_build_object(
        'child_id', c.id, 'name', c.name,
        'earned', coalesce((select sum(amount) from points_transactions t where t.child_id = c.id
                  and t.type in ('activity_credit','daily_bonus','achievement_bonus','manual_bonus','correction')
                  and coalesce(t.local_date, t.created_at::date) between p_from and p_to), 0),
        'redeemed', coalesce((select -sum(amount) from points_transactions t where t.child_id = c.id
                  and t.type in ('redemption_debit','redemption_refund')
                  and coalesce(t.local_date, t.created_at::date) between p_from and p_to), 0),
        'approved', (select count(*) from activity_submissions s where s.child_id = c.id and s.status = 'approved'
                  and s.local_date between p_from and p_to),
        'pending', (select count(*) from activity_submissions s where s.child_id = c.id and s.status = 'pending'
                  and s.local_date between p_from and p_to),
        'excused', (select count(*) from activity_instances i where i.child_id = c.id and i.local_date between p_from and p_to),
        'scheduled', (select coalesce(sum(app.day_scheduled_count(c.id, g::date)), 0) from generate_series(p_from, p_to, '1 day') g),
        'completed_scheduled', (select count(distinct (s.activity_id, s.local_date)) from activity_submissions s
                  join activities a on a.id = s.activity_id
                  where s.child_id = c.id and s.status = 'approved' and a.period = 'day' and not a.is_mosque_bonus
                  and s.local_date between p_from and p_to))
        order by c.sort_order, c.created_at)
      from children c where c.family_id = fid and c.status = 'active' and (p_child is null or c.id = p_child)), '[]'),
    'by_category', coalesce((select jsonb_agg(x) from (
        select c.key, c.name, sum(s.points_snapshot) as points, count(*) as approved
        from activity_submissions s join activities a on a.id = s.activity_id
        join activity_categories c on c.id = a.category_id
        where s.family_id = fid and s.status = 'approved' and s.local_date between p_from and p_to
          and (p_child is null or s.child_id = p_child)
        group by c.key, c.name, c.sort_order order by c.sort_order) x), '[]'),
    'top_activities', coalesce((select jsonb_agg(x) from (
        select a.id, a.name, a.icon, count(*) as approved from activity_submissions s join activities a on a.id = s.activity_id
        where s.family_id = fid and s.status = 'approved' and s.local_date between p_from and p_to
          and (p_child is null or s.child_id = p_child)
        group by a.id, a.name, a.icon order by count(*) desc limit 10) x), '[]'),
    'daily', coalesce((select jsonb_agg(x order by x.day) from (
        select g::date as day,
          (select count(*) from activity_submissions s where s.family_id = fid and s.status = 'approved'
             and s.local_date = g::date and (p_child is null or s.child_id = p_child)) as approved,
          coalesce((select sum(t.amount) from points_transactions t where t.family_id = fid and t.amount > 0
             and t.type in ('activity_credit','daily_bonus','achievement_bonus','manual_bonus')
             and t.local_date = g::date and (p_child is null or t.child_id = p_child)), 0) as points
        from generate_series(p_from, p_to, '1 day') g) x), '[]'),
    'redemptions', coalesce((select jsonb_agg(x order by x.requested_at desc) from (
        select r.id, r.child_id, r.reward_name, r.cost, r.status, r.requested_at from reward_redemptions r
        where r.family_id = fid and r.requested_at::date between p_from and p_to
          and (p_child is null or r.child_id = p_child)) x), '[]'));
end $$;

create or replace function public.mark_notifications_read(p_ids uuid[] default null, p_child uuid default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_child is not null then
    perform app.require_child_access(p_child);
    update notifications set read_at = now() where recipient_child_id = p_child and read_at is null
      and (p_ids is null or id = any(p_ids));
  else
    update notifications set read_at = now() where recipient_user_id = auth.uid() and read_at is null
      and (p_ids is null or id = any(p_ids));
  end if;
end $$;

create or replace function public.register_device_token(p_token text)
returns void language sql security definer set search_path = public as $$
  insert into device_tokens(user_id, token) values (auth.uid(), p_token)
  on conflict (token) do update set user_id = excluded.user_id, created_at = now()
$$;

-- ============================================================ export & deletion
create or replace function public.export_family_data()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare fid uuid := app.parent_family();
begin
  perform app.require_parent(fid);
  return jsonb_build_object(
    'exported_at', now(),
    'family', (select to_jsonb(f) from families f where id = fid),
    'settings', (select to_jsonb(s) from family_settings s where family_id = fid),
    'children', (select coalesce(jsonb_agg(to_jsonb(c) - 'pin_hash' - 'pin_failed' - 'pin_locked_until'), '[]') from children c where family_id = fid),
    'activities', (select coalesce(jsonb_agg(to_jsonb(a)), '[]') from activities a where family_id = fid),
    'assignments', (select coalesce(jsonb_agg(to_jsonb(a)), '[]') from activity_assignments a where family_id = fid),
    'submissions', (select coalesce(jsonb_agg(to_jsonb(s)), '[]') from activity_submissions s where family_id = fid),
    'behavior', (select coalesce(jsonb_agg(to_jsonb(b)), '[]') from behavior_assessments b where family_id = fid),
    'rewards', (select coalesce(jsonb_agg(to_jsonb(r)), '[]') from rewards r where family_id = fid),
    'redemptions', (select coalesce(jsonb_agg(to_jsonb(r)), '[]') from reward_redemptions r where family_id = fid),
    'transactions', (select coalesce(jsonb_agg(to_jsonb(t) order by t.created_at), '[]') from points_transactions t where family_id = fid),
    'achievements', (select coalesce(jsonb_agg(to_jsonb(a)), '[]') from child_achievements a where family_id = fid));
end $$;

-- Permanently deletes the family and all its data. Owner only, name must match.
-- The app removes the family's storage objects first.
create or replace function public.delete_family(p_confirm_name text)
returns void language plpgsql security definer set search_path = public as $$
declare fid uuid := app.parent_family();
begin
  perform app.require_owner(fid);
  if (select name from families where id = fid) <> trim(p_confirm_name) then raise exception 'CONFIRMATION_MISMATCH'; end if;
  perform set_config('njoomi.allow_purge', 'on', true);
  insert into audit_logs(family_id, actor, action, entity, entity_id) values (null, auth.uid(), 'family.delete', 'family', fid);
  delete from families where id = fid;
  perform set_config('njoomi.allow_purge', 'off', true);
end $$;
