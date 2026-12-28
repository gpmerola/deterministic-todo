-- One bounded, owner-only preference. The script cannot select a user, a
-- preference key, an arbitrary URL or an expiry time.
create or replace function public.sb_card_index_v1(cards jsonb)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  secret text := current_setting('request.headers', true)::jsonb->>'x-email-task-token';
  owner uuid;
  item jsonb;
  stamp bigint;
begin
  if secret is null or secret !~ '^[a-f0-9]{64}$' then
    raise exception 'not authorized' using errcode = '42501';
  end if;
  select g.user_id into owner from public.email_task_grants g
    where g.token_hash = sha256(convert_to(secret, 'UTF8')) and g.expires_at > now();
  if owner is null then
    raise exception 'not authorized' using errcode = '42501';
  end if;
  if jsonb_typeof(cards) is distinct from 'array' or octet_length(cards::text) > 15000 then
    raise exception 'invalid index';
  end if;
  if jsonb_array_length(cards) > 100 then raise exception 'too many cards'; end if;
  for item in select jsonb_array_elements(cards) loop
    if jsonb_typeof(item->'doc') is distinct from 'string'
      or jsonb_typeof(item->'title') is distinct from 'string'
      or item->>'doc' !~ '^[A-Za-z0-9_-]{1,255}$'
      or length(btrim(item->>'title')) not between 1 and 160
      or item->>'title' ~ '[[:cntrl:]]'
      or item - 'title' - 'doc' <> '{}'::jsonb then
      raise exception 'invalid card';
    end if;
  end loop;
  perform pg_advisory_xact_lock(hashtext('user_preferences:' || owner::text));
  stamp := floor(extract(epoch from clock_timestamp()) * 1000)::bigint;
  insert into public.user_preferences as pref
    (user_id, key, value, deleted, changed_at, device_id)
  values (owner, 'sb_index:v1',
    jsonb_build_object('cards', cards, 'until', stamp + 259200000),
    false, stamp, 'sb-index')
  on conflict (user_id, key) do update set
    value = excluded.value, deleted = false, device_id = excluded.device_id,
    changed_at = greatest(excluded.changed_at, pref.changed_at + 1),
    updated_at = clock_timestamp()
  where pref.value->'cards' is distinct from cards or pref.deleted
    or pref.updated_at < clock_timestamp() - interval '12 hours';
end;
$$;
revoke all on function public.sb_card_index_v1(jsonb) from public, authenticated;
grant execute on function public.sb_card_index_v1(jsonb) to anon;

-- registry: everything above this line is the hashed body.
select public.register_schema_migration(
  '202612280003_card_index.sql',
  'c0c5f8c0c16f92efd0268c702548a46acde76de80cdb85c81407625aff5328b5'
);
