import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { PGlite } from '@electric-sql/pglite';

// Synthetic data only: no real task content.
const read = (name) => readFile(
  new URL(`../../supabase/migrations/${name}`, import.meta.url), 'utf8');
const base = await read('202611190001_todo_cloud_backups.sql');
const migration = await read('202612060001_todo_cloud_backup_tiers.sql');

// Additive: one new function, nothing existing dropped, altered or replaced.
const statements = migration.replace(/--.*$/gm, '').replace(/\$\$[\s\S]*?\$\$/g, '$$$$');
assert.doesNotMatch(statements, /\bdrop\b/i, 'no drop');
assert.doesNotMatch(statements, /\balter\b/i, 'no alter');
assert.doesNotMatch(statements, /\btruncate\b/i, 'no truncate');
assert.doesNotMatch(statements, /\bcreate\s+or\s+replace\b/i, 'no replace');
assert.doesNotMatch(statements, /save_todo_cloud_backup_v1/, 'v1 untouched');
assert.deepEqual(statements.match(/\bcreate\s+\w+\s+[\w.]+/gi), [
  'create function public.save_todo_cloud_backup_v2',
]);

// The rule, written again in JavaScript: newest copy of each of the 7 most
// recent UTC days, 4 ISO weeks and 6 months that have a copy.
const DAY = 86400000;
const dayOf = (t) => Math.floor(t / DAY);
const weekOf = (t) => Math.floor((dayOf(t) + 3) / 7); // 1970-01-01: Thursday.
const monthOf = (t) => {
  const d = new Date(t);
  return d.getUTCFullYear() * 12 + d.getUTCMonth();
};
function expectedKept(rows) {
  const keep = new Set();
  for (const [bucket, limit] of [[dayOf, 7], [weekOf, 4], [monthOf, 6]]) {
    const newest = new Map();
    for (const row of rows) {
      const key = bucket(row.at);
      if (!newest.has(key) || newest.get(key).seq < row.seq) newest.set(key, row);
    }
    [...newest.keys()].sort((x, y) => y - x).slice(0, limit)
      .forEach((key) => keep.add(newest.get(key).id));
  }
  return keep;
}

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
    set time zone 'Australia/Sydney';
  `);
  await db.exec(base);
  await db.exec(migration);
  // Applying it twice fails loudly instead of replacing anything.
  await assert.rejects(db.exec(migration), /already exists/);

  const v2 = 'public.save_todo_cloud_backup_v2(text,text,text,integer,text)';
  const v1 = 'public.save_todo_cloud_backup_v1(text,text,text,integer,text)';
  for (const role of ['anon', 'authenticated']) {
    for (const signature of [v1, v2]) {
      assert.equal((await db.query('select has_function_privilege($1, $2, \'EXECUTE\') as ok',
        [role, signature])).rows[0].ok, role === 'authenticated', `${role} ${signature}`);
    }
  }

  const a = '00000000-0000-4000-8000-0000000000a1';
  const b = '00000000-0000-4000-8000-0000000000b2';
  await db.exec(`insert into auth.users values ('${a}'), ('${b}');`);
  const hash = (n) => n.toString(16).padStart(64, '0');
  const as = async (user) => {
    await db.exec('set role authenticated');
    await db.query("select set_config('request.jwt.claim.sub', $1, false)", [user]);
  };
  // History with chosen dates is seeded as the table owner: the RPC always
  // stamps "now". `at` is a UTC instant in milliseconds.
  let counter = 1000;
  const seed = async (user, at) => {
    await db.exec('reset role');
    await db.query(
      `insert into public.todo_cloud_backups
         (user_id, device_id, content_hash, encoding, size_bytes, saved_at, content)
       values ($1, 'phone', $2, 'gzip-base64', 10, $3, 'c')`,
      [user, hash(counter++), new Date(at).toISOString()]);
  };
  const rowsOf = async (user) => {
    await db.exec('reset role');
    return (await db.query(
      `select id, seq, saved_at from public.todo_cloud_backups
       where user_id = $1 order by seq`, [user])).rows
      .map((r) => ({id: r.id, seq: Number(r.seq), at: new Date(r.saved_at).getTime()}));
  };
  const save = async (version, n, options = {}) => (await db.query(
    `select public.save_todo_cloud_backup_${version}($1, $2, $3, $4, $5) as status`,
    [options.content ?? `c${n}`, typeof n === 'string' ? n : hash(n),
      options.encoding ?? 'gzip-base64', options.size ?? 10, options.device ?? 'phone']))
    .rows[0].status;
  // Seeds rows, saves one more through v2 and compares with the rule above.
  const check = async (user, label) => {
    const before = await rowsOf(user);
    await as(user);
    assert.equal(await save('v2', counter++), 'saved');
    const after = await rowsOf(user);
    const added = after.filter((r) => !before.some((p) => p.id === r.id));
    assert.equal(added.length, 1, `${label}: one new row`);
    const expected = expectedKept([...before, ...added]);
    assert.deepEqual(new Set(after.map((r) => r.id)), expected, label);
    assert.ok(after.some((r) => r.id === added[0].id), `${label}: the new copy stays`);
    assert.ok(after.length <= 17, `${label}: at most 17 copies, got ${after.length}`);
    return after;
  };

  const now = Date.now();
  const noon = dayOf(now) * DAY + 12 * 3600000;

  // A: one copy a day for 300 days, oldest first, like a phone in daily use.
  for (let d = 300; d >= 1; d--) await seed(a, noon - d * DAY);
  const keptA = await check(a, 'daily use');
  // History reaches back months, not just two weeks as with the newest 14.
  const oldestA = Math.min(...keptA.map((r) => r.at));
  assert.ok(now - oldestA > 120 * DAY, 'about six months of history');
  assert.ok(keptA.length >= 12, `similar space to 14 copies: ${keptA.length}`);
  // The seven most recent days are all there.
  for (let d = 0; d <= 6; d++) {
    assert.ok(keptA.some((r) => dayOf(r.at) === dayOf(now) - d), `day -${d}`);
  }

  // A second copy the same day replaces the earlier one of that day only.
  const second = await check(a, 'second copy today');
  assert.equal(second.filter((r) => dayOf(r.at) === dayOf(now)).length, 1);
  assert.equal(second.length, keptA.length);

  // The same content as the newest copy changes nothing.
  await as(a);
  const lastHash = (await db.query(
    'select content_hash from public.todo_cloud_backups order by seq desc limit 1')).rows[0].content_hash;
  assert.equal(await save('v2', lastHash), 'unchanged');
  assert.deepEqual((await rowsOf(a)).map((r) => r.id), second.map((r) => r.id));

  // B: a phone used rarely. Copies every 40 days over two years, three of
  // them on the same old day: buckets count only periods that have a copy.
  for (let d = 720; d >= 40; d -= 40) await seed(b, noon - d * DAY);
  await seed(b, noon - 40 * DAY + 1000);
  await seed(b, noon - 40 * DAY + 2000);
  const keptB = await check(b, 'rare use');
  assert.equal(keptB.filter((r) => dayOf(r.at) === dayOf(noon - 40 * DAY)).length, 1,
    'one copy per day');
  assert.ok(now - Math.min(...keptB.map((r) => r.at)) > 200 * DAY,
    'a long pause does not erase the history');
  // B's prune never touched A.
  assert.deepEqual((await rowsOf(a)).map((r) => r.id), second.map((r) => r.id));

  // Copies around midnight UTC belong to their UTC day, whatever the session
  // time zone is (Sydney here).
  const c = '00000000-0000-4000-8000-0000000000c3';
  await db.exec(`reset role; insert into auth.users values ('${c}');`);
  const midnight = (dayOf(now) - 20) * DAY;
  await seed(c, midnight - 1000);
  await seed(c, midnight + 1000);
  const keptC = await check(c, 'utc midnight');
  assert.equal(keptC.length, 3, 'two different UTC days plus today');

  // Malformed input and anonymous callers are rejected before any write.
  await as(a);
  const stable = (await rowsOf(a)).map((r) => r.id);
  await as(a);
  await assert.rejects(save('v2', 'not-a-hash'), /invalid backup/);
  await assert.rejects(save('v2', 30, {encoding: 'json'}), /invalid backup/);
  await assert.rejects(save('v2', 31, {size: 0}), /invalid backup/);
  await assert.rejects(save('v2', 32, {content: ''}), /invalid backup/);
  await assert.rejects(save('v2', 33, {device: 'x'.repeat(129)}), /invalid backup/);
  await assert.rejects(db.query('delete from public.todo_cloud_backups'));
  await db.query("select set_config('request.jwt.claim.sub', '', false)");
  await assert.rejects(save('v2', 40), /not authenticated/);
  assert.deepEqual((await rowsOf(a)).map((r) => r.id), stable);

  // v1 is unchanged and still usable by an older client: newest 14.
  await as(b);
  for (let n = 0; n < 20; n++) assert.equal(await save('v1', counter++), 'saved');
  assert.equal((await rowsOf(b)).length, 14);

  console.log('Todo cloud backup tiers SQL: OK');
} finally {
  await db.close();
}
