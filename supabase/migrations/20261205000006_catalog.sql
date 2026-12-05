-- NJOOMI 06: richer catalog.
--  * activities: monthly frequency, "when it happens" (event) activities counted per day but kept out of
--    the daily completion %, a "with parent's help" flag and a free-text frequency label.
--  * rewards: category, QAR value, pricing mode (cash / non_monetary / fixed) and dream-goal flag.

do $$
declare c record;
begin
  for c in select conname from pg_constraint
           where conrelid = 'public.activities'::regclass and contype = 'c'
             and (pg_get_constraintdef(oid) like '%once_daily%' or pg_get_constraintdef(oid) like '%''total''%')
  loop
    execute format('alter table public.activities drop constraint %I', c.conname);
  end loop;
end $$;

alter table public.activities
  add constraint activities_kind_check check (kind in
    ('once_daily','multi_daily','weekly','monthly','weekdays','one_time','occasional',
     'duration','quantity','evaluated','bonus')),
  add constraint activities_period_check check (period in ('day','week','month','event','total')),
  add column if not exists parent_assisted boolean not null default false,
  add column if not exists frequency_label text check (frequency_label is null or char_length(frequency_label) <= 40);

alter table public.rewards
  add column if not exists category text check (category is null or char_length(category) <= 40),
  add column if not exists value_qar numeric check (value_qar is null or value_qar >= 0),
  add column if not exists pricing_mode text not null default 'fixed' check (pricing_mode in ('cash','non_monetary','fixed')),
  add column if not exists is_savings_goal boolean not null default false;

-- Is submission date sd inside the limit window of an activity with this period, seen from day d?
create or replace function app.in_period(p text, sd date, d date) returns boolean
language sql immutable set search_path = public as $$
  select case p
    when 'day'   then sd = d
    when 'event' then sd = d
    when 'week'  then sd between app.week_start(d) and app.week_start(d) + 6
    when 'month' then date_trunc('month', sd) = date_trunc('month', d)
    else true end
$$;

create or replace function app.period_count(cid uuid, a public.activities, d date) returns int
language sql stable security definer set search_path = public as $$
  select count(*)::int from public.activity_submissions s
  where s.child_id = cid and s.activity_id = a.id and s.status in ('pending','approved')
    and app.in_period(a.period, s.local_date, d)
$$;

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
        'parent_assisted', a.parent_assisted, 'frequency_label', a.frequency_label,
        'rating_points', a.rating_points,
        'day_status', app.day_status(p_child, a.id, d),
        'approved', (select count(*) from activity_submissions s where s.child_id = p_child and s.activity_id = a.id
                      and s.status = 'approved' and app.in_period(a.period, s.local_date, d)),
        'pending', (select count(*) from activity_submissions s where s.child_id = p_child and s.activity_id = a.id
                      and s.status = 'pending' and app.in_period(a.period, s.local_date, d)),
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
      reminder_time, prayer_key, is_mosque_bonus, is_active, sort_order, parent_assisted, frequency_label)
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
      coalesce((p_data ->> 'sort_order')::int, 0), coalesce((p_data ->> 'parent_assisted')::boolean, false),
      nullif(trim(p_data ->> 'frequency_label'), ''))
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
      parent_assisted = coalesce((p_data ->> 'parent_assisted')::boolean, parent_assisted),
      frequency_label = case when p_data ? 'frequency_label' then nullif(trim(p_data ->> 'frequency_label'), '') else frequency_label end,
      updated_at = now()
    where id = p_id and family_id = fid returning id into aid;
    if aid is null then raise exception 'NOT_FOUND'; end if;
  end if;
  perform app.audit(fid, case when p_id is null then 'activity.create' else 'activity.update' end, 'activity', aid, p_data);
  return aid;
end $$;

create or replace function public.upsert_reward(p_id uuid, p_data jsonb)
returns uuid language plpgsql security definer set search_path = public as $$
declare fid uuid := app.parent_family(); rid uuid;
begin
  perform app.require_parent(fid);
  if p_data ? 'image_path' and p_data ->> 'image_path' is not null
     and not (p_data ->> 'image_path' like fid || '/rewards/%') then raise exception 'INVALID_INPUT'; end if;
  if p_id is null then
    insert into rewards(family_id, name, description, icon, image_path, cost, all_children, inventory, max_per_child,
      available_from, available_to, requires_approval, fulfillment_note, is_active, sort_order,
      category, value_qar, pricing_mode, is_savings_goal)
    values (fid, trim(p_data ->> 'name'), p_data ->> 'description', coalesce(p_data ->> 'icon', 'gift'),
      p_data ->> 'image_path', (p_data ->> 'cost')::int, coalesce((p_data ->> 'all_children')::boolean, true),
      (p_data ->> 'inventory')::int, (p_data ->> 'max_per_child')::int, (p_data ->> 'available_from')::date,
      (p_data ->> 'available_to')::date, coalesce((p_data ->> 'requires_approval')::boolean, true),
      p_data ->> 'fulfillment_note', coalesce((p_data ->> 'is_active')::boolean, true),
      coalesce((p_data ->> 'sort_order')::int, 0), nullif(trim(p_data ->> 'category'), ''),
      (p_data ->> 'value_qar')::numeric, coalesce(p_data ->> 'pricing_mode', 'fixed'),
      coalesce((p_data ->> 'is_savings_goal')::boolean, false))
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
      sort_order = coalesce((p_data ->> 'sort_order')::int, sort_order),
      category = case when p_data ? 'category' then nullif(trim(p_data ->> 'category'), '') else category end,
      value_qar = case when p_data ? 'value_qar' then (p_data ->> 'value_qar')::numeric else value_qar end,
      pricing_mode = coalesce(p_data ->> 'pricing_mode', pricing_mode),
      is_savings_goal = coalesce((p_data ->> 'is_savings_goal')::boolean, is_savings_goal)
    where id = p_id and family_id = fid returning id into rid;
    if rid is null then raise exception 'NOT_FOUND'; end if;
  end if;
  perform app.audit(fid, case when p_id is null then 'reward.create' else 'reward.update' end, 'reward', rid, p_data);
  return rid;
end $$;

grant execute on function app.in_period(text, date, date) to authenticated;
