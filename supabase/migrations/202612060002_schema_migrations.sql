-- Registry of applied migrations (build 358). Additive only: one table, three
-- functions, nothing existing altered or dropped.
--
-- Until now nothing on the server said which files of supabase/migrations
-- had been applied: the only record was prose in STATUS.md. From this file on
-- every migration ends with a call to register_schema_migration, and the app
-- (Salute dati) and tools/supabase_migrations.py compare the list returned by
-- list_schema_migrations_v1 with the repository.
--
-- `sha256` is the SHA-256 of the migration body: the file up to its
-- registration footer, or the whole file for the migrations older than this
-- registry, where it equals `shasum -a 256 <file>`.
create table public.schema_migrations (
  name text primary key check (name ~ '^[0-9]{12}_[a-z0-9_]+[.]sql$'),
  sha256 text not null check (sha256 ~ '^[0-9a-f]{64}$'),
  -- For retroactive rows this is when the registry was installed, not when
  -- the migration ran: the real dates are in STATUS.md and its archives.
  applied_at timestamptz not null default clock_timestamp(),
  retroactive boolean not null default false
);

-- No policy: clients never read or write the table directly.
alter table public.schema_migrations enable row level security;
revoke all on public.schema_migrations from public, anon, authenticated;

-- Used only while this file runs, then by nobody: it is not granted.
create function public.schema_migrations_has_function(function_name text)
returns boolean
language sql
stable
set search_path = public
as $$
  select exists (
    select 1 from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname = function_name
  );
$$;

-- Called at the end of every later migration, by the role that applies it.
-- Applying the same file twice is harmless; a different content under a
-- name already registered is refused, because applied files are immutable.
create function public.register_schema_migration(
  migration_name text,
  migration_sha256 text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  known text;
begin
  select sha256 into known
  from public.schema_migrations
  where name = migration_name;
  if known is null then
    insert into public.schema_migrations (name, sha256)
    values (migration_name, migration_sha256);
  elsif known <> migration_sha256 then
    raise exception 'migration % is already registered with different content',
      migration_name using errcode = '23505';
  end if;
end;
$$;

-- Read-only list for signed-in clients. Names and hashes of SQL files are
-- not personal data and are the same for every user.
create function public.list_schema_migrations_v1()
returns table (
  name text,
  sha256 text,
  applied_at timestamptz,
  retroactive boolean
)
language sql
stable
security definer
set search_path = public
as $$
  select m.name, m.sha256, m.applied_at, m.retroactive
  from public.schema_migrations m
  where auth.uid() is not null
  order by m.name;
$$;

revoke all on function public.schema_migrations_has_function(text)
  from public, anon, authenticated;
revoke all on function public.register_schema_migration(text, text)
  from public, anon, authenticated;
revoke all on function public.list_schema_migrations_v1()
  from public, anon;
grant execute on function public.list_schema_migrations_v1() to authenticated;

-- Retroactive rows. Each earlier migration is recorded only if an object it
-- created is really there, so the registry states what the database
-- contains, not what the documentation remembers. A migration that is not
-- found is simply left out and shows up as missing in Salute dati.
do $$
begin
  if to_regclass('public.tasks') is not null and to_regclass('public.sync_operations') is not null then
    insert into public.schema_migrations (name, sha256, retroactive)
    values ('202608040001_initial.sql',
      '89bc92503ef02d8f7cc0646b6322428d994f21a8158dd2f8cb43a3a0758c1327', true);
  end if;
  if to_regclass('public.projects') is not null and to_regclass('public.project_sections') is not null then
    insert into public.schema_migrations (name, sha256, retroactive)
    values ('202608040002_todoist_import.sql',
      '8bb0adecd00c95be717e0d9d34ab1f12ddddae7a6a378df799bd81e6420c372b', true);
  end if;
  if exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'tasks') then
    insert into public.schema_migrations (name, sha256, retroactive)
    values ('202608050001_realtime_sync.sql',
      'a0c955381681a898011b5f04505f258ebf4c673b08bde2e400a57e0c99a92c64', true);
  end if;
  if to_regclass('public.tasks_item_kind_order_idx') is not null then
    insert into public.schema_migrations (name, sha256, retroactive)
    values ('202608080001_references.sql',
      '20b01ae635ddb6805928c88c4200ac1fe0493ab246718be3c93b187ac7127b83', true);
  end if;
  if public.schema_migrations_has_function('purge_trash') then
    insert into public.schema_migrations (name, sha256, retroactive)
    values ('202608310001_purge_trash.sql',
      'c699aa586c91b2c2c10da7dad7d9db1e8e9a9447d0093326981dc51f5836aa31', true);
  end if;
  if to_regclass('public.purged_entities') is not null and public.schema_migrations_has_function('purge_trash_v2') then
    insert into public.schema_migrations (name, sha256, retroactive)
    values ('202609110001_safe_purge.sql',
      '16746f6fb8605e1b166bf51ec6c7372eba4a499a12e3f0c0af93aa0abc46bb71', true);
  end if;
  -- Nested: no privilege lookup on a table that is not there.
  if to_regclass('public.purged_entities') is not null then
    if not has_table_privilege('authenticated', 'public.purged_entities', 'TRUNCATE') then
      insert into public.schema_migrations (name, sha256, retroactive)
      values ('202609110002_ledger_privileges.sql',
      '77075e62d976e5776c143da4622efff9bf064ee35eb8449d5bda99a269f4570a', true);
    end if;
  end if;
  if public.schema_migrations_has_function('todo_task_fingerprints_v1') then
    insert into public.schema_migrations (name, sha256, retroactive)
    values ('202609110003_task_fingerprints.sql',
      'f273fc3474c226447f40f6eaa8b6a7d0526db3260b0292cad1d2aeaed6f541b0', true);
  end if;
  if public.schema_migrations_has_function('todo_sync_overview_v1') then
    insert into public.schema_migrations (name, sha256, retroactive)
    values ('202609110004_sync_overview.sql',
      '447163b1693e39d7238c70a1f58482b8d9a3c18f4b9f3b0ec3c066a84d3beb4a', true);
  end if;
  if to_regclass('public.agenda_snapshots') is not null then
    insert into public.schema_migrations (name, sha256, retroactive)
    values ('202610040001_agenda_mirror.sql',
      '3e3f5390377376e1e8031ba473ca69ca45c8696d78f8917fd6c257ad23fc1e74', true);
  end if;
  if to_regclass('public.agenda_requests') is not null then
    insert into public.schema_migrations (name, sha256, retroactive)
    values ('202610050001_agenda_requests.sql',
      'cdb7281609342be3d2fb7b7e2cc6aed3d5fe447da0e0992a7b9b12e9d7937d4f', true);
  end if;
  if to_regclass('public.agenda_backups') is not null then
    insert into public.schema_migrations (name, sha256, retroactive)
    values ('202610050002_agenda_backup.sql',
      '3334fe021266cb8b79b035293c73fab763f7d91112b7d1c92626cb5c80e6ee1b', true);
  end if;
  if to_regclass('public.second_brain_export_grants') is not null then
    insert into public.schema_migrations (name, sha256, retroactive)
    values ('202610060001_second_brain_export.sql',
      'aad67b559afcd0ba0a7f4afd38e57f73fa3f63e715d32fa45f28df3bf6eb4360', true);
  end if;
  if public.schema_migrations_has_function('todo_task_fingerprints_v2') then
    insert into public.schema_migrations (name, sha256, retroactive)
    values ('202610120001_task_fingerprints_v2.sql',
      '8347882ccec10e6952ba119c126c4186406b75f15e5adc56fbb0776692ee8cc6', true);
  end if;
  if to_regclass('public.todo_cloud_backups') is not null then
    insert into public.schema_migrations (name, sha256, retroactive)
    values ('202611190001_todo_cloud_backups.sql',
      'e6590e8797bf091efd5b677598040cdaca25aa9ebca3a4a9f7834d04905fedc6', true);
  end if;
  if to_regclass('public.user_preferences') is not null then
    insert into public.schema_migrations (name, sha256, retroactive)
    values ('202611300001_user_preferences.sql',
      '9752dc3234ae97c766743c9f1636e3b04159d167644ad070e4ea26daf6302a47', true);
  end if;
  if to_regclass('public.agent_api_tokens') is not null then
    insert into public.schema_migrations (name, sha256, retroactive)
    values ('202612040001_agent_api.sql',
      'ae2b08eb3e04a306a334c0697fb3c019728d33678a758980ce1dbf7373a07cee', true);
  end if;
  if public.schema_migrations_has_function('save_todo_cloud_backup_v2') then
    insert into public.schema_migrations (name, sha256, retroactive)
    values ('202612060001_todo_cloud_backup_tiers.sql',
      '98e873cc188c4a484702eee0881667d220684310022d516b85995480470699fd', true);
  end if;
end $$;

-- registry: everything above this line is the hashed body.
select public.register_schema_migration(
  '202612060002_schema_migrations.sql',
  '43e9c8f0aca148d2acd16aca70c6d0e890398a11835ff6a4f7b64aa8b2e32e0c'
);
