-- Preferences shared by the user's devices (build 352): hidden Calendar
-- events and filters, removed amber edges, the evening routine. Additive
-- only: one new table, one function and the table added to Realtime;
-- nothing existing is altered or dropped. Rows are readable only by their
-- owner (RLS) and written only through the RPC below, which applies a change
-- only when it is newer than the stored one (last writer wins per key, a
-- removal is a row with deleted = true so it propagates too).
create table public.user_preferences (
  user_id uuid not null references auth.users(id) on delete cascade,
  key text not null check (length(key) between 1 and 512),
  value jsonb,
  deleted boolean not null default false,
  -- Client time of the change, in milliseconds: the ordering between devices.
  changed_at bigint not null,
  device_id text not null check (length(device_id) between 1 and 128),
  -- Server time of the write: the incremental read cursor.
  updated_at timestamptz not null default clock_timestamp(),
  primary key (user_id, key)
);

create index user_preferences_user_updated_idx
  on public.user_preferences (user_id, updated_at);

alter table public.user_preferences enable row level security;

create policy "user_preferences_select_own" on public.user_preferences
  for select using (auth.uid() = user_id);

revoke insert, update, delete, truncate on public.user_preferences
  from public, anon, authenticated;
revoke all on public.user_preferences from anon;

-- Returns true when the change was stored, false when a newer one already
-- exists (the caller then adopts the stored value at its next read).
create function public.set_user_preference_v1(
  pref_key text,
  pref_value jsonb,
  pref_deleted boolean,
  pref_changed_at bigint,
  pref_device text
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  owner uuid := auth.uid();
  stored bigint;
begin
  if owner is null then
    raise exception 'not authenticated' using errcode = '42501';
  end if;
  if pref_key is null or length(pref_key) not between 1 and 512
      or pref_deleted is null
      or pref_changed_at is null or pref_changed_at <= 0
      or pref_device is null or length(pref_device) not between 1 and 128
      or (not pref_deleted and pref_value is null) then
    raise exception 'invalid preference' using errcode = '22023';
  end if;
  if pg_column_size(pref_value) > 16384 then
    raise exception 'preference too large' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtext('user_preferences:' || owner::text));

  select changed_at into stored
  from public.user_preferences
  where user_id = owner and key = pref_key;

  if stored is not null and stored >= pref_changed_at then
    return false;
  end if;

  insert into public.user_preferences
    (user_id, key, value, deleted, changed_at, device_id, updated_at)
  values
    (owner, pref_key, case when pref_deleted then null else pref_value end,
     pref_deleted, pref_changed_at, pref_device, clock_timestamp())
  on conflict (user_id, key) do update set
    value = excluded.value,
    deleted = excluded.deleted,
    changed_at = excluded.changed_at,
    device_id = excluded.device_id,
    updated_at = excluded.updated_at;
  return true;
end;
$$;

revoke all on function public.set_user_preference_v1(text, jsonb, boolean, bigint, text)
  from public, anon;
grant execute on function public.set_user_preference_v1(text, jsonb, boolean, bigint, text)
  to authenticated;

-- Changes reach the other devices immediately; RLS still limits each event
-- to its owner.
do $$
begin
  alter publication supabase_realtime add table public.user_preferences;
exception
  when duplicate_object or undefined_object then null;
end $$;
