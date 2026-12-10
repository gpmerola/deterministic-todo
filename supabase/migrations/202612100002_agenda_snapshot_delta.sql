-- Build 367: the phone sends its Calendar copy for the web as differences.
-- apply_agenda_snapshot_delta_v1 adds, changes and removes events by
-- instance_key in one transaction, but only when the copy on the server is
-- the one the phone last sent (events_digest, written by the phone with
-- every copy): otherwise it changes nothing and returns false, and the
-- phone replaces the whole copy as before. Additive: one nullable column,
-- replace_agenda_snapshot_v1 also stores the digest (null from older
-- phones, which therefore never match), one new function.
-- Requires 202610040001_agenda_mirror.sql.

alter table public.agenda_snapshots add column if not exists events_digest text;

create or replace function public.replace_agenda_snapshot_v1(snapshot jsonb)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  owner uuid := auth.uid();
begin
  if owner is null then
    raise exception 'not authenticated' using errcode = '42501';
  end if;
  if jsonb_array_length(coalesce(snapshot->'events', '[]'::jsonb)) > 5000 then
    raise exception 'snapshot too large' using errcode = '22023';
  end if;

  delete from public.agenda_events where user_id = owner;

  insert into public.agenda_events (
    user_id, instance_key, calendar_keys, title, location, starts_at, ends_at,
    all_day, start_date, end_date, meeting_provider, meeting_url, time_zone,
    event_zone_times, is_organizer
  )
  select owner, e.instance_key, coalesce(e.calendar_keys, '[]'::jsonb),
    left(e.title, 500), left(e.location, 500), e.starts_at, e.ends_at,
    coalesce(e.all_day, false), e.start_date, e.end_date,
    left(e.meeting_provider, 20), left(e.meeting_url, 2000),
    left(e.time_zone, 64), left(e.event_zone_times, 40),
    coalesce(e.is_organizer, true)
  from jsonb_to_recordset(coalesce(snapshot->'events', '[]'::jsonb)) as e(
    instance_key text, calendar_keys jsonb, title text, location text,
    starts_at timestamptz, ends_at timestamptz, all_day boolean,
    start_date date, end_date date, meeting_provider text, meeting_url text,
    time_zone text, event_zone_times text, is_organizer boolean
  );

  insert into public.agenda_snapshots (
    user_id, device_id, zone_label, window_start, window_end, uploaded_at,
    calendars, task_links, events_digest
  ) values (
    owner,
    left(snapshot->>'device_id', 100),
    left(snapshot->>'zone_label', 100),
    (snapshot->>'window_start')::timestamptz,
    (snapshot->>'window_end')::timestamptz,
    now(),
    coalesce(snapshot->'calendars', '[]'::jsonb),
    coalesce(snapshot->'task_links', '[]'::jsonb),
    left(snapshot->>'events_digest', 64)
  )
  on conflict (user_id) do update set
    device_id = excluded.device_id,
    zone_label = excluded.zone_label,
    window_start = excluded.window_start,
    window_end = excluded.window_end,
    uploaded_at = excluded.uploaded_at,
    calendars = excluded.calendars,
    task_links = excluded.task_links,
    events_digest = excluded.events_digest;
end;
$$;

revoke all on function public.replace_agenda_snapshot_v1(jsonb)
  from public, anon;
grant execute on function public.replace_agenda_snapshot_v1(jsonb)
  to authenticated;

create or replace function public.apply_agenda_snapshot_delta_v1(snapshot jsonb)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  owner uuid := auth.uid();
  current_digest text;
  base text := snapshot->>'base_digest';
begin
  if owner is null then
    raise exception 'not authenticated' using errcode = '42501';
  end if;
  if jsonb_array_length(coalesce(snapshot->'upserts', '[]'::jsonb)) > 5000
      or jsonb_array_length(coalesce(snapshot->'deletes', '[]'::jsonb)) > 5000 then
    raise exception 'delta too large' using errcode = '22023';
  end if;

  select s.events_digest into current_digest
  from public.agenda_snapshots s where s.user_id = owner
  for update;
  if base is null or current_digest is null or current_digest <> base then
    return false;
  end if;

  delete from public.agenda_events
  where user_id = owner
    and instance_key in (
      select jsonb_array_elements_text(coalesce(snapshot->'deletes', '[]'::jsonb)));

  insert into public.agenda_events (
    user_id, instance_key, calendar_keys, title, location, starts_at, ends_at,
    all_day, start_date, end_date, meeting_provider, meeting_url, time_zone,
    event_zone_times, is_organizer
  )
  select owner, e.instance_key, coalesce(e.calendar_keys, '[]'::jsonb),
    left(e.title, 500), left(e.location, 500), e.starts_at, e.ends_at,
    coalesce(e.all_day, false), e.start_date, e.end_date,
    left(e.meeting_provider, 20), left(e.meeting_url, 2000),
    left(e.time_zone, 64), left(e.event_zone_times, 40),
    coalesce(e.is_organizer, true)
  from jsonb_to_recordset(coalesce(snapshot->'upserts', '[]'::jsonb)) as e(
    instance_key text, calendar_keys jsonb, title text, location text,
    starts_at timestamptz, ends_at timestamptz, all_day boolean,
    start_date date, end_date date, meeting_provider text, meeting_url text,
    time_zone text, event_zone_times text, is_organizer boolean
  )
  on conflict (user_id, instance_key) do update set
    calendar_keys = excluded.calendar_keys,
    title = excluded.title,
    location = excluded.location,
    starts_at = excluded.starts_at,
    ends_at = excluded.ends_at,
    all_day = excluded.all_day,
    start_date = excluded.start_date,
    end_date = excluded.end_date,
    meeting_provider = excluded.meeting_provider,
    meeting_url = excluded.meeting_url,
    time_zone = excluded.time_zone,
    event_zone_times = excluded.event_zone_times,
    is_organizer = excluded.is_organizer;

  if (select count(*) from public.agenda_events where user_id = owner) > 5000 then
    raise exception 'snapshot too large' using errcode = '22023';
  end if;

  update public.agenda_snapshots set
    device_id = left(snapshot->>'device_id', 100),
    zone_label = left(snapshot->>'zone_label', 100),
    window_start = (snapshot->>'window_start')::timestamptz,
    window_end = (snapshot->>'window_end')::timestamptz,
    uploaded_at = now(),
    calendars = coalesce(snapshot->'calendars', '[]'::jsonb),
    task_links = coalesce(snapshot->'task_links', '[]'::jsonb),
    events_digest = left(snapshot->>'events_digest', 64)
  where user_id = owner;
  return true;
end;
$$;

revoke all on function public.apply_agenda_snapshot_delta_v1(jsonb)
  from public, anon;
grant execute on function public.apply_agenda_snapshot_delta_v1(jsonb)
  to authenticated;

-- registry: everything above this line is the hashed body.
select public.register_schema_migration(
  '202612100002_agenda_snapshot_delta.sql',
  '73082d42fe9f9dfe02cdf83fdca218a2f655e9ebbf21e0b24f0b1d5a6d4d49ef'
);
