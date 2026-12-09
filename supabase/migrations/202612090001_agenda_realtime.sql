-- Build 363: the web Calendar updates by itself while it is open. A new copy
-- from the phone (agenda_snapshots, one row per user, written by
-- replace_agenda_snapshot_v1) and the state of web requests
-- (agenda_requests) reach the browser through Realtime. RLS still limits
-- each event to its owner; agenda_events stays out (the browser re-reads it).
do $$
begin
  alter publication supabase_realtime add table public.agenda_snapshots;
exception
  when duplicate_object or undefined_object then null;
end $$;

do $$
begin
  alter publication supabase_realtime add table public.agenda_requests;
exception
  when duplicate_object or undefined_object then null;
end $$;

-- registry: everything above this line is the hashed body.
select public.register_schema_migration(
  '202612090001_agenda_realtime.sql',
  'f5b20672a93c90ddc71aaffb3dcfbabc0446380adde3c155e3a1b7dfab66d538'
);
