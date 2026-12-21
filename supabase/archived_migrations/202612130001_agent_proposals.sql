-- Sportello «Da approvare» (build 385). Vedi docs/architecture/AGENT_PROPOSALS.md.
--
-- Gli agenti esterni non scrivono più le attività: la Edge Function
-- `todo-agent-api` deposita una proposta in `agent_proposals` e l'app la
-- mostra in «Da approvare». Solo l'utente, dall'app, la approva (l'app
-- applica la modifica in SQLite e la sincronizza come una propria) o la
-- rifiuta. Le attività create così portano `external_source = 'agent:<nome>'`
-- e `external_id = <id proposta>`, già sincronizzati: nessuna colonna nuova
-- in `tasks`. Il registro resta senza titoli né note; il testo proposto sta
-- solo nella proposta, visibile al proprietario. Riapplicarla non cambia nulla.

create table if not exists public.agent_proposals (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  token_id uuid references public.agent_api_tokens(id) on delete set null,
  agent_label text not null check (agent_label ~ '^[A-Za-z0-9 _.-]{1,60}$'),
  kind text not null check (kind in (
    'task.create', 'task.update', 'task.complete', 'task.reopen',
    'task.delete', 'task.restore'
  )),
  -- For task.create the id the new task will have, chosen here so that a
  -- second approval on another device cannot create a duplicate.
  task_id uuid not null,
  fields jsonb not null default '{}'::jsonb
    check (jsonb_typeof(fields) = 'object' and pg_column_size(fields) <= 8192),
  reason text check (length(reason) <= 500),
  status text not null default 'pending'
    check (status in ('pending', 'approved', 'rejected')),
  created_at timestamptz not null default now(),
  decided_at timestamptz,
  check ((status = 'pending') = (decided_at is null))
);

create index if not exists agent_proposals_pending_idx
  on public.agent_proposals (user_id, created_at) where status = 'pending';
create index if not exists agent_proposals_user_created_idx
  on public.agent_proposals (user_id, created_at desc);

alter table public.agent_proposals enable row level security;
revoke all on public.agent_proposals from public, anon, authenticated;
-- The owner reads its proposals from the app; every change goes through
-- agent_proposal_decide_v1.
grant select on public.agent_proposals to authenticated;
do $$
begin
  create policy "agent_proposals_select_own" on public.agent_proposals
    for select using (auth.uid() = user_id);
exception
  when duplicate_object then null;
end $$;

-- One proposal from an agent. Checks scope and fields as the old direct
-- write did; the app checks again when the user approves.
create or replace function public.agent_api_propose_v1(
  p_token_id uuid,
  p_kind text,
  p_task_id uuid default null,
  p_fields jsonb default '{}'::jsonb,
  p_reason text default null
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  token public.agent_api_tokens;
  owner uuid;
  f text;
  v_date text;
  v_priority integer;
  v_project uuid;
  v_section uuid;
  target uuid := p_task_id;
  new_id uuid;
  touched text[] := array[]::text[];
begin
  select * into token from public.agent_api_tokens t
    where t.id = p_token_id and t.revoked_at is null and t.expires_at > now();
  if token.id is null or not ('tasks:write' = any(token.scopes)) then
    raise exception 'agent token not authorized' using errcode = '42501';
  end if;
  owner := token.user_id;
  if p_kind not in ('task.create', 'task.update', 'task.complete', 'task.reopen',
      'task.delete', 'task.restore') then
    raise exception 'unknown proposal kind' using errcode = '22023';
  end if;
  p_fields := coalesce(p_fields, '{}'::jsonb);
  if jsonb_typeof(p_fields) <> 'object' then
    raise exception 'fields must be an object' using errcode = '22023';
  end if;
  if p_reason is not null and length(p_reason) > 500 then
    raise exception 'reason too long' using errcode = '22023';
  end if;
  for f in select jsonb_object_keys(p_fields) loop
    if f not in ('title', 'notes', 'show_date', 'priority', 'project_id', 'section_id') then
      raise exception 'field not allowed: %', f using errcode = '22023';
    end if;
    touched := touched || f;
  end loop;
  if p_kind not in ('task.create', 'task.update') and cardinality(touched) > 0 then
    raise exception 'this action takes no fields' using errcode = '22023';
  end if;
  if p_fields ? 'title' and (btrim(p_fields->>'title') = ''
      or length(btrim(p_fields->>'title')) > 500) then
    raise exception 'title must be 1-500 characters' using errcode = '22023';
  end if;
  if p_fields ? 'notes' and length(p_fields->>'notes') > 4000 then
    raise exception 'notes too long' using errcode = '22023';
  end if;
  if p_fields ? 'show_date' then
    v_date := p_fields->>'show_date';
    if v_date is not null and (v_date !~ '^\d{4}-\d{2}-\d{2}$'
        or to_char(v_date::date, 'YYYY-MM-DD') <> v_date) then
      raise exception 'show_date must be YYYY-MM-DD or null' using errcode = '22007';
    end if;
  end if;
  if p_fields ? 'priority' then
    v_priority := (p_fields->>'priority')::integer;
    if v_priority is null or v_priority not between 1 and 4 then
      raise exception 'priority must be 1-4' using errcode = '22023';
    end if;
  end if;
  if p_fields ? 'project_id' then
    v_project := (p_fields->>'project_id')::uuid;
    if v_project is not null and not exists (select 1 from public.projects p
        where p.id = v_project and p.user_id = owner and not p.is_archived) then
      raise exception 'unknown project' using errcode = '22023';
    end if;
  end if;
  if p_fields ? 'section_id' then
    v_section := (p_fields->>'section_id')::uuid;
    if v_section is not null and not exists (select 1 from public.project_sections s
        where s.id = v_section and s.user_id = owner and not s.is_archived) then
      raise exception 'unknown section' using errcode = '22023';
    end if;
  end if;

  if p_kind = 'task.create' then
    if not p_fields ? 'title' then
      raise exception 'title is required' using errcode = '22023';
    end if;
    target := gen_random_uuid();
  else
    if target is null then
      raise exception 'task_id is required' using errcode = '22023';
    end if;
    if not exists (select 1 from public.tasks t where t.id = target and t.user_id = owner) then
      raise exception 'unknown task' using errcode = 'P0002';
    end if;
    if p_kind = 'task.update' and cardinality(touched) = 0 then
      raise exception 'nothing to update' using errcode = '22023';
    end if;
  end if;

  if (select count(*) from public.agent_proposals p
      where p.user_id = owner and p.status = 'pending') >= 200 then
    raise exception 'too many pending proposals' using errcode = '54000';
  end if;

  insert into public.agent_proposals (user_id, token_id, agent_label, kind, task_id, fields, reason)
    values (owner, token.id, token.label, p_kind, target, p_fields, nullif(btrim(p_reason), ''))
    returning id into new_id;
  perform public.agent_api_log_v1(token.id, 'proposal.' || p_kind, new_id::text,
    jsonb_build_object('task_id', target, 'fields', to_jsonb(touched)));
  return jsonb_build_object('proposal_id', new_id, 'status', 'pending', 'task_id', target);
end;
$$;

-- The agent sees what happened to its own proposals: no titles, notes or
-- other agents' proposals.
create or replace function public.agent_api_proposals_v1(p_token_id uuid, max_count integer default 50)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  token public.agent_api_tokens;
begin
  select * into token from public.agent_api_tokens t
    where t.id = p_token_id and t.revoked_at is null and t.expires_at > now();
  if token.id is null then
    raise exception 'agent token not authorized' using errcode = '42501';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'proposal_id', p.id, 'kind', p.kind, 'task_id', p.task_id, 'status', p.status,
      'created_at', p.created_at, 'decided_at', p.decided_at) order by p.created_at desc)
    from (select * from public.agent_proposals p
      where p.token_id = token.id order by p.created_at desc
      limit least(greatest(coalesce(max_count, 50), 1), 200)) p), '[]'::jsonb);
end;
$$;

-- The user's decision, from the app. Approving here only records it: the
-- app has already applied the change to its local database. Idempotent for
-- the same decision, so a retry after a lost answer is harmless.
create or replace function public.agent_proposal_decide_v1(p_id uuid, p_decision text)
returns text
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  current_status text;
begin
  if auth.uid() is null then
    raise exception 'not signed in' using errcode = '42501';
  end if;
  if p_decision not in ('approved', 'rejected') then
    raise exception 'decision must be approved or rejected' using errcode = '22023';
  end if;
  select p.status into current_status from public.agent_proposals p
    where p.id = p_id and p.user_id = auth.uid() for update;
  if current_status is null then
    raise exception 'unknown proposal' using errcode = 'P0002';
  end if;
  if current_status = 'pending' then
    update public.agent_proposals set status = p_decision, decided_at = now()
      where id = p_id;
    return p_decision;
  end if;
  return current_status;
end;
$$;

revoke all on function public.agent_api_propose_v1(uuid, text, uuid, jsonb, text),
  public.agent_api_proposals_v1(uuid, integer),
  public.agent_proposal_decide_v1(uuid, text)
  from public, anon, authenticated;
grant execute on function public.agent_proposal_decide_v1(uuid, text) to authenticated;

do $$
begin
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    execute 'grant execute on function
      public.agent_api_propose_v1(uuid, text, uuid, jsonb, text),
      public.agent_api_proposals_v1(uuid, integer)
      to service_role';
    -- Agents never write tasks directly any more.
    execute 'revoke execute on function
      public.agent_api_task_write_v1(uuid, text, uuid, jsonb) from service_role';
  end if;
end $$;

-- New proposals reach the open app through Realtime (RLS keeps each row to
-- its owner); there is no polling.
do $$
begin
  alter publication supabase_realtime add table public.agent_proposals;
exception
  when duplicate_object or undefined_object then null;
end $$;

-- registry: everything above this line is the hashed body.
select public.register_schema_migration(
  '202612130001_agent_proposals.sql',
  '40a8d59b708f38d60e28c32835db772213c735399340c37b92c0ecf7aedd12cb'
);
