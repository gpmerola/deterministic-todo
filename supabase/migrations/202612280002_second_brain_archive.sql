-- Read-only archive of completed tasks for a private Google Doc
-- (docs/architecture/SECOND_BRAIN_LINK.md). One new table and one function:
-- nothing existing changes, and no grant exists until an administrator adds
-- the hash of a random token. Its own token, so that revoking the archive does
-- not stop the hourly copy.
create table if not exists public.second_brain_archive_grants (
  user_id uuid primary key references auth.users(id) on delete cascade,
  token_hash bytea unique not null check (octet_length(token_hash) = 32),
  expires_at timestamptz not null,
  created_at timestamptz not null default now()
);
alter table public.second_brain_archive_grants enable row level security;
revoke all on public.second_brain_archive_grants from public, anon, authenticated;

create or replace function public.second_brain_archive_v1()
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog
as $$
declare
  secret text := current_setting('request.headers', true)::jsonb->>'x-second-brain-archive-token';
  zone constant text := 'Europe/London';
  owner uuid;
  month_end date := date_trunc('month', now() at time zone zone)::date;
  month_start date := (date_trunc('month', now() at time zone zone) - interval '12 months')::date;
  result jsonb;
begin
  if secret is null or secret !~ '^[a-f0-9]{64}$' then
    raise exception 'archive not authorized' using errcode = '42501';
  end if;
  select g.user_id into owner from public.second_brain_archive_grants g
    where g.token_hash = sha256(convert_to(secret, 'UTF8')) and g.expires_at > now();
  if owner is null then
    raise exception 'archive not authorized' using errcode = '42501';
  end if;

  -- Explicit projection: never notes, links, identifiers of accounts or
  -- senders. Civil days in London, whole months only, end excluded.
  with done as (
    select t.id, t.title, t.series_id, t.show_date, t.external_source, p.name as project,
      (to_timestamp(t.created_at / 1000000.0) at time zone zone)::date as created,
      (to_timestamp(t.completed_at / 1000000.0) at time zone zone)::date as completed
    from public.tasks t
    left join public.projects p on p.id = t.project_id and p.user_id = t.user_id
    where t.user_id = owner and t.item_kind = 'task'
      and t.deleted_at is null and t.completed_at is not null
  ), kept as (
    select * from done where completed >= month_start and completed < month_end
  ), moves as (
    -- Receipts name the edited fields, never the values. Older formats have
    -- no schema 2 and are ignored.
    select o.entity_id, count(*)::int as n
    from public.sync_operations o
    where o.user_id = owner
      and o.payload->>'schema' = '2' and o.payload->>'kind' = 'patch'
      and o.payload->'changed_fields' ? 'showDate'
      and o.entity_id in (select k.id from kept k where k.series_id is null)
    group by o.entity_id
  ), entries as (
    select to_char(k.completed, 'YYYY-MM') as month, k.completed as sort_day, k.id as sort_id,
      jsonb_build_object(
        'type', 'task', 'id', k.id, 'month', to_char(k.completed, 'YYYY-MM'),
        'title', k.title, 'project', k.project, 'created', k.created,
        'completed', k.completed, 'planned', k.show_date,
        'date_changes', coalesce(m.n, 0),
        'origin', case when k.external_source = 'agent:AI' then 'AI' else 'utente' end
      ) as item
    from kept k left join moves m on m.entity_id = k.id
    where k.series_id is null
    union all
    -- One line per series and month. No date changes: overdue daily tasks are
    -- moved to today by the app, which is not a choice of the user.
    select to_char(k.completed, 'YYYY-MM'), max(k.completed), k.series_id,
      jsonb_build_object(
        'type', 'series', 'id', k.series_id, 'month', to_char(k.completed, 'YYYY-MM'),
        'title', (array_agg(k.title order by k.completed desc, k.id))[1],
        'project', (array_agg(k.project order by k.completed desc, k.id))[1],
        'completed', max(k.completed), 'count', count(*)::int)
    from kept k where k.series_id is not null
    group by to_char(k.completed, 'YYYY-MM'), k.series_id
  )
  select jsonb_build_object(
    'schema_version', 1, 'exported_at', now(), 'time_zone', zone,
    'from', month_start, 'to', month_end,
    'items', coalesce(jsonb_agg(r.item order by r.month desc, r.sort_day desc, r.sort_id), '[]'::jsonb)
  ) into result from entries r;
  return result;
end;
$$;
revoke all on function public.second_brain_archive_v1() from public, authenticated;
grant execute on function public.second_brain_archive_v1() to anon;

-- registry: everything above this line is the hashed body.
select public.register_schema_migration(
  '202612280002_second_brain_archive.sql',
  'cb0e17e76e1031eac19e7dda483f960efbed66e58f597532da9a22922d667684'
);
