-- API per agenti esterni (ChatGPT/Dot, Claude, script). Vedi
-- docs/architecture/AGENT_API.md.
--
-- Nessun client dell'app né anon/authenticated può usare queste funzioni:
-- le chiama solo la Edge Function `todo-agent-api` con la service role, dopo
-- aver verificato il token dell'agente. I token si emettono e revocano solo
-- dal SQL Editor (ruolo postgres). Il server conserva solo SHA-256 del token.
-- Il registro non contiene titoli né note: solo azione, id, campi toccati,
-- date e orari.

create table public.agent_api_tokens (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  label text not null check (label ~ '^[A-Za-z0-9 _.-]{1,60}$'),
  token_hash bytea unique not null check (octet_length(token_hash) = 32),
  scopes text[] not null check (
    cardinality(scopes) > 0 and scopes <@ array[
      'tasks:read', 'tasks:write', 'calendar:read', 'calendar:write',
      'semble:read', 'semble:write'
    ]::text[]
  ),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  revoked_at timestamptz,
  last_used_at timestamptz,
  unique (user_id, label)
);

create table public.agent_api_audit (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  token_id uuid references public.agent_api_tokens(id) on delete set null,
  token_label text,
  at timestamptz not null default now(),
  action text not null check (length(action) <= 60),
  target text check (length(target) <= 200),
  detail jsonb not null default '{}'::jsonb
    check (jsonb_typeof(detail) = 'object' and pg_column_size(detail) <= 2048),
  ok boolean not null default true
);

create index agent_api_audit_user_at_idx on public.agent_api_audit (user_id, at desc);
create index agent_api_audit_token_at_idx on public.agent_api_audit (token_id, at desc);

alter table public.agent_api_tokens enable row level security;
alter table public.agent_api_audit enable row level security;
revoke all on public.agent_api_tokens, public.agent_api_audit
  from public, anon, authenticated;
-- The owner may read the log from the app or the dashboard later on.
grant select on public.agent_api_audit to authenticated;
create policy "agent_api_audit_select_own" on public.agent_api_audit
  for select using (auth.uid() = user_id);

-- Token: 'tda_' + 64 hex characters (two random UUIDs, 244 random bits).
-- Returns token id, owner, label and scopes; raises when not valid.
create function public.agent_api_authenticate_v1(secret text)
returns table (token_id uuid, user_id uuid, label text, scopes text[])
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  found_token public.agent_api_tokens;
begin
  if secret is null or secret !~ '^tda_[a-f0-9]{64}$' then
    raise exception 'agent token not authorized' using errcode = '42501';
  end if;
  select * into found_token from public.agent_api_tokens t
    where t.token_hash = sha256(convert_to(secret, 'UTF8'))
      and t.revoked_at is null and t.expires_at > now();
  if found_token.id is null then
    raise exception 'agent token not authorized' using errcode = '42501';
  end if;
  -- At most one write per minute to the token row.
  update public.agent_api_tokens set last_used_at = now()
    where id = found_token.id
      and (last_used_at is null or last_used_at < now() - interval '1 minute');
  return query select found_token.id, found_token.user_id, found_token.label,
    found_token.scopes;
end;
$$;

-- Records one action and enforces the budget of 300 recorded actions per
-- token per hour (reads included). The Edge Function records a write to
-- Google or Semble before sending it ('….request') and then its outcome.
create function public.agent_api_log_v1(
  p_token_id uuid,
  p_action text,
  p_target text default null,
  p_detail jsonb default '{}'::jsonb,
  p_ok boolean default true,
  p_check_budget boolean default true
)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  token public.agent_api_tokens;
begin
  select * into token from public.agent_api_tokens where id = p_token_id;
  if token.id is null then
    raise exception 'agent token not authorized' using errcode = '42501';
  end if;
  if p_check_budget and (select count(*) from public.agent_api_audit a
      where a.token_id = p_token_id and a.at > now() - interval '1 hour'
        ) >= 300 then
    raise exception 'agent write budget exceeded' using errcode = '54000';
  end if;
  insert into public.agent_api_audit (user_id, token_id, token_label, action, target, detail, ok)
  values (token.user_id, token.id, token.label, p_action, left(p_target, 200),
    coalesce(p_detail, '{}'::jsonb), coalesce(p_ok, true));
end;
$$;

-- Tasks and projects, without notes, history or sync metadata.
create function public.agent_api_tasks_v1(
  owner uuid,
  include_completed boolean default false,
  from_date text default null,
  to_date text default null,
  project uuid default null,
  search text default null,
  max_count integer default 200
)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare
  result jsonb;
begin
  if from_date is not null and from_date !~ '^\d{4}-\d{2}-\d{2}$'
     or to_date is not null and to_date !~ '^\d{4}-\d{2}-\d{2}$' then
    raise exception 'invalid date' using errcode = '22007';
  end if;
  select jsonb_build_object(
    'tasks', coalesce((select jsonb_agg(row_to_json(x)::jsonb) from (
      select t.id, t.title, t.status, t.show_date, t.priority, t.project_id,
        t.section_id, t.item_kind, (t.recurrence is not null) as recurring,
        (t.notes is not null and length(t.notes) > 0) as has_notes,
        case when t.completed_at is null then null
          else to_char(to_timestamp(t.completed_at / 1000000.0) at time zone 'UTC',
            'YYYY-MM-DD"T"HH24:MI:SS"Z"') end as completed_at
      from public.tasks t
      where t.user_id = owner and t.deleted_at is null
        and (include_completed or (t.completed_at is null and t.status <> 'completed'))
        and (from_date is null or t.show_date >= from_date)
        and (to_date is null or t.show_date <= to_date)
        and (project is null or t.project_id = project)
        and (search is null or strpos(lower(t.title), lower(search)) > 0)
      order by t.show_date nulls last, t.position, t.id
      limit greatest(1, least(coalesce(max_count, 200), 500))
    ) x), '[]'::jsonb),
    'projects', coalesce((select jsonb_agg(jsonb_build_object(
        'id', p.id, 'name', p.name, 'parent_id', p.parent_id,
        'sections', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name)
          order by s.position, s.id) from public.project_sections s
          where s.user_id = owner and s.project_id = p.id and not s.is_archived), '[]'::jsonb))
        order by p.position, p.id)
      from public.projects p where p.user_id = owner and not p.is_archived), '[]'::jsonb)
  ) into result;
  return result;
end;
$$;

-- One task write. Each write is a new Lamport version above every version
-- of the owner, with the token id as device: phone and web pull it like a
-- change from another device (Realtime, then fingerprints). Recurring tasks
-- keep their rules in the app: here only title, notes, priority and project
-- may change.
create function public.agent_api_task_write_v1(
  p_token_id uuid,
  op text,
  task_id uuid default null,
  fields jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  token public.agent_api_tokens;
  owner uuid;
  current_task public.tasks;
  now_us bigint := (extract(epoch from clock_timestamp()) * 1000000)::bigint;
  today text := to_char((now() at time zone 'Europe/London')::date, 'YYYY-MM-DD');
  next_version bigint;
  new_id uuid;
  v_title text;
  v_notes text;
  v_date text;
  v_priority integer;
  v_project uuid;
  v_section uuid;
  touched text[] := array[]::text[];
  f text;
begin
  select * into token from public.agent_api_tokens t
    where t.id = p_token_id and t.revoked_at is null and t.expires_at > now();
  if token.id is null or not ('tasks:write' = any(token.scopes)) then
    raise exception 'agent token not authorized' using errcode = '42501';
  end if;
  owner := token.user_id;
  fields := coalesce(fields, '{}'::jsonb);
  if jsonb_typeof(fields) <> 'object' then
    raise exception 'fields must be an object' using errcode = '22023';
  end if;
  for f in select jsonb_object_keys(fields) loop
    if f not in ('title', 'notes', 'show_date', 'priority', 'project_id', 'section_id') then
      raise exception 'field not allowed: %', f using errcode = '22023';
    end if;
    touched := touched || f;
  end loop;

  if fields ? 'title' then
    v_title := btrim(fields->>'title');
    if v_title is null or length(v_title) = 0 or length(v_title) > 500 then
      raise exception 'title must be 1-500 characters' using errcode = '22023';
    end if;
  end if;
  if fields ? 'notes' then
    v_notes := nullif(fields->>'notes', '');
    if length(v_notes) > 4000 then
      raise exception 'notes too long' using errcode = '22023';
    end if;
  end if;
  if fields ? 'show_date' then
    v_date := fields->>'show_date';
    if v_date is not null and (v_date !~ '^\d{4}-\d{2}-\d{2}$'
        or to_char(v_date::date, 'YYYY-MM-DD') <> v_date) then
      raise exception 'show_date must be YYYY-MM-DD or null' using errcode = '22007';
    end if;
  end if;
  if fields ? 'priority' then
    v_priority := (fields->>'priority')::integer;
    if v_priority is null or v_priority not between 1 and 4 then
      raise exception 'priority must be 1-4' using errcode = '22023';
    end if;
  end if;
  if fields ? 'project_id' then
    v_project := (fields->>'project_id')::uuid;
    if v_project is not null and not exists (select 1 from public.projects p
        where p.id = v_project and p.user_id = owner and not p.is_archived) then
      raise exception 'unknown project' using errcode = '22023';
    end if;
  end if;
  if fields ? 'section_id' then
    v_section := (fields->>'section_id')::uuid;
  end if;

  perform pg_advisory_xact_lock(hashtext('agent_api_tasks:' || owner::text));
  select coalesce(max(t.logical_version), 0) + 1 into next_version
    from public.tasks t where t.user_id = owner;

  if op = 'create' then
    if v_title is null then
      raise exception 'title is required' using errcode = '22023';
    end if;
    if v_section is not null and not exists (select 1 from public.project_sections s
        where s.id = v_section and s.user_id = owner and s.project_id = v_project
          and not s.is_archived) then
      raise exception 'unknown section for this project' using errcode = '22023';
    end if;
    new_id := gen_random_uuid();
    insert into public.tasks (
      id, user_id, title, notes, item_kind, status, show_date, priority,
      project_id, section_id, position, created_at, updated_at,
      logical_version, device_id
    ) values (
      new_id, owner, v_title, v_notes, 'task',
      case when v_date is null then 'inbox' when v_date <= today then 'available'
        else 'scheduled' end,
      v_date, coalesce(v_priority, 1), v_project, v_section,
      coalesce((select max(t.position) from public.tasks t where t.user_id = owner), 0) + 1024,
      now_us, now_us, next_version, token.id
    );
    perform public.agent_api_log_v1(token.id, 'task.create', new_id::text,
      jsonb_build_object('fields', to_jsonb(touched)));
    return jsonb_build_object('id', new_id, 'version', next_version);
  end if;

  if task_id is null then
    raise exception 'task_id is required' using errcode = '22023';
  end if;
  select * into current_task from public.tasks t
    where t.id = task_id and t.user_id = owner for update;
  if current_task.id is null then
    raise exception 'unknown task' using errcode = 'P0002';
  end if;

  if op = 'update' then
    if cardinality(touched) = 0 then
      raise exception 'nothing to update' using errcode = '22023';
    end if;
    if current_task.deleted_at is not null or current_task.completed_at is not null then
      raise exception 'task is deleted or completed' using errcode = '55000';
    end if;
    if current_task.recurrence is not null and fields ? 'show_date' then
      raise exception 'recurring task: change its date in the app' using errcode = '55000';
    end if;
    if fields ? 'project_id' and not fields ? 'section_id' then
      v_section := null;
      touched := touched || 'section_id';
    end if;
    if fields ? 'section_id' or fields ? 'project_id' then
      if v_section is not null and not exists (select 1 from public.project_sections s
          where s.id = v_section and s.user_id = owner and not s.is_archived
            and s.project_id = case when fields ? 'project_id' then v_project
              else current_task.project_id end) then
        raise exception 'unknown section for this project' using errcode = '22023';
      end if;
    end if;
    update public.tasks t set
      title = case when fields ? 'title' then v_title else t.title end,
      notes = case when fields ? 'notes' then v_notes else t.notes end,
      show_date = case when fields ? 'show_date' then v_date else t.show_date end,
      status = case when fields ? 'show_date' and t.status in ('inbox', 'available', 'scheduled')
        then case when v_date is null then 'inbox' when v_date <= today then 'available'
          else 'scheduled' end
        else t.status end,
      priority = case when fields ? 'priority' then v_priority else t.priority end,
      project_id = case when fields ? 'project_id' then v_project else t.project_id end,
      section_id = case when fields ? 'project_id' or fields ? 'section_id' then v_section
        else t.section_id end,
      updated_at = now_us, logical_version = next_version, device_id = token.id
    where t.id = task_id;
  elsif op = 'complete' then
    if current_task.recurrence is not null then
      raise exception 'recurring task: complete it in the app' using errcode = '55000';
    end if;
    if current_task.deleted_at is not null or current_task.completed_at is not null then
      raise exception 'task is deleted or already completed' using errcode = '55000';
    end if;
    update public.tasks t set status = 'completed', completed_at = now_us,
      updated_at = now_us, logical_version = next_version, device_id = token.id
    where t.id = task_id;
  elsif op = 'reopen' then
    if current_task.completed_at is null and current_task.status <> 'completed' then
      raise exception 'task is not completed' using errcode = '55000';
    end if;
    if current_task.recurrence is not null then
      raise exception 'recurring task: reopen it in the app' using errcode = '55000';
    end if;
    update public.tasks t set
      status = case when t.show_date is null then 'inbox' when t.show_date <= today
        then 'available' else 'scheduled' end,
      completed_at = null,
      updated_at = now_us, logical_version = next_version, device_id = token.id
    where t.id = task_id;
  elsif op = 'delete' then
    -- To the app's trash, as from the phone: restorable.
    if current_task.deleted_at is not null then
      raise exception 'task already deleted' using errcode = '55000';
    end if;
    update public.tasks t set deleted_at = now_us,
      updated_at = now_us, logical_version = next_version, device_id = token.id
    where t.id = task_id;
  elsif op = 'restore' then
    if current_task.deleted_at is null then
      raise exception 'task is not deleted' using errcode = '55000';
    end if;
    update public.tasks t set deleted_at = null,
      updated_at = now_us, logical_version = next_version, device_id = token.id
    where t.id = task_id;
  else
    raise exception 'unknown operation' using errcode = '22023';
  end if;

  perform public.agent_api_log_v1(token.id, 'task.' || op, task_id::text,
    jsonb_build_object('fields', to_jsonb(touched)));
  return jsonb_build_object('id', task_id, 'version', next_version);
end;
$$;

-- Events the phone mirrors (work calendars Google cannot see). Calendars of
-- [skip_account] are left out: the Edge Function reads them from Google.
-- Semble copies and bookings become "Visita Semble" with times only: no
-- patient may appear in a title. Meeting links, locations and organizer
-- flags are not returned.
create function public.agent_api_mirror_v1(
  owner uuid,
  range_start timestamptz,
  range_end timestamptz,
  skip_account text default null
)
returns jsonb
language sql
stable
security definer
set search_path = pg_catalog, public
as $$
  with snapshot as (
    select * from public.agenda_snapshots s where s.user_id = owner
  ), calendars as (
    select c->>'key' as key, c->>'name' as name, c->>'account' as account
    from snapshot, jsonb_array_elements(snapshot.calendars) c
  )
  select jsonb_build_object(
    'uploaded_at', (select uploaded_at from snapshot),
    'window_start', (select window_start from snapshot),
    'window_end', (select window_end from snapshot),
    'events', coalesce((select jsonb_agg(jsonb_build_object(
        'id', e.instance_key,
        'title', case when sem then 'Visita Semble' else e.title end,
        'starts_at', e.starts_at, 'ends_at', e.ends_at, 'all_day', e.all_day,
        'start_date', e.start_date, 'end_date', e.end_date,
        'calendar', case when sem then 'Semble' else cal_name end,
        'source', 'phone_mirror'
      ) order by e.starts_at, e.instance_key)
      from (
        select ev.*,
          (ev.instance_key like 'semble-booking:%' or exists (
            select 1 from calendars c where ev.calendar_keys ? c.key
              and (c.name || ' ' || coalesce(c.account, '')) ~* '\msemble\M')) as sem,
          (select string_agg(c.name, ', ' order by c.name) from calendars c
            where ev.calendar_keys ? c.key) as cal_name,
          (skip_account is not null and exists (
            select 1 from calendars c where ev.calendar_keys ? c.key
              and lower(c.account) = lower(skip_account))) as skipped
        from public.agenda_events ev
        where ev.user_id = owner and ev.ends_at > range_start and ev.starts_at < range_end
      ) e
      where not (e.skipped and not e.sem)
        and e.instance_key not like 'semble-booking:cancelled:%'), '[]'::jsonb)
  );
$$;

-- SQL Editor only: issues a token and returns it once. Without an email the
-- only account of the project is used.
create function public.agent_api_issue_token_v1(
  p_label text,
  p_scopes text[],
  p_days integer default 90,
  p_email text default null
)
returns text
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  owner uuid;
  secret text := 'tda_' || replace(gen_random_uuid()::text, '-', '')
    || replace(gen_random_uuid()::text, '-', '');
begin
  if p_days is null or p_days not between 1 and 366 then
    raise exception 'days must be 1-366' using errcode = '22023';
  end if;
  if p_email is null then
    if (select count(*) from auth.users) <> 1 then
      raise exception 'more than one account: pass the email' using errcode = '22023';
    end if;
    select id into owner from auth.users;
  else
    select id into owner from auth.users where lower(email) = lower(p_email);
  end if;
  if owner is null then
    raise exception 'account not found' using errcode = 'P0002';
  end if;
  insert into public.agent_api_tokens (user_id, label, token_hash, scopes, expires_at)
  values (owner, p_label, sha256(convert_to(secret, 'UTF8')), p_scopes,
    now() + make_interval(days => p_days));
  return secret;
end;
$$;

-- SQL Editor only: revokes by label at once. True when a token was revoked.
create function public.agent_api_revoke_token_v1(p_label text)
returns boolean
language sql
security definer
set search_path = pg_catalog, public
as $$
  with revoked as (
    update public.agent_api_tokens set revoked_at = now()
    where label = p_label and revoked_at is null
    returning 1
  )
  select exists (select 1 from revoked);
$$;

revoke all on function public.agent_api_authenticate_v1(text),
  public.agent_api_log_v1(uuid, text, text, jsonb, boolean, boolean),
  public.agent_api_tasks_v1(uuid, boolean, text, text, uuid, text, integer),
  public.agent_api_task_write_v1(uuid, text, uuid, jsonb),
  public.agent_api_mirror_v1(uuid, timestamptz, timestamptz, text),
  public.agent_api_issue_token_v1(text, text[], integer, text),
  public.agent_api_revoke_token_v1(text)
  from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    execute 'grant execute on function
      public.agent_api_authenticate_v1(text),
      public.agent_api_log_v1(uuid, text, text, jsonb, boolean, boolean),
      public.agent_api_tasks_v1(uuid, boolean, text, text, uuid, text, integer),
      public.agent_api_task_write_v1(uuid, text, uuid, jsonb),
      public.agent_api_mirror_v1(uuid, timestamptz, timestamptz, text)
      to service_role';
    -- Issuing and revoking stay with the SQL Editor (postgres).
    execute 'revoke all on function
      public.agent_api_issue_token_v1(text, text[], integer, text),
      public.agent_api_revoke_token_v1(text) from service_role';
  end if;
end $$;
