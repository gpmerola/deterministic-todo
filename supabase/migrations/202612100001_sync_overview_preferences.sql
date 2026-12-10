-- Build 366: the sync overview also says when the user's shared preferences
-- last changed, so a reopening client whose preference cursor is already at
-- that instant skips its separate preference read (one request less per
-- foreground). Same function, same signature and grants: older clients
-- ignore the extra key; clients without this migration read as before.
-- Requires 202610120001_task_fingerprints_v2.sql and
-- 202611300001_user_preferences.sql.

create or replace function public.todo_sync_overview_v2() returns jsonb
language sql stable security invoker set search_path = public as $$
  select jsonb_build_object(
    'schema', 2,
    'tasks', public.todo_task_fingerprints_v2(),
    'projects', (select encode(sha256(convert_to(coalesce(string_agg(
      id::text || ':' || logical_version::text || ':' || device_id::text || ';',
      '' order by id), ''), 'UTF8')), 'hex') from public.projects where user_id = auth.uid()),
    'project_sections', (select encode(sha256(convert_to(coalesce(string_agg(
      id::text || ':' || logical_version::text || ':' || device_id::text || ';',
      '' order by id), ''), 'UTF8')), 'hex') from public.project_sections where user_id = auth.uid()),
    'purged_entities', (select encode(sha256(convert_to(coalesce(string_agg(
      'purged:' || entity_type || ':' || entity_id::text || ';',
      '' order by ('purged:' || entity_type || ':' || entity_id::text) collate "C"), ''), 'UTF8')), 'hex')
      from public.purged_entities where user_id = auth.uid()),
    -- Null when the user has no shared preference yet.
    'preferences_updated_at', (select max(updated_at)
      from public.user_preferences where user_id = auth.uid())
  );
$$;
revoke all on function public.todo_sync_overview_v2() from public, anon;
grant execute on function public.todo_sync_overview_v2() to authenticated;

-- registry: everything above this line is the hashed body.
select public.register_schema_migration(
  '202612100001_sync_overview_preferences.sql',
  '97383862dc794010afd839aef690a0b8d98240d79e1deeafe7720c534e39f444'
);
