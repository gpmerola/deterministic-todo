-- What the Apps Script needs to avoid repeating itself
-- (docs/architecture/EMAIL_TASKS.md): titles of open tasks and of proposals
-- refused in the last 30 days. Read only: no notes, links or identifiers.
create or replace function public.ai_topics_v1()
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare
  secret text := current_setting('request.headers', true)::jsonb->>'x-email-task-token';
  source constant text := 'agent:AI';
  owner uuid;
  since bigint := (extract(epoch from now() - interval '30 days') * 1000000)::bigint;
begin
  if secret is null or secret !~ '^[a-f0-9]{64}$' then
    raise exception 'not authorized' using errcode = '42501';
  end if;
  select g.user_id into owner from public.email_task_grants g
    where g.token_hash = sha256(convert_to(secret, 'UTF8')) and g.expires_at > now();
  if owner is null then
    raise exception 'not authorized' using errcode = '42501';
  end if;
  return jsonb_build_object(
    -- An undated task of the user is an old note, not something in progress.
    'open', coalesce((select jsonb_agg(jsonb_build_object('title', left(t.title, 300)))
      from public.tasks t where t.user_id = owner
        and t.deleted_at is null and t.completed_at is null and t.status <> 'completed'
        and (t.show_date is not null or t.external_source = source)), '[]'::jsonb),
    'refused', coalesce((select jsonb_agg(jsonb_build_object(
        'title', left(t.title, 300),
        'day', to_char(to_timestamp(t.deleted_at / 1000000.0) at time zone 'Europe/London', 'YYYY-MM-DD')))
      from public.tasks t where t.user_id = owner and t.external_source = source
        and t.status = 'proposed' and t.deleted_at > since), '[]'::jsonb));
end;
$$;
revoke all on function public.ai_topics_v1() from public, authenticated;
grant execute on function public.ai_topics_v1() to anon;

-- registry: everything above this line is the hashed body.
select public.register_schema_migration(
  '202612280001_ai_topics.sql',
  '847c2b3e3a92be5a1ef96d84615dd358cbdb0715d2c82a9c0bba2f913c25d73e'
);
