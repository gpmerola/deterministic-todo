import assert from 'node:assert/strict';
import { readdir, readFile } from 'node:fs/promises';
import { PGlite } from '@electric-sql/pglite';

// Build 366: the overview tells when the user's shared preferences last
// changed. Synthetic users only; all migrations applied in order.
const directory = new URL('../../supabase/migrations/', import.meta.url);
const names = (await readdir(directory)).filter((n) => n.endsWith('.sql')).sort();
const NAME = '202612100001_sync_overview_preferences.sql';
const migration = await readFile(new URL(NAME, directory), 'utf8');
const body = migration.replace(/--.*$/gm, '').replace(/\$\$[\s\S]*?\$\$/g, '$$$$');
assert.doesNotMatch(body, /\b(drop|truncate|alter|delete|insert|update)\b/i,
  'only the overview function is replaced');

const db = new PGlite();
try {
  await db.exec(`
    create role authenticated; create role anon; create role service_role;
    create schema auth;
    alter default privileges in schema public grant all on tables to anon, authenticated;
    alter default privileges in schema public grant all on functions to anon, authenticated;
    create table auth.users(id uuid primary key);
    create function auth.uid() returns uuid language sql stable as $$
      select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid;
    $$;
    grant usage on schema auth to authenticated, anon;
    grant execute on function auth.uid() to authenticated, anon;
    grant usage on schema public to authenticated, anon;
    create publication supabase_realtime;
  `);
  for (const name of names) {
    await db.exec(await readFile(new URL(name, directory), 'utf8'));
  }
  const owner = '00000000-0000-4000-8000-0000000000b1';
  const other = '00000000-0000-4000-8000-0000000000b2';
  await db.query('insert into auth.users values ($1), ($2)', [owner, other]);
  assert.equal((await db.query('select has_function_privilege($1, $2, $3) as ok',
    ['anon', 'public.todo_sync_overview_v2()', 'EXECUTE'])).rows[0].ok, false, 'anon cannot run it');
  assert.equal((await db.query('select has_function_privilege($1, $2, $3) as ok',
    ['authenticated', 'public.todo_sync_overview_v2()', 'EXECUTE'])).rows[0].ok, true);

  const as = async (user, sql, params = []) => {
    await db.exec(`reset role; set role authenticated; select set_config('request.jwt.claim.sub','${user}',false)`);
    try { return (await db.query(sql, params)).rows; } finally { await db.exec('reset role'); }
  };
  const overview = async (user) =>
    (await as(user, 'select public.todo_sync_overview_v2() as r'))[0].r;

  const empty = await overview(owner);
  assert.equal(empty.schema, 2);
  assert.ok('preferences_updated_at' in empty, 'key present');
  assert.equal(empty.preferences_updated_at, null, 'no preference yet');
  for (const key of ['tasks', 'projects', 'project_sections', 'purged_entities']) {
    assert.ok(key in empty, `${key} unchanged`);
  }

  await as(owner, `select public.set_user_preference_v1('evening_routine:x', '1'::jsonb, false, 1000, 'synthetic')`);
  const stamp = (await db.query(
    'select max(updated_at) as at from public.user_preferences where user_id = $1', [owner])).rows[0].at;
  const after = await overview(owner);
  assert.equal(new Date(after.preferences_updated_at).getTime(), stamp.getTime(), 'latest change');
  assert.equal((await overview(other)).preferences_updated_at, null, 'other users see only their own');
} finally {
  await db.close();
}
console.log('sync overview preferences: ok');
