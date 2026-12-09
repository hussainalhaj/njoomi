-- NJOOMI 12: freemium.
--  * Free forever: 1 parent, up to 2 children, tasks, prayers, stars, a basic rewards store and 4 badges.
--  * Premium (whole family): unlimited children, a second parent, reward photos, dream goals, weekly reports,
--    all badges, seasonal packs (Ramadan, Eid) and the Ali theme.
--  * Founding families: every family created while the founding offer is open gets Premium free for 90 days.
--  * Payments: Google Play Billing only. Purchases are verified by the verify-purchase edge function, which
--    alone (service role) writes the purchases table and the family's premium_until.
-- Limits are enforced here, server-side, so an old app version cannot bypass them. Downgrading never deletes data:
-- a family that drops back to Free keeps everything it made, it just cannot add more.

-- ------------------------------------------------------------ config
create table if not exists public.billing_config (
  id             boolean primary key default true check (id),
  founding_open  boolean not null default true,     -- set false to end the founding offer for new families
  founding_days  int not null default 90 check (founding_days between 0 and 366),
  free_children  int not null default 2,
  free_parents   int not null default 1
);
insert into public.billing_config default values on conflict do nothing;
alter table public.billing_config enable row level security;
create policy billing_config_read on public.billing_config for select to authenticated using (true);

-- ------------------------------------------------------------ family plan
alter table public.families
  add column if not exists premium_until  timestamptz,
  add column if not exists premium_source text check (premium_source in ('founding','subscription','lifetime','gift')),
  add column if not exists founding       boolean not null default false,
  add column if not exists lifetime       boolean not null default false;

create or replace function app.is_premium(fid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select f.lifetime or coalesce(f.premium_until > now(), false) from families f where f.id = fid), false)
$$;

create or replace function app.require_premium(fid uuid) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if not app.is_premium(fid) then raise exception 'PREMIUM_REQUIRED' using errcode = 'P0001'; end if;
end $$;

-- New families join as founding families while the offer is open.
create or replace function app.tg_family_founding() returns trigger
language plpgsql security definer set search_path = public as $$
declare cfg billing_config;
begin
  select * into cfg from billing_config limit 1;
  if coalesce(cfg.founding_open, false) and cfg.founding_days > 0 then
    new.founding := true;
    new.premium_source := 'founding';
    new.premium_until := now() + make_interval(days => cfg.founding_days);
  end if;
  return new;
end $$;
drop trigger if exists families_founding on public.families;
create trigger families_founding before insert on public.families
  for each row execute function app.tg_family_founding();

-- Families that already exist (the testers) are founding families too: 90 days from today.
update public.families
   set founding = true, premium_source = 'founding', premium_until = now() + interval '90 days'
 where premium_until is null and not lifetime;

-- ------------------------------------------------------------ limits (triggers)
create or replace function app.tg_limit_children() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not app.is_premium(new.family_id)
     and (select count(*) from children where family_id = new.family_id and status = 'active')
         >= (select free_children from billing_config limit 1) then
    raise exception 'PREMIUM_REQUIRED';
  end if;
  return new;
end $$;
drop trigger if exists children_plan_limit on public.children;
create trigger children_plan_limit before insert on public.children
  for each row execute function app.tg_limit_children();

create or replace function app.tg_limit_parents() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.role = 'guardian' and not app.is_premium(new.family_id)
     and (select count(*) from family_members where family_id = new.family_id)
         >= (select free_parents from billing_config limit 1) then
    raise exception 'PREMIUM_REQUIRED';
  end if;
  return new;
end $$;
drop trigger if exists family_members_plan_limit on public.family_members;
create trigger family_members_plan_limit before insert on public.family_members
  for each row execute function app.tg_limit_parents();

-- Inviting a second parent (code or e-mail) is Premium too, so nobody waits on an invite that cannot be accepted.
create or replace function app.tg_limit_invites() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform app.require_premium(new.family_id);
  return new;
end $$;
drop trigger if exists family_invites_plan_limit on public.family_invites;
create trigger family_invites_plan_limit before insert on public.family_invites
  for each row execute function app.tg_limit_invites();

-- Custom reward photos: Premium. Removing a photo is always allowed.
create or replace function app.tg_limit_reward_photo() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.image_path is not null
     and (tg_op = 'INSERT' or new.image_path is distinct from old.image_path) then
    perform app.require_premium(new.family_id);
  end if;
  return new;
end $$;
drop trigger if exists rewards_photo_plan_limit on public.rewards;
create trigger rewards_photo_plan_limit before insert or update of image_path on public.rewards
  for each row execute function app.tg_limit_reward_photo();

-- Dream goals (e.g. the UAE trip): Premium to set; clearing a goal is always allowed (it is a delete).
create or replace function app.tg_limit_goals() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform app.require_premium(new.family_id);
  return new;
end $$;
drop trigger if exists child_goals_plan_limit on public.child_goals;
create trigger child_goals_plan_limit before insert or update on public.child_goals
  for each row execute function app.tg_limit_goals();

-- ------------------------------------------------------------ badges: 4 free, the rest Premium
alter table public.achievement_templates add column if not exists premium boolean not null default true;
alter table public.achievements          add column if not exists premium boolean not null default false;
update public.achievement_templates set premium = key not in ('star_of_day','week_hero','little_reader','first_reward');
update public.achievements a set premium = t.premium from public.achievement_templates t where t.key = a.key;

create or replace function app.tg_achievement_premium() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.premium := coalesce((select premium from achievement_templates where key = new.key), false);
  return new;
end $$;
drop trigger if exists achievements_premium on public.achievements;
create trigger achievements_premium before insert on public.achievements
  for each row execute function app.tg_achievement_premium();

-- Same function as migration 2, plus: Premium badges are only awarded to Premium families.
create or replace function app.evaluate_achievements(cid uuid, d date default null)
returns void language plpgsql security definer set search_path = public as $$
declare
  fid uuid := app.child_family(cid);
  ach public.achievements;
  val int; ca_id uuid;
begin
  if not (select achievements_enabled from public.family_settings where family_id = fid) then return; end if;
  for ach in select * from public.achievements a where a.family_id = fid and a.is_enabled
      and (not a.premium or app.is_premium(fid))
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


-- ------------------------------------------------------------ seasonal packs (Premium)
alter table public.activity_templates add column if not exists pack text;
alter table public.reward_templates   add column if not exists pack text;

insert into public.activity_templates
  (key, category_key, name, icon, kind, default_points, max_per_period, period, school_days_only,
   target_value, target_unit, prayer_key, is_mosque_bonus, sort_order, pack) values
  ('ramadan_fast',     'worship',   'صيام يوم في رمضان',        'moon',    'once_daily', 30, 1, 'day', false, null, null, null, false, 100, 'ramadan'),
  ('ramadan_taraweeh', 'worship',   'صلاة التراويح',            'mosque',  'once_daily', 20, 1, 'day', false, null, null, null, false, 101, 'ramadan'),
  ('ramadan_quran',    'worship',   'قراءة جزء من القرآن',       'quran',   'once_daily', 25, 1, 'day', false, null, null, null, false, 102, 'ramadan'),
  ('ramadan_iftar',    'household', 'المساعدة في تجهيز الإفطار', 'food',    'once_daily', 15, 1, 'day', false, null, null, null, false, 103, 'ramadan'),
  ('ramadan_charity',  'behavior',  'صدقة أو عمل خير',          'heart',   'once_daily', 20, 1, 'day', false, null, null, null, false, 104, 'ramadan'),
  ('eid_prayer',       'worship',   'صلاة العيد',               'mosque',  'one_time',   30, 1, 'total', false, null, null, null, false, 110, 'eid'),
  ('eid_visit',        'behavior',  'زيارة الأهل والأقارب',      'family',  'occasional', 15, 3, 'day', false, null, null, null, false, 111, 'eid'),
  ('eid_greeting',     'behavior',  'تهنئة الكبار بالعيد',        'heart',   'occasional', 10, 5, 'day', false, null, null, null, false, 112, 'eid')
on conflict (key) do nothing;

insert into public.reward_templates (key, name, icon, cost, sort_order, pack) values
  ('ramadan_lantern',  'فانوس رمضان',          'gift',      120, 100, 'ramadan'),
  ('ramadan_suhoor',   'اختيار وجبة السحور',    'food',      150, 101, 'ramadan'),
  ('eid_outfit_pick',  'اختيار ملابس العيد',    'shopping',  300, 110, 'eid'),
  ('eid_eidiya',       'عيدية إضافية',          'cash',      250, 111, 'eid')
on conflict (key) do nothing;

-- Same as migration 3, plus: templates from a seasonal pack need Premium.
create or replace function public.install_templates(p_activity_keys text[], p_reward_keys text[])
returns jsonb language plpgsql security definer set search_path = public as $$
declare fid uuid := app.parent_family(); n_a int; n_r int;
begin
  perform app.require_parent(fid);
  if exists (select 1 from activity_templates where key = any(coalesce(p_activity_keys, '{}')) and pack is not null)
     or exists (select 1 from reward_templates where key = any(coalesce(p_reward_keys, '{}')) and pack is not null) then
    perform app.require_premium(fid);
  end if;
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

-- ------------------------------------------------------------ Ali theme (Premium)
alter table public.family_settings add column if not exists ali_theme boolean not null default true;

-- ------------------------------------------------------------ purchases (Google Play)
create table if not exists public.purchases (
  id             uuid primary key default gen_random_uuid(),
  family_id      uuid not null references public.families(id) on delete cascade,
  user_id        uuid references auth.users(id) on delete set null,
  store          text not null default 'google_play' check (store in ('google_play','app_store')),
  product_id     text not null,
  kind           text not null check (kind in ('subscription','lifetime')),
  purchase_token text not null unique,
  order_id       text,
  state          text not null,
  expires_at     timestamptz,
  auto_renewing  boolean,
  raw            jsonb,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);
create index if not exists purchases_family on public.purchases(family_id);
alter table public.purchases enable row level security;
create policy purchases_parent_read on public.purchases for select to authenticated using (app.is_parent(family_id));
-- No insert/update/delete policies: only the verify-purchase / play-notifications edge functions (service role) write.

-- Recompute a family's plan from its purchases (called by the edge functions after every verification).
create or replace function app.refresh_family_plan(fid uuid) returns void
language plpgsql security definer set search_path = public as $$
declare life boolean; sub_until timestamptz; f families;
begin
  select * into f from families where id = fid for update;
  select bool_or(kind = 'lifetime' and state = 'purchased'),
         max(expires_at) filter (where kind = 'subscription')
    into life, sub_until
    from purchases where family_id = fid;
  life := coalesce(life, false);
  update families set
    lifetime = life,
    premium_source = case when life then 'lifetime'
                          when sub_until is not null and sub_until > coalesce(case when f.premium_source = 'founding' then f.premium_until end, '-infinity')
                            then 'subscription'
                          else premium_source end,
    premium_until = case when life then premium_until
                         when sub_until is null then premium_until
                         when f.premium_source = 'founding' then greatest(f.premium_until, sub_until)
                         else sub_until end
  where id = fid;
end $$;
revoke all on function app.refresh_family_plan(uuid) from public, anon, authenticated;

-- ------------------------------------------------------------ read model for the app
create or replace function public.get_plan()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare fid uuid := app.parent_family(); f families; cfg billing_config;
begin
  perform app.require_parent(fid);
  select * into f from families where id = fid;
  select * into cfg from billing_config limit 1;
  return jsonb_build_object(
    'premium', app.is_premium(fid),
    'source', f.premium_source,
    'premium_until', f.premium_until,
    'lifetime', f.lifetime,
    'founding', f.founding,
    'days_left', case when f.premium_until is null then null
                      else greatest(0, ceil(extract(epoch from (f.premium_until - now())) / 86400))::int end,
    'children', (select count(*) from children where family_id = fid and status = 'active'),
    'parents', (select count(*) from family_members where family_id = fid),
    'free_children', cfg.free_children,
    'free_parents', cfg.free_parents,
    'has_store_purchase', exists (select 1 from purchases p where p.family_id = fid
                                  and (p.kind = 'lifetime' or p.expires_at > now())));
end $$;

-- Called only by the edge functions (service role) after verifying a purchase with Google Play.
create or replace function public.billing_refresh_plan(p_family uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform app.refresh_family_plan(p_family);
end $$;
revoke all on function public.billing_refresh_plan(uuid) from public, anon, authenticated;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    grant execute on function public.billing_refresh_plan(uuid) to service_role;
  end if;
end $$;

-- The child app shows Ali (mascot) when the family is Premium and the Ali theme is on.
create or replace function public.get_child_theme(p_child uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare fid uuid := app.require_child_access(p_child);
begin
  return jsonb_build_object('ali', app.is_premium(fid)
    and coalesce((select ali_theme from family_settings where family_id = fid), true));
end $$;

-- Same as migration 3, plus the Ali theme switch.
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
    ali_theme                 = coalesce((p_patch ->> 'ali_theme')::boolean, ali_theme),
    school_days = case when p_patch ? 'school_days'
      then array(select jsonb_array_elements_text(p_patch -> 'school_days')::int) else school_days end,
    quiet_hours_start = case when p_patch ? 'quiet_hours_start' then (p_patch ->> 'quiet_hours_start')::time else quiet_hours_start end,
    quiet_hours_end   = case when p_patch ? 'quiet_hours_end' then (p_patch ->> 'quiet_hours_end')::time else quiet_hours_end end,
    updated_at = now()
  where family_id = fid;
  perform app.audit(fid, 'settings.update', 'family_settings', fid, p_patch);
end $$;
