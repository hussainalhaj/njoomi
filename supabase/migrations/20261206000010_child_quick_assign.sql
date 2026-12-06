-- UAT NJM-033: a new child gets tasks in two taps from their profile.
create or replace function public.assign_activities_to_child(p_child uuid, p_activity_ids uuid[])
returns int language plpgsql security definer set search_path = public as $$
declare fid uuid := app.parent_family(); n int;
begin
  perform app.require_parent(fid);
  if not exists (select 1 from children where id = p_child and family_id = fid) then raise exception 'NOT_FOUND'; end if;
  insert into activity_assignments(family_id, activity_id, child_id, is_active, paused)
    select fid, a.id, p_child, true, false from activities a
    where a.family_id = fid and a.id = any(coalesce(p_activity_ids, '{}')) and a.archived_at is null
  on conflict (activity_id, child_id) do update set is_active = true, paused = false;
  get diagnostics n = row_count;
  perform app.audit(fid, 'activity.assign_child', 'child', p_child, jsonb_build_object('activities', p_activity_ids));
  return n;
end $$;

revoke all on function public.assign_activities_to_child(uuid, uuid[]) from public, anon;
grant execute on function public.assign_activities_to_child(uuid, uuid[]) to authenticated;
