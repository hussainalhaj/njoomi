-- NJOOMI – Migration 4: Row Level Security, privileges and private storage.
-- Clients may READ through RLS. They cannot INSERT/UPDATE/DELETE any table:
-- all writes go through the SECURITY DEFINER RPCs in migration 3.

do $$
declare t text;
begin
  for t in select tablename from pg_tables where schemaname = 'public' loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
  end loop;
end $$;

-- Secrets and internals are never readable by clients.
revoke select on public.pairing_tokens, public.family_invites, public.auth_attempts,
  public.child_unlocks, public.device_tokens from authenticated;
-- PIN hashes are never readable: replace table-level select with column grants.
revoke select on public.children from authenticated;
grant select (id, family_id, name, nickname, birth_date, age, avatar_preset, photo_path, color, ui_mode,
  status, sort_order, created_at) on public.children to authenticated;

-- ---------------------------------------------------------------- policies
create policy families_read on public.families for select to authenticated
  using (app.is_parent(id) or id = app.device_family());

create policy members_read on public.family_members for select to authenticated
  using (app.is_parent(family_id));

create policy settings_read on public.family_settings for select to authenticated
  using (app.is_parent(family_id) or family_id = app.device_family());

create policy holidays_read on public.holidays for select to authenticated
  using (app.is_parent(family_id));

create policy children_read on public.children for select to authenticated
  using (app.is_parent(family_id) or app.child_actor(id));

create policy devices_read on public.child_devices for select to authenticated
  using (app.is_parent(family_id) or user_id = auth.uid());

create policy categories_read on public.activity_categories for select to authenticated
  using (family_id is null or app.is_parent(family_id) or family_id = app.device_family());

create policy activities_read on public.activities for select to authenticated
  using (app.is_parent(family_id) or exists (
    select 1 from public.activity_assignments x where x.activity_id = activities.id and x.child_id in (select app.actor_child_ids())));

create policy assignments_read on public.activity_assignments for select to authenticated
  using (app.is_parent(family_id) or child_id in (select app.actor_child_ids()));

create policy instances_read on public.activity_instances for select to authenticated
  using (app.is_parent(family_id) or child_id in (select app.actor_child_ids()));

create policy submissions_read on public.activity_submissions for select to authenticated
  using (app.is_parent(family_id) or child_id in (select app.actor_child_ids()));

create policy behavior_read on public.behavior_assessments for select to authenticated
  using (app.is_parent(family_id) or child_id in (select app.actor_child_ids()));

create policy rewards_read on public.rewards for select to authenticated
  using (app.is_parent(family_id) or (family_id = app.device_family() and archived_at is null and (all_children
    or exists (select 1 from public.reward_assignments x where x.reward_id = rewards.id
               and x.child_id in (select app.actor_child_ids())))));

create policy reward_assign_read on public.reward_assignments for select to authenticated
  using (app.is_parent(family_id) or child_id in (select app.actor_child_ids()));

create policy redemptions_read on public.reward_redemptions for select to authenticated
  using (app.is_parent(family_id) or child_id in (select app.actor_child_ids()));

create policy accounts_read on public.points_accounts for select to authenticated
  using (app.is_parent(family_id) or child_id in (select app.actor_child_ids()));

create policy reservations_read on public.points_reservations for select to authenticated
  using (app.is_parent(family_id) or child_id in (select app.actor_child_ids()));

create policy tx_read on public.points_transactions for select to authenticated
  using (app.is_parent(family_id) or child_id in (select app.actor_child_ids()));

create policy achievements_read on public.achievements for select to authenticated
  using (app.is_parent(family_id) or family_id = app.device_family());

create policy child_ach_read on public.child_achievements for select to authenticated
  using (app.is_parent(family_id) or child_id in (select app.actor_child_ids()));

create policy goals_read on public.child_goals for select to authenticated
  using (app.is_parent(family_id) or child_id in (select app.actor_child_ids()));

create policy notifications_read on public.notifications for select to authenticated
  using (recipient_user_id = auth.uid() or recipient_child_id in (select app.actor_child_ids()));

create policy audit_read on public.audit_logs for select to authenticated
  using (app.is_owner(family_id));

create policy templates_a_read on public.activity_templates for select to authenticated using (true);
create policy templates_r_read on public.reward_templates for select to authenticated using (true);
create policy templates_ach_read on public.achievement_templates for select to authenticated using (true);

-- ---------------------------------------------------------------- functions
revoke execute on all functions in schema public from public, anon;
grant execute on all functions in schema public to authenticated;
revoke execute on function public.tg_ledger_immutable() from authenticated;

-- ---------------------------------------------------------------- realtime (in-app notifications)
do $$ begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.notifications;
  end if;
end $$;

-- ---------------------------------------------------------------- private storage
-- Bucket "family-media", private. Paths:
--   {family_id}/children/{child_id}/{uuid}.jpg
--   {family_id}/rewards/{uuid}.jpg
--   {family_id}/family/{uuid}.jpg
-- Clients get short-lived signed URLs; RLS below decides who may sign/read.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('family-media', 'family-media', false, 2097152, array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set public = false;

create or replace function app.safe_uuid(t text) returns uuid language plpgsql immutable set search_path = public as $$
begin return t::uuid; exception when others then return null; end $$;
revoke all on function app.safe_uuid(text) from public, anon;
grant execute on function app.safe_uuid(text) to authenticated;

create policy media_read on storage.objects for select to authenticated
  using (bucket_id = 'family-media' and (
    app.is_parent(app.safe_uuid((storage.foldername(name))[1]))
    or (app.safe_uuid((storage.foldername(name))[1]) = app.device_family() and (
         (storage.foldername(name))[2] in ('rewards','family')
         or app.safe_uuid((storage.foldername(name))[3]) in (select app.actor_child_ids())))));

create policy media_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'family-media' and app.is_parent(app.safe_uuid((storage.foldername(name))[1]))
    and (storage.foldername(name))[2] in ('children','rewards','family'));

create policy media_update on storage.objects for update to authenticated
  using (bucket_id = 'family-media' and app.is_parent(app.safe_uuid((storage.foldername(name))[1])));

create policy media_delete on storage.objects for delete to authenticated
  using (bucket_id = 'family-media' and app.is_parent(app.safe_uuid((storage.foldername(name))[1])));
