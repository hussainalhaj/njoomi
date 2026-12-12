-- Tell a child when a parent gives them a new activity. Several assignments made together
-- (setup wizard, "assign to all") produce one notification, not one per activity.
create or replace function app.tg_notify_new_assignment()
returns trigger language plpgsql security definer set search_path = public as $$
declare aname text;
begin
  if coalesce(new.is_active, true) is not true then return new; end if;
  if exists (select 1 from notifications n where n.recipient_child_id = new.child_id and n.kind = 'new_activity'
             and n.created_at > now() - interval '2 minutes') then
    return new;
  end if;
  select name into aname from activities where id = new.activity_id and archived_at is null and is_active;
  if aname is null then return new; end if;
  perform app.notify_child(new.child_id, 'new_activity', 'مهمة جديدة ⭐',
    'أضاف ولي أمرك مهمة جديدة: «' || aname || '».', jsonb_build_object('activity_id', new.activity_id));
  return new;
end $$;

create trigger activity_assignments_notify after insert on public.activity_assignments
  for each row execute function app.tg_notify_new_assignment();
