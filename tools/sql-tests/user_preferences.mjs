import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { PGlite } from '@electric-sql/pglite';

// Synthetic data only: no real preference content.
const migration = await readFile(
  new URL('../../supabase/migrations/202611300001_user_preferences.sql', import.meta.url),
  'utf8',
);

// Additive: nothing dropped; the only ALTERs are RLS on the new table and its
// addition to the Realtime publication.
const statements = migration.replace(/--.*$/gm, '').replace(/\$\$[\s\S]*?\$\$/g, (block) =>
  block.includes('supabase_realtime') ? block : '$$$$');
assert.doesNotMatch(statements, /\bdrop\b/i, 'no drop');
assert.doesNotMatch(statements, /\btruncate\s+(table\s+)?public\./i, 'no truncate');
const alters = statements.match(/\balter\s+\w+\s+[\w.]+[^;]*/gi) ?? [];
assert.deepEqual(alters.map((s) => s.replace(/\s+/g, ' ').trim()), [
  'alter table public.user_preferences enable row level security',
  'alter publication supabase_realtime add table public.user_preferences',
]);

const db = new PGlite();
try {
  await db.exec(`
    create role authenticated; create role anon;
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
  `);
  // No publication exists here: the guarded block must still succeed.
  await db.exec(migration);

  const signature = 'public.set_user_preference_v1(text,jsonb,boolean,bigint,text)';
  for (const role of ['anon', 'authenticated']) {
    for (const privilege of ['INSERT', 'UPDATE', 'DELETE', 'TRUNCATE']) {
      assert.equal((await db.query('select has_table_privilege($1, $2, $3) as ok',
        [role, 'public.user_preferences', privilege])).rows[0].ok, false, `${role} cannot ${privilege}`);
    }
    assert.equal((await db.query('select has_function_privilege($1, $2, \'EXECUTE\') as ok',
      [role, signature])).rows[0].ok, role === 'authenticated', `${role} RPC execute`);
  }
  assert.equal((await db.query(
    "select has_table_privilege('anon','public.user_preferences','SELECT') as ok")).rows[0].ok, false);

  const a = '00000000-0000-4000-8000-0000000000a1';
  const b = '00000000-0000-4000-8000-0000000000b2';
  await db.exec(`insert into auth.users values ('${a}'), ('${b}'); set role authenticated;`);
  const as = (user) => db.query("select set_config('request.jwt.claim.sub', $1, false)", [user]);
  const set = async (key, value, at, {deleted = false, device = 'phone'} = {}) =>
    (await db.query('select public.set_user_preference_v1($1, $2, $3, $4, $5) as ok',
      [key, value === null ? null : JSON.stringify(value), deleted, at, device])).rows[0].ok;
  const rows = async () => (await db.query(
    'select key, value, deleted, changed_at::int as at, device_id from public.user_preferences order by key')).rows;

  await as(a);
  assert.equal(await set('evening_routine:x', true, 100), true);
  assert.equal(await set('evening_routine:x', true, 100), false, 'same time is not newer');
  assert.equal(await set('evening_routine:x', true, 90, {device: 'web'}), false, 'older change loses');
  assert.equal(await set('agenda_hidden:k', {title: 'T'}, 200), true);
  // A removal is a newer row with deleted = true and no value.
  assert.equal(await set('evening_routine:x', null, 300, {deleted: true, device: 'web'}), true);
  assert.deepEqual(await rows(), [
    {key: 'agenda_hidden:k', value: {title: 'T'}, deleted: false, at: 200, device_id: 'phone'},
    {key: 'evening_routine:x', value: null, deleted: true, at: 300, device_id: 'web'},
  ]);
  // A removal never stores a value even if one is passed.
  assert.equal(await set('agenda_hidden:k', {title: 'ignored'}, 400, {deleted: true}), true);
  assert.equal((await rows())[0].value, null);

  // Each user sees only their own rows.
  await as(b);
  assert.deepEqual(await rows(), []);
  assert.equal(await set('evening_routine:x', true, 50), true, 'per-user keys');
  await as(a);
  assert.equal((await rows()).length, 2);

  // Direct writes are refused even for the owner.
  await assert.rejects(db.query(`update public.user_preferences set deleted = false`));
  await assert.rejects(db.query('delete from public.user_preferences'));
  await assert.rejects(db.query(
    `insert into public.user_preferences (user_id, key, value, changed_at, device_id)
     values ('${a}', 'x', '1', 1, 'x')`));

  // Malformed input is rejected.
  await assert.rejects(set('', true, 1), /invalid preference/);
  await assert.rejects(set('k', null, 1), /invalid preference/, 'value required unless deleted');
  await assert.rejects(set('k', true, 0), /invalid preference/);
  await assert.rejects(set('k', true, 1, {device: 'x'.repeat(129)}), /invalid preference/);
  await assert.rejects(set('k'.repeat(513), true, 1), /invalid preference/);
  await assert.rejects(set('big', 'x'.repeat(20000), 1), /too large/);

  await db.query("select set_config('request.jwt.claim.sub', '', false)");
  await assert.rejects(set('k', true, 1), /not authenticated/);
  console.log('User preferences SQL: OK');
} finally {
  await db.close();
}
