-- Switch and spending of the AI functions (docs/architecture/EMAIL_TASKS.md).
-- The Apps Script reports what it spent and learns whether it may run; the
-- app reads both and moves the switch. No email or task content here.
create table if not exists public.ai_control (
  user_id uuid primary key references auth.users(id) on delete cascade,
  enabled boolean not null default true,
  -- Last time the script asked, and the credit DeepSeek declared.
  script_seen_at timestamptz,
  balance numeric(12, 2),
  balance_currency text check (balance_currency ~ '^[A-Z]{3}$'),
  balance_at timestamptz
);
create table if not exists public.ai_usage (
  user_id uuid not null references auth.users(id) on delete cascade,
  month text not null check (month ~ '^[0-9]{4}-[0-9]{2}$'),
  script_usd numeric(12, 6) not null default 0 check (script_usd between 0 and 10000),
  app_usd numeric(12, 6) not null default 0 check (app_usd between 0 and 10000),
  primary key (user_id, month)
);
alter table public.ai_control enable row level security;
alter table public.ai_usage enable row level security;
revoke all on public.ai_control, public.ai_usage from public, anon, authenticated;
grant select on public.ai_control, public.ai_usage to authenticated;
drop policy if exists "ai_control_select_own" on public.ai_control;
create policy "ai_control_select_own" on public.ai_control
  for select using (auth.uid() = user_id);
drop policy if exists "ai_usage_select_own" on public.ai_usage;
create policy "ai_usage_select_own" on public.ai_usage
  for select using (auth.uid() = user_id);

-- The script sends its total of the month (repeating is harmless) and gets
-- the switch back. Same key as email_task_create_v1; it cannot move the switch.
create or replace function public.ai_script_sync_v1(payload jsonb)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  secret text := current_setting('request.headers', true)::jsonb->>'x-email-task-token';
  owner uuid;
  is_enabled boolean;
begin
  if secret is null or secret !~ '^[a-f0-9]{64}$' then
    raise exception 'not authorized' using errcode = '42501';
  end if;
  select g.user_id into owner from public.email_task_grants g
    where g.token_hash = sha256(convert_to(secret, 'UTF8')) and g.expires_at > now();
  if owner is null then
    raise exception 'not authorized' using errcode = '42501';
  end if;

  insert into public.ai_usage as u (user_id, month, script_usd)
    values (owner, payload->>'month', (payload->>'usd')::numeric)
    on conflict (user_id, month) do update set script_usd = excluded.script_usd;

  insert into public.ai_control as c
      (user_id, script_seen_at, balance, balance_currency, balance_at)
    values (owner, now(), (payload->>'balance')::numeric, payload->>'currency',
      to_timestamp((payload->>'balance_at')::double precision))
    on conflict (user_id) do update set
      script_seen_at = excluded.script_seen_at,
      balance = coalesce(excluded.balance, c.balance),
      balance_currency = coalesce(excluded.balance_currency, c.balance_currency),
      balance_at = coalesce(excluded.balance_at, c.balance_at)
    returning c.enabled into is_enabled;
  return jsonb_build_object('enabled', is_enabled);
end;
$$;
revoke all on function public.ai_script_sync_v1(jsonb) from public, authenticated;
grant execute on function public.ai_script_sync_v1(jsonb) to anon;

create or replace function public.ai_set_enabled_v1(p_enabled boolean)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if auth.uid() is null or p_enabled is null then
    raise exception 'not authorized' using errcode = '42501';
  end if;
  insert into public.ai_control (user_id, enabled) values (auth.uid(), p_enabled)
    on conflict (user_id) do update set enabled = excluded.enabled;
  return p_enabled;
end;
$$;

-- Cost of one request made by the app.
create or replace function public.ai_usage_add_v1(p_usd numeric)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if auth.uid() is null then
    raise exception 'not authorized' using errcode = '42501';
  end if;
  if p_usd is null or p_usd < 0 or p_usd > 1 then
    raise exception 'invalid amount' using errcode = '22023';
  end if;
  insert into public.ai_usage as u (user_id, month, app_usd)
    values (auth.uid(), to_char(now() at time zone 'Europe/London', 'YYYY-MM'), p_usd)
    on conflict (user_id, month) do update set app_usd = u.app_usd + excluded.app_usd;
end;
$$;
revoke all on function public.ai_set_enabled_v1(boolean) from public, anon;
revoke all on function public.ai_usage_add_v1(numeric) from public, anon;
grant execute on function public.ai_set_enabled_v1(boolean) to authenticated;
grant execute on function public.ai_usage_add_v1(numeric) to authenticated;

-- registry: everything above this line is the hashed body.
select public.register_schema_migration(
  '202612250002_ai_control.sql',
  'bffa4bf7fbbb7968027c9f97c84ebe466487528c6552dc956a78a88d9dc141fc'
);
