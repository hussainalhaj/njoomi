-- UAT cycle 2 fixes.
--  NJM-003  account deletion: links to a deleted login become empty instead of blocking the deletion,
--           and a guardian can leave the family before deleting their login.
--  NJM-006  email invites are shown first and joined only after the invited parent taps Accept.
--  NJM-034  a parent removed from a family is told so on their next sign-in.
--  NJM-009/036  a device that failed to pair can discard its temporary login; a family-wide limit on wrong codes.
--  NJM-032  pairing and invite codes use only letters and digits that cannot be confused (no O, 0, I, 1, L).

-- ---------------------------------------------------------------- deleting a login
-- Records keep their history when the parent who created or reviewed them deletes their login.
do $$
declare r record;
begin
  for r in
    select c.conrelid::regclass as tbl, c.conname, a.attname as col
    from pg_constraint c
    join pg_attribute a on a.attrelid = c.conrelid and a.attnum = c.conkey[1]
    where c.contype = 'f' and c.confrelid = 'auth.users'::regclass and c.confdeltype = 'a'
      and c.connamespace = 'public'::regnamespace
  loop
    execute format('alter table %s alter column %I drop not null', r.tbl, r.col);
    execute format('alter table %s drop constraint %I', r.tbl, r.conname);
    execute format('alter table %s add constraint %I foreign key (%I) references auth.users(id) on delete set null',
                   r.tbl, r.conname, r.col);
  end loop;
end $$;

-- A guardian (not the owner) leaves the family.
create or replace function public.leave_family()
returns void language plpgsql security definer set search_path = public as $$
declare m family_members;
begin
  select * into m from family_members where user_id = auth.uid();
  if not found then return; end if;
  if m.role = 'owner' then raise exception 'OWNER_MUST_DELETE_FAMILY'; end if;
  delete from family_members where id = m.id;
  perform app.audit(m.family_id, 'guardian.leave', 'family_member', auth.uid());
end $$;

-- ---------------------------------------------------------------- unambiguous codes
create or replace function app.readable_code(n int)
returns text language sql volatile set search_path = public, extensions as $$
  select string_agg(substr('ABCDEFGHJKMNPQRSTUVWXYZ23456789', 1 + (get_byte(b, i) % 31), 1), '' order by i)
  from (select gen_random_bytes(n) as b) s, generate_series(0, n - 1) as i;
$$;

create or replace function public.create_pairing_code(p_child_ids uuid[], p_label text default null)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare fid uuid := app.parent_family(); code text; exp timestamptz := now() + interval '10 minutes';
begin
  perform app.require_parent(fid);
  if coalesce(cardinality(p_child_ids), 0) = 0 or exists (
      select 1 from unnest(p_child_ids) x where not exists (
        select 1 from children c where c.id = x and c.family_id = fid and c.status = 'active')) then
    raise exception 'INVALID_INPUT'; end if;
  code := app.readable_code(8);
  insert into pairing_tokens(family_id, child_ids, code_hash, device_label, expires_at, created_by)
    values (fid, p_child_ids, encode(digest(code, 'sha256'), 'hex'), p_label, exp, auth.uid());
  perform app.audit(fid, 'device.pairing_code', 'family', fid, jsonb_build_object('children', p_child_ids));
  return jsonb_build_object('code', code, 'expires_at', exp);
end $$;

create or replace function public.create_guardian_invite()
returns text language plpgsql security definer set search_path = public, extensions as $$
declare fid uuid := app.parent_family(); code text;
begin
  perform app.require_owner(fid);
  code := app.readable_code(10);
  insert into family_invites(family_id, code_hash, expires_at, created_by)
    values (fid, encode(digest(code, 'sha256'), 'hex'), now() + interval '72 hours', auth.uid());
  perform app.audit(fid, 'guardian.invite', 'family', fid);
  return code;
end $$;

-- Wrong pairing codes are also limited across all devices, so new temporary logins cannot get around the per-device limit.
create or replace function public.redeem_pairing_code(p_code text, p_label text default null)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare tok pairing_tokens; cid uuid;
begin
  if auth.uid() is null then raise exception 'FORBIDDEN' using errcode = '42501'; end if;
  if exists (select 1 from family_members where user_id = auth.uid()) then raise exception 'PARENT_ACCOUNT'; end if;
  if (select count(*) from auth_attempts where user_id = auth.uid() and kind = 'pairing'
      and created_at > now() - interval '15 minutes') >= 10 then raise exception 'RATE_LIMITED'; end if;
  if (select count(*) from auth_attempts where kind = 'pairing'
      and created_at > now() - interval '1 minute') >= 60 then raise exception 'RATE_LIMITED'; end if;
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

-- A device whose pairing failed removes its own temporary (anonymous) login, so no orphan accounts remain.
create or replace function public.discard_unpaired_device()
returns void language plpgsql security definer set search_path = public, auth as $$
begin
  if auth.uid() is null or not app.is_anon() then return; end if;
  if exists (select 1 from child_devices where user_id = auth.uid()) then return; end if;
  delete from auth_attempts where user_id = auth.uid();
  delete from auth.users where id = auth.uid() and is_anonymous;
end $$;

-- ---------------------------------------------------------------- email invites: show, then accept or decline
create or replace function public.get_my_email_invite()
returns jsonb language plpgsql security definer set search_path = public as $$
declare e text; confirmed boolean; r jsonb;
begin
  if auth.uid() is null or app.is_anon() then return null; end if;
  if exists (select 1 from family_members where user_id = auth.uid()) then return null; end if;
  select lower(email), email_confirmed_at is not null into e, confirmed from auth.users where id = auth.uid();
  if e is null or not confirmed then return null; end if;
  select jsonb_build_object(
           'family_name', f.name,
           'inviter_name', coalesce(nullif(m.display_name, ''), split_part(u.email, '@', 1), 'ولي أمر'),
           'email', e,
           'expires_at', i.expires_at)
    into r
    from family_invites i
    join families f on f.id = i.family_id
    left join family_members m on m.family_id = i.family_id and m.user_id = i.created_by
    left join auth.users u on u.id = i.created_by
    where lower(i.email) = e and i.accepted_at is null and i.revoked_at is null and i.expires_at > now()
    order by i.created_at desc limit 1;
  return r;
end $$;

create or replace function public.decline_my_email_invite()
returns void language plpgsql security definer set search_path = public as $$
declare e text;
begin
  if auth.uid() is null or app.is_anon() then raise exception 'FORBIDDEN' using errcode = '42501'; end if;
  select lower(email) into e from auth.users where id = auth.uid();
  update family_invites set revoked_at = now()
    where lower(email) = e and accepted_at is null and revoked_at is null;
end $$;

-- ---------------------------------------------------------------- removed co-parents are told
create table if not exists public.removal_notices (
  user_id     uuid primary key references auth.users(id) on delete cascade,
  family_name text not null,
  created_at  timestamptz not null default now()
);
alter table public.removal_notices enable row level security;   -- read only through the function below

create or replace function public.remove_guardian(p_user uuid)
returns void language plpgsql security definer set search_path = public as $$
declare fid uuid := app.parent_family(); removed int;
begin
  perform app.require_owner(fid);
  delete from family_members where family_id = fid and user_id = p_user and role = 'guardian';
  get diagnostics removed = row_count;
  if removed > 0 then
    insert into removal_notices(user_id, family_name) values (p_user, (select name from families where id = fid))
      on conflict (user_id) do update set family_name = excluded.family_name, created_at = now();
  end if;
  perform app.audit(fid, 'guardian.remove', 'family_member', p_user);
end $$;

-- Returns the family name once, then forgets it.
create or replace function public.take_removal_notice()
returns text language plpgsql security definer set search_path = public as $$
declare n text;
begin
  delete from removal_notices where user_id = auth.uid() returning family_name into n;
  return n;
end $$;

-- Joining a family clears any old removal notice.
create or replace function public.accept_my_email_invite()
returns uuid language plpgsql security definer set search_path = public as $$
declare inv family_invites; e text; confirmed boolean;
begin
  if auth.uid() is null or app.is_anon() then raise exception 'FORBIDDEN' using errcode = '42501'; end if;
  if exists (select 1 from family_members where user_id = auth.uid()) then return null; end if;
  select lower(email), email_confirmed_at is not null into e, confirmed from auth.users where id = auth.uid();
  if e is null or not confirmed then return null; end if;
  select * into inv from family_invites
    where lower(email) = e and accepted_at is null and revoked_at is null and expires_at > now()
    order by created_at desc limit 1 for update;
  if not found then return null; end if;
  update family_invites set accepted_by = auth.uid(), accepted_at = now() where id = inv.id;
  insert into family_members(family_id, user_id, role, display_name)
    values (inv.family_id, auth.uid(), 'guardian', split_part(e, '@', 1));
  delete from removal_notices where user_id = auth.uid();
  perform app.audit(inv.family_id, 'guardian.join', 'family_member', auth.uid());
  perform app.notify_parents(inv.family_id, 'guardian', 'انضم ولي أمر', e || ' أصبح مرتبطاً بالعائلة');
  return inv.family_id;
end $$;

revoke all on function public.leave_family(), public.discard_unpaired_device(), public.get_my_email_invite(),
  public.decline_my_email_invite(), public.take_removal_notice(), app.readable_code(int) from public, anon;
grant execute on function public.leave_family(), public.discard_unpaired_device(), public.get_my_email_invite(),
  public.decline_my_email_invite(), public.take_removal_notice() to authenticated;
