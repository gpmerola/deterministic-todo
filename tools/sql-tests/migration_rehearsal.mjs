import assert from 'node:assert/strict';
import { readdir, readFile } from 'node:fs/promises';
import { PGlite } from '@electric-sql/pglite';

// Rehearsal of a migration on a server already in use, synthetic data only:
// two accounts with rows, then the newest file (or every file from the one
// given as argument), then what the app asks of the server.
//   node tools/sql-tests/migration_rehearsal.mjs [first-file.sql]
const directory = new URL('../../supabase/migrations/', import.meta.url);
const names = (await readdir(directory)).filter((n) => n.endsWith('.sql')).sort();
const first = process.argv[2] ?? names.at(-1);
assert.ok(names.includes(first), `unknown migration ${first}`);

const A = '00000000-0000-4000-8000-0000000000a1';
const B = '00000000-0000-4000-8000-0000000000b2';
const DEVICE = '00000000-0000-4000-8000-0000000000d1';
const id = (n) => `00000000-0000-4000-8000-${String(n).padStart(12, '0')}`;

const db = new PGlite();
const as = async (user, work) => {
  await db.exec('begin');
  try {
    await db.query("select set_config('request.jwt.claim.sub', $1, true)", [user]);
    await db.exec('set local role authenticated');
    const result = await work();
    await db.exec('commit');
    return result;
  } catch (error) {
    await db.exec('rollback');
    throw error;
  }
};
const insertTask = (user, n, title, extra = {}) => {
  const row = {
    id: id(n), user_id: user, title, status: 'available', position: n,
    created_at: 1, updated_at: 1, logical_version: 1, device_id: DEVICE, ...extra,
  };
  const keys = Object.keys(row);
  return db.query(
    `insert into public.tasks (${keys.join(',')}) values (${keys.map((_, i) => `$${i + 1}`).join(',')})`,
    Object.values(row));
};
const tables = async () => (await db.query(`
  select tablename as name from pg_tables where schemaname = 'public' order by 1`)).rows.map((r) => r.name);
const contents = async (wanted) => {
  const out = {};
  for (const name of wanted) {
    out[name] = (await db.query(`select to_jsonb(t) as row from public."${name}" t order by to_jsonb(t)::text`))
      .rows.map((r) => r.row);
  }
  return out;
};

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
    insert into auth.users values ('${A}'), ('${B}');
  `);
  for (const name of names.filter((n) => n < first)) {
    await db.exec(await readFile(new URL(name, directory), 'utf8'));
  }

  // A server in use: both accounts own rows, one of them a series.
  for (const [user, base] of [[A, 100], [B, 200]]) {
    await as(user, async () => {
      await insertTask(user, base, 'Synthetic one');
      await insertTask(user, base + 1, 'Synthetic series', {
        recurrence: 'calendar:month:1', series_id: id(base + 1),
        occurrence_key: '2026-01-31', show_date: '2026-01-31',
      });
    });
  }
  const known = (await tables()).filter((n) => n !== 'schema_migrations');
  const before = await contents(known);

  for (const name of names.filter((n) => n >= first)) {
    await db.exec(await readFile(new URL(name, directory), 'utf8'));
  }

  // Nothing already stored was lost or changed (new columns may appear).
  const after = await contents(known);
  for (const name of known) {
    assert.equal(after[name].length, before[name].length, `${name}: row count`);
    for (const old of before[name]) {
      assert.ok(after[name].some((row) => Object.entries(old).every(
        ([key, value]) => JSON.stringify(row[key]) === JSON.stringify(value))), `${name}: row kept`);
    }
  }

  // Every table is protected, and nothing is readable without an account.
  const open = (await db.query(`
    select relname as name from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity`)).rows;
  assert.deepEqual(open, [], 'row level security on every table');
  await db.exec('begin; set local role anon');
  const anonymous = await db.query('select count(*)::int as n from public.tasks')
    .then((r) => r.rows[0].n, () => 0);
  await db.exec('rollback');
  assert.equal(anonymous, 0, 'anon reads no task');

  // The contract of the app: read, write with version check, receipts.
  await as(A, async () => {
    const mine = (await db.query('select user_id from public.tasks')).rows;
    assert.equal(mine.length, 2);
    assert.ok(mine.every((r) => r.user_id === A), 'only own rows');
    const cas = (version) => db.query(
      `update public.tasks set title = 'Edited', logical_version = 2
       where id = $1 and logical_version = $2 and device_id = $3 returning id`,
      [id(100), version, DEVICE]);
    assert.equal((await cas(1)).rows.length, 1, 'current version accepted');
    assert.equal((await cas(1)).rows.length, 0, 'stale version refused');
    await db.query(
      `insert into public.sync_operations (operation_id, entity_id, operation, payload)
       values ($1, $2, 'upsert', '{}')`, [id(900), id(100)]);
    const overview = (await db.query('select public.todo_sync_overview_v2() as o')).rows[0].o;
    assert.equal(overview.schema, 2);
    assert.ok(Array.isArray(overview.tasks) && overview.tasks.length > 0);
  });
  await assert.rejects(as(A, () => insertTask(A, 102, 'Duplicate', {
    series_id: id(101), occurrence_key: '2026-01-31',
  })), (error) => error.code === '23505', 'one row per occurrence');
  await assert.rejects(as(A, () => insertTask(B, 103, 'Foreign')), /row-level security/);

  // A recurring series travels as a shared preference, no table of its own.
  const series = { anchor: '2026-01-31', rule: 'calendar:month:1' };
  const key = `task_series:${id(101)}`;
  const set = (at, deleted = false) => db.query(
    `select public.set_user_preference_v1(pref_key => $1, pref_value => $2::jsonb,
       pref_changed_at => $3, pref_deleted => $4, pref_device => 'synthetic') as ok`,
    [key, JSON.stringify(series), at, deleted]);
  await as(A, async () => {
    assert.equal((await set(10)).rows[0].ok, true);
    assert.equal((await set(9)).rows[0].ok, false, 'older change ignored');
    assert.deepEqual((await db.query(
      'select value from public.user_preferences where key = $1', [key])).rows[0].value, series);
  });
  await as(B, async () => assert.equal(
    (await db.query('select 1 from public.user_preferences')).rows.length, 0));
  console.log(`migration rehearsal from ${first}: OK`);
} finally {
  await db.close();
}
