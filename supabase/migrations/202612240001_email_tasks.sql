-- Email e attività. Vedi docs/architecture/EMAIL_TASKS.md.
--
-- Uno script Google con Gmail in sola lettura crea attività contrassegnate
-- `agent:AI` ed eventualmente una bozza di risposta. La sua chiave può solo
-- creare: nessuna lettura, modifica o eliminazione. La bozza la legge e la
-- invia solo il proprietario, dall'app. Solo oggetti nuovi;
-- rieseguirla non cambia nulla.

create table if not exists public.email_task_grants (
  user_id uuid primary key references auth.users(id) on delete cascade,
  token_hash bytea unique not null check (octet_length(token_hash) = 32),
  device_id uuid not null default gen_random_uuid(),
  expires_at timestamptz not null,
  created_at timestamptz not null default now()
);
alter table public.email_task_grants enable row level security;
revoke all on public.email_task_grants from public, anon, authenticated;

-- One reply draft per task. It disappears with the task.
create table if not exists public.email_drafts (
  task_id uuid primary key references public.tasks(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  thread_id text not null check (thread_id ~ '^[a-f0-9]{6,32}$'),
  message_id text not null check (message_id ~ '^[a-f0-9]{6,32}$'),
  rfc_message_id text check (length(rfc_message_id) <= 1000),
  rfc_references text check (length(rfc_references) <= 8000),
  to_address text not null check (
    length(to_address) between 3 and 320 and to_address ~ '^[^\s<>,;"]+@[^\s<>,;"]+$'
  ),
  cc_addresses text check (
    length(cc_addresses) <= 2000
    and cc_addresses ~ '^[^\s<>,;"]+@[^\s<>,;"]+(, [^\s<>,;"]+@[^\s<>,;"]+)*$'
  ),
  subject text not null check (length(subject) <= 500 and subject !~ '[\r\n]'),
  body text not null check (length(body) between 1 and 8000),
  status text not null default 'ready' check (status in ('ready', 'sending', 'sent')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists email_drafts_user_idx on public.email_drafts (user_id);
alter table public.email_drafts enable row level security;
revoke all on public.email_drafts from public, anon, authenticated;
grant select on public.email_drafts to authenticated;
drop policy if exists "email_drafts_select_own" on public.email_drafts;
create policy "email_drafts_select_own" on public.email_drafts
  for select using (auth.uid() = user_id);

create or replace function public.email_task_create_v1(payload jsonb)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  secret text := current_setting('request.headers', true)::jsonb->>'x-email-task-token';
  source constant text := 'agent:AI';
  owner uuid;
  device uuid;
  v_thread text := payload->>'thread_id';
  v_message text := payload->>'message_id';
  v_title text := btrim(payload->>'title');
  v_notes text := nullif(btrim(payload->>'notes'), '');
  draft jsonb := payload->'draft';
  now_us bigint := (extract(epoch from clock_timestamp()) * 1000000)::bigint;
  new_id uuid := gen_random_uuid();
begin
  if secret is null or secret !~ '^[a-f0-9]{64}$' then
    raise exception 'not authorized' using errcode = '42501';
  end if;
  select g.user_id, g.device_id into owner, device from public.email_task_grants g
    where g.token_hash = sha256(convert_to(secret, 'UTF8')) and g.expires_at > now();
  if owner is null then
    raise exception 'not authorized' using errcode = '42501';
  end if;
  if v_thread is null or v_thread !~ '^[a-f0-9]{6,32}$'
     or v_message is null or v_message !~ '^[a-f0-9]{6,32}$' then
    raise exception 'invalid identifiers' using errcode = '22023';
  end if;
  if v_title is null or length(v_title) not between 1 and 200 then
    raise exception 'title must be 1-200 characters' using errcode = '22023';
  end if;
  if length(v_notes) > 2000 then
    raise exception 'notes too long' using errcode = '22023';
  end if;

  -- Same lock as the agent API: Lamport versions never collide.
  perform pg_advisory_xact_lock(hashtext('agent_api_tasks:' || owner::text));
  if exists (select 1 from public.tasks t where t.user_id = owner
      and t.external_source = source
      and t.external_id = v_thread || ':' || v_message) then
    return jsonb_build_object('status', 'duplicate');
  end if;
  -- One open task per conversation; an existing task is never changed.
  if exists (select 1 from public.tasks t where t.user_id = owner
      and t.external_source = source
      and split_part(t.external_id, ':', 1) = v_thread
      and t.deleted_at is null and t.completed_at is null
      and t.status <> 'completed') then
    return jsonb_build_object('status', 'open');
  end if;
  if (select count(*) from public.tasks t where t.user_id = owner
      and t.external_source = source
      and t.created_at > now_us - 86400000000) >= 30 then
    raise exception 'daily limit reached' using errcode = '54000';
  end if;

  insert into public.tasks (
    id, user_id, title, notes, item_kind, status, show_date, priority, position,
    external_source, external_id, created_at, updated_at, logical_version, device_id
  ) values (
    new_id, owner, v_title, v_notes, 'task', 'inbox', null, 1,
    coalesce((select max(t.position) from public.tasks t where t.user_id = owner), 0) + 1024,
    source, v_thread || ':' || v_message, now_us, now_us,
    coalesce((select max(t.logical_version) from public.tasks t where t.user_id = owner), 0) + 1,
    device
  );
  if draft is not null and jsonb_typeof(draft) = 'object' then
    insert into public.email_drafts (
      task_id, user_id, thread_id, message_id, rfc_message_id, rfc_references,
      to_address, cc_addresses, subject, body
    ) values (
      new_id, owner, v_thread, v_message, draft->>'rfc_message_id',
      draft->>'rfc_references', draft->>'to', draft->>'cc',
      draft->>'subject', draft->>'body'
    );
  end if;
  return jsonb_build_object('status', 'created', 'id', new_id);
end;
$$;
revoke all on function public.email_task_create_v1(jsonb) from public, authenticated;
grant execute on function public.email_task_create_v1(jsonb) to anon;

-- The app reserves the draft just before sending: true only once.
create or replace function public.email_draft_claim_v1(p_task_id uuid)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  update public.email_drafts set status = 'sending', updated_at = now()
    where task_id = p_task_id and user_id = auth.uid() and status = 'ready';
  return found;
end;
$$;

-- 'sent' after Google accepted it; 'ready' when it certainly did not leave,
-- or when the user checked the sent mail after an uncertain answer.
create or replace function public.email_draft_finish_v1(p_task_id uuid, p_status text)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if p_status is null or p_status not in ('sent', 'ready') then
    raise exception 'invalid status' using errcode = '22023';
  end if;
  update public.email_drafts set status = p_status, updated_at = now()
    where task_id = p_task_id and user_id = auth.uid() and status = 'sending';
  return found;
end;
$$;
revoke all on function public.email_draft_claim_v1(uuid) from public, anon;
revoke all on function public.email_draft_finish_v1(uuid, text) from public, anon;
grant execute on function public.email_draft_claim_v1(uuid) to authenticated;
grant execute on function public.email_draft_finish_v1(uuid, text) to authenticated;

-- registry: everything above this line is the hashed body.
select public.register_schema_migration(
  '202612240001_email_tasks.sql',
  '6dc71507947a09e68ca32f19837abd5b9ced9defbf288943fc557d8b99f8ece5'
);
