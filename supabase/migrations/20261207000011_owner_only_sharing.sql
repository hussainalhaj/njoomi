-- UAT NJM-037 (product decision): only the family's owner may invite parents or export the family's data.
create or replace function public.create_parent_email_invite(p_email text)
returns text language plpgsql security definer set search_path = public, extensions as $$
declare
  fid uuid := app.parent_family();
  e text := lower(trim(coalesce(p_email, '')));
  code text;
begin
  perform app.require_owner(fid);
  if e !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or char_length(e) > 254 then raise exception 'INVALID_EMAIL'; end if;
  if e = lower((select email from auth.users where id = auth.uid())) then raise exception 'SELF_INVITE'; end if;
  if exists (select 1 from family_members m join auth.users u on u.id = m.user_id
             where m.family_id = fid and lower(u.email) = e) then raise exception 'ALREADY_MEMBER'; end if;
  if (select count(*) from family_invites where family_id = fid and email is not null
      and created_at > now() - interval '1 day') >= 10 then raise exception 'RATE_LIMITED'; end if;
  update family_invites set revoked_at = now()
    where family_id = fid and lower(email) = e and accepted_at is null and revoked_at is null;
  code := app.readable_code(10);
  insert into family_invites(family_id, code_hash, expires_at, created_by, email)
    values (fid, encode(digest(code, 'sha256'), 'hex'), now() + interval '7 days', auth.uid(), e);
  perform app.audit(fid, 'guardian.invite_email', 'family', fid);
  return code;
end $$;

create or replace function public.revoke_parent_invite(p_email text)
returns void language plpgsql security definer set search_path = public as $$
declare fid uuid := app.parent_family();
begin
  perform app.require_owner(fid);
  update family_invites set revoked_at = now()
    where family_id = fid and lower(email) = lower(trim(p_email)) and accepted_at is null and revoked_at is null;
end $$;

do $$
declare def text;
begin
  -- export_family_data: same body, owner check instead of parent check.
  select pg_get_functiondef('public.export_family_data()'::regprocedure) into def;
  if position('app.require_parent(fid)' in def) > 0 then
    execute replace(def, 'app.require_parent(fid)', 'app.require_owner(fid)');
  end if;
end $$;
