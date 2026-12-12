-- Live updates: stream family data changes to signed-in parents and child devices.
-- Realtime applies each table's existing SELECT (RLS) policy, so nobody receives rows they cannot already read.
do $$
declare t text;
begin
  foreach t in array array['activities','activity_assignments','activity_submissions','points_accounts',
                           'points_transactions','rewards','reward_assignments','reward_redemptions','children','child_goals']
  loop
    if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;
