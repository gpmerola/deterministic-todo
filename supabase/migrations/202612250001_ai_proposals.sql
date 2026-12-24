-- Proposte dell'AI. Vedi docs/architecture/EMAIL_TASKS.md.
--
-- Ciò che crea lo script nasce «proposed»: l'app lo mostra solo in «Proposte»
-- finché l'utente non accetta. Nuovo tipo «memory», per aggiornare il Second
-- Brain. Ammette il nuovo stato e sostituisce una funzione: nessuna riga
-- esistente cambia.

alter table public.tasks drop constraint if exists tasks_status_check;
alter table public.tasks add constraint tasks_status_check
  check (status in ('inbox','available','scheduled','waiting','completed','proposed'));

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
  v_kind text := coalesce(payload->>'kind', 'email');
  v_key text;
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
  if v_kind not in ('email', 'memory') then
    raise exception 'invalid kind' using errcode = '22023';
  end if;
  -- An update of the Second Brain stands beside the task of the same email.
  v_key := case when v_kind = 'memory' then 'memory:' else '' end
    || v_thread || ':' || v_message;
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
      and t.external_id = v_key) then
    return jsonb_build_object('status', 'duplicate');
  end if;
  -- One open task per conversation; an existing task is never changed.
  if v_kind = 'email' and exists (select 1 from public.tasks t where t.user_id = owner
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
    new_id, owner, v_title, v_notes, 'task', 'proposed', null, 1,
    coalesce((select max(t.position) from public.tasks t where t.user_id = owner), 0) + 1024,
    source, v_key, now_us, now_us,
    coalesce((select max(t.logical_version) from public.tasks t where t.user_id = owner), 0) + 1,
    device
  );
  if v_kind = 'email' and draft is not null and jsonb_typeof(draft) = 'object' then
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

-- registry: everything above this line is the hashed body.
select public.register_schema_migration(
  '202612250001_ai_proposals.sql',
  '4ef094526b63adc700b243cb426a51f1897850cc6a8d3f21c3f0d8a52cb49eb0'
);
