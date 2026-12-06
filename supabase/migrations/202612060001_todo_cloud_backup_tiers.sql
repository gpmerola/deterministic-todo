-- Tiered retention for the daily cloud backup (build 357). Additive only: one
-- new function; the table, its policies and save_todo_cloud_backup_v1 are
-- left exactly as they are, so a client that still calls v1 keeps working and
-- a client that calls v2 before this file is applied falls back to v1.
--
-- v1 kept the newest 14 copies: about two weeks of history. v2 keeps, per
-- user, the newest copy of
--   * each of the 7 most recent UTC days that have a copy,
--   * each of the 4 most recent ISO weeks that have a copy,
--   * each of the 6 most recent months that have a copy,
-- at most 17 rows and usually about 14, reaching back six months. Buckets are
-- counted among the days, weeks and months that actually have a copy, so a
-- phone left unused for a long time never loses its history. Like v1 it
-- removes only rows of this table and of the calling user, never Todo data.
create function public.save_todo_cloud_backup_v2(
  backup_content text,
  backup_hash text,
  backup_encoding text,
  backup_size integer,
  backup_device text
)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  owner uuid := auth.uid();
  latest_hash text;
begin
  if owner is null then
    raise exception 'not authenticated' using errcode = '42501';
  end if;
  if backup_hash is null or backup_hash !~ '^[0-9a-f]{64}$'
      or backup_encoding is distinct from 'gzip-base64'
      or backup_size is null or backup_size <= 0
      or backup_device is null or length(backup_device) > 128
      or backup_content is null or length(backup_content) = 0 then
    raise exception 'invalid backup' using errcode = '22023';
  end if;
  if octet_length(backup_content) > 20000000 then
    raise exception 'backup too large' using errcode = '22023';
  end if;

  -- Same lock as v1: a phone on v1 and one on v2 never interleave a prune.
  perform pg_advisory_xact_lock(hashtext('todo_cloud_backups:' || owner::text));

  select content_hash into latest_hash
  from public.todo_cloud_backups
  where user_id = owner
  order by seq desc
  limit 1;

  if latest_hash = backup_hash then
    return 'unchanged';
  end if;

  insert into public.todo_cloud_backups
    (user_id, device_id, content_hash, encoding, size_bytes, content)
  values
    (owner, backup_device, backup_hash, backup_encoding, backup_size,
     backup_content);

  with mine as (
    select id, seq,
      (saved_at at time zone 'UTC')::date as day,
      date_trunc('week', saved_at at time zone 'UTC') as week,
      date_trunc('month', saved_at at time zone 'UTC') as month
    from public.todo_cloud_backups
    where user_id = owner
  ),
  -- Newest copy of each bucket, then the most recent buckets only.
  daily as (
    select id from (
      select distinct on (day) id, day from mine order by day desc, seq desc
    ) newest order by day desc limit 7
  ),
  weekly as (
    select id from (
      select distinct on (week) id, week from mine order by week desc, seq desc
    ) newest order by week desc limit 4
  ),
  monthly as (
    select id from (
      select distinct on (month) id, month from mine
      order by month desc, seq desc
    ) newest order by month desc limit 6
  )
  delete from public.todo_cloud_backups
  where user_id = owner
    and id not in (
      select id from daily
      union select id from weekly
      union select id from monthly
    );

  return 'saved';
end;
$$;

revoke all on function public.save_todo_cloud_backup_v2(text, text, text, integer, text)
  from public, anon;
grant execute on function public.save_todo_cloud_backup_v2(text, text, text, integer, text)
  to authenticated;
