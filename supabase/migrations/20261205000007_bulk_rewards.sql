-- NJOOMI 07: hide, show or remove several rewards at once from the parent's reward list.

create or replace function public.set_rewards_active(p_ids uuid[], p_active boolean)
returns int language plpgsql security definer set search_path = public as $$
declare fid uuid := app.parent_family(); n int;
begin
  perform app.require_parent(fid);
  update rewards set is_active = p_active
    where family_id = fid and id = any(p_ids) and archived_at is null;
  get diagnostics n = row_count;
  if not p_active then
    delete from child_goals where family_id = fid and reward_id = any(p_ids);
  end if;
  perform app.audit(fid, case when p_active then 'reward.bulk_show' else 'reward.bulk_hide' end, 'reward', null,
    jsonb_build_object('ids', to_jsonb(p_ids)));
  return n;
end $$;

-- Archive = removed from the store; requests already made keep their history.
create or replace function public.archive_rewards(p_ids uuid[])
returns int language plpgsql security definer set search_path = public as $$
declare fid uuid := app.parent_family(); n int;
begin
  perform app.require_parent(fid);
  update rewards set archived_at = now(), is_active = false
    where family_id = fid and id = any(p_ids) and archived_at is null;
  get diagnostics n = row_count;
  delete from child_goals where family_id = fid and reward_id = any(p_ids);
  perform app.audit(fid, 'reward.bulk_archive', 'reward', null, jsonb_build_object('ids', to_jsonb(p_ids)));
  return n;
end $$;

revoke execute on function public.set_rewards_active(uuid[], boolean), public.archive_rewards(uuid[]) from public, anon;
grant execute on function public.set_rewards_active(uuid[], boolean), public.archive_rewards(uuid[]) to authenticated;
