-- Link a second parent by email.
-- A parent enters the other parent's email; an Edge Function stores the invite through
-- create_parent_email_invite and sends the email. When the invited parent signs in with that
-- email (from the link or by registering normally), accept_my_email_invite joins them to the family.

alter table public.family_invites add column if not exists email text;
create index if not exists family_invites_pending_email
  on public.family_invites (lower(email)) where accepted_at is null and revoked_at is null;

create or replace function public.create_parent_email_invite(p_email text)
returns text language plpgsql security definer set search_path = public, extensions as $$
declare
  fid uuid := app.parent_family();
  e text := lower(trim(coalesce(p_email, '')));
  code text;
begin
  perform app.require_parent(fid);
  if e !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or char_length(e) > 254 then raise exception 'INVALID_EMAIL'; end if;
  if e = lower((select email from auth.users where id = auth.uid())) then raise exception 'SELF_INVITE'; end if;
  if exists (select 1 from family_members m join auth.users u on u.id = m.user_id
             where m.family_id = fid and lower(u.email) = e) then raise exception 'ALREADY_MEMBER'; end if;
  if (select count(*) from family_invites where family_id = fid and email is not null
      and created_at > now() - interval '1 day') >= 10 then raise exception 'RATE_LIMITED'; end if;
  -- One open invite per email per family.
  update family_invites set revoked_at = now()
    where family_id = fid and lower(email) = e and accepted_at is null and revoked_at is null;
  code := upper(substr(translate(encode(gen_random_bytes(12), 'base64'), '+/=0O1IL', 'XYZ23456'), 1, 10));
  insert into family_invites(family_id, code_hash, expires_at, created_by, email)
    values (fid, encode(digest(code, 'sha256'), 'hex'), now() + interval '7 days', auth.uid(), e);
  perform app.audit(fid, 'guardian.invite_email', 'family', fid);
  return code;
end $$;

-- Joins the signed-in parent to the family that invited their email, if any. Returns the family id or null.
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
  perform app.audit(inv.family_id, 'guardian.join', 'family_member', auth.uid());
  perform app.notify_parents(inv.family_id, 'guardian', 'انضم ولي أمر', e || ' أصبح مرتبطاً بالعائلة');
  return inv.family_id;
end $$;

-- Open email invites of the caller's family, for the settings screen.
create or replace function public.list_parent_invites()
returns table (email text, expires_at timestamptz, created_at timestamptz)
language sql security definer set search_path = public as $$
  select i.email, i.expires_at, i.created_at from family_invites i
  where i.family_id = app.parent_family() and app.is_parent(i.family_id)
    and i.email is not null and i.accepted_at is null and i.revoked_at is null and i.expires_at > now()
  order by i.created_at desc;
$$;

create or replace function public.revoke_parent_invite(p_email text)
returns void language plpgsql security definer set search_path = public as $$
declare fid uuid := app.parent_family();
begin
  perform app.require_parent(fid);
  update family_invites set revoked_at = now()
    where family_id = fid and lower(email) = lower(trim(p_email)) and accepted_at is null and revoked_at is null;
end $$;

revoke all on function public.create_parent_email_invite(text), public.accept_my_email_invite(),
  public.list_parent_invites(), public.revoke_parent_invite(text) from public, anon;
grant execute on function public.create_parent_email_invite(text), public.accept_my_email_invite(),
  public.list_parent_invites(), public.revoke_parent_invite(text) to authenticated;
