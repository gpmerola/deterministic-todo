import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readdir, readFile } from 'node:fs/promises';
import { PGlite } from '@electric-sql/pglite';

// Synthetic databases only. Every file of supabase/migrations is applied in
// order, as in production, to prove what the registry records.
const directory = new URL('../../supabase/migrations/', import.meta.url);
const REGISTRY = '202612060002_schema_migrations.sql';
const TIERS = '202612060001_todo_cloud_backup_tiers.sql';
const MARKER = '-- registry: everything above this line is the hashed body.\n';
const names = (await readdir(directory)).filter((n) => n.endsWith('.sql')).sort();
const files = Object.fromEntries(await Promise.all(names.map(
  async (name) => [name, await readFile(new URL(name, directory), 'utf8')])));
const bodyOf = (text) => (text.includes(MARKER) ? text.slice(0, text.indexOf(MARKER)) : text);
const sha = (text) => createHash('sha256').update(bodyOf(text)).digest('hex');
const registry = files[REGISTRY];
const earlier = names.filter((n) => n < REGISTRY);
// Scenarios 1 and 2 stop at the registry; later files are applied in 4.
const upToRegistry = names.filter((n) => n <= REGISTRY);
const later = names.filter((n) => n > REGISTRY);
assert.equal(earlier.length, 18, 'migrations older than the registry');

// Additive: nothing dropped, replaced or truncated; the only ALTER enables
// RLS on the table this file creates.
const statements = registry.replace(/--.*$/gm, '').replace(/\$\$[\s\S]*?\$\$/g, '$$$$');
assert.doesNotMatch(statements, /\bdrop\b/i, 'no drop');
assert.doesNotMatch(statements, /\btruncate\b/i, 'no truncate');
assert.doesNotMatch(statements, /\bcreate\s+or\s+replace\b/i, 'no replace');
assert.deepEqual((statements.match(/\balter\s+\w+\s+[\w.]+[^;]*/gi) ?? [])
  .map((s) => s.replace(/\s+/g, ' ').trim()),
  ['alter table public.schema_migrations enable row level security']);
// The body names every earlier migration with the hash of the file as it is
// in the repository today.
for (const name of earlier) {
  assert.ok(registry.includes(`'${name}',\n      '${sha(files[name])}'`), `retroactive ${name}`);
}
// Its own footer carries the hash of its own body.
assert.ok(registry.endsWith(
  `${MARKER}select public.register_schema_migration(\n  '${REGISTRY}',\n  '${sha(registry)}'\n);\n`));
// From the registry on, every migration registers itself.
for (const name of names.filter((n) => n > REGISTRY)) {
  assert.ok(files[name].includes(MARKER), `${name} registers itself`);
}

const prelude = `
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
`;
const rowsOf = async (db) => (await db.query(
  'select name, sha256, retroactive from public.schema_migrations order by name')).rows;
const user = '00000000-0000-4000-8000-0000000000a1';

// 1. Production today: everything except the tiered retention is applied.
{
  const db = new PGlite();
  try {
    await db.exec(prelude);
    for (const name of earlier.filter((n) => n !== TIERS)) await db.exec(files[name]);
    await db.exec(registry);
    const rows = await rowsOf(db);
    assert.deepEqual(rows.map((r) => r.name),
      [...earlier.filter((n) => n !== TIERS), REGISTRY], 'what is there, and only that');
    for (const row of rows) {
      assert.equal(row.sha256, sha(files[row.name]), `hash of ${row.name}`);
      assert.equal(row.retroactive, row.name !== REGISTRY, `retroactive flag of ${row.name}`);
    }

    // The tiered retention applied afterwards is registered by hand, once.
    await db.exec(files[TIERS]);
    const register = `select public.register_schema_migration('${TIERS}', '${sha(files[TIERS])}')`;
    await db.exec(register);
    await db.exec(register); // Twice is harmless.
    assert.equal((await rowsOf(db)).length, upToRegistry.length);
    assert.equal((await rowsOf(db)).find((r) => r.name === TIERS).retroactive, false);
    // A different content under a registered name is refused.
    await assert.rejects(
      db.exec(`select public.register_schema_migration('${TIERS}', '${'0'.repeat(64)}')`),
      /already registered with different content/);
    // Malformed names and hashes never enter the table.
    await assert.rejects(db.exec(
      `select public.register_schema_migration('Not A Migration', '${'0'.repeat(64)}')`));
    await assert.rejects(db.exec(
      `select public.register_schema_migration('202701010001_x.sql', 'nope')`));
    // The file cannot be applied twice by mistake.
    await assert.rejects(db.exec(registry), /already exists/);

    // Privileges: clients only read through the RPC.
    for (const role of ['anon', 'authenticated']) {
      for (const privilege of ['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE']) {
        assert.equal((await db.query('select has_table_privilege($1, $2, $3) as ok',
          [role, 'public.schema_migrations', privilege])).rows[0].ok, false,
        `${role} cannot ${privilege}`);
      }
      for (const fn of ['public.register_schema_migration(text,text)',
        'public.schema_migrations_has_function(text)']) {
        assert.equal((await db.query("select has_function_privilege($1, $2, 'EXECUTE') as ok",
          [role, fn])).rows[0].ok, false, `${role} cannot run ${fn}`);
      }
      assert.equal((await db.query("select has_function_privilege($1, $2, 'EXECUTE') as ok",
        [role, 'public.list_schema_migrations_v1()'])).rows[0].ok, role === 'authenticated');
    }
    await db.exec(`insert into auth.users values ('${user}'); set role authenticated;`);
    await assert.rejects(db.query('select * from public.schema_migrations'));
    await assert.rejects(db.query(
      `select public.register_schema_migration('202701010001_x.sql', '${'0'.repeat(64)}')`));
    // Without a signed-in user the list is empty.
    assert.equal((await db.query('select * from public.list_schema_migrations_v1()')).rows.length, 0);
    await db.query("select set_config('request.jwt.claim.sub', $1, false)", [user]);
    const listed = (await db.query('select * from public.list_schema_migrations_v1()')).rows;
    assert.deepEqual(listed.map((r) => r.name), upToRegistry);
    assert.deepEqual(listed.map((r) => r.sha256), upToRegistry.map((n) => sha(files[n])));
    assert.ok(listed.every((r) => r.applied_at instanceof Date));
  } finally {
    await db.close();
  }
}

// 2. Tiered retention applied before the registry: found and recorded.
{
  const db = new PGlite();
  try {
    await db.exec(prelude);
    for (const name of earlier) await db.exec(files[name]);
    await db.exec(registry);
    const rows = await rowsOf(db);
    assert.deepEqual(rows.map((r) => r.name), upToRegistry);
    assert.equal(rows.find((r) => r.name === TIERS).retroactive, true);
    // 4. Every later migration applies on top and registers itself, once.
    for (const name of later) await db.exec(files[name]);
    for (const name of later) await db.exec(files[name]);
    const all = await rowsOf(db);
    assert.deepEqual(all.map((r) => r.name), names);
    for (const name of later) {
      const row = all.find((r) => r.name === name);
      assert.equal(row.sha256, sha(files[name]), `hash of ${name}`);
      assert.equal(row.retroactive, false, `${name} registers itself`);
    }
    // 202612090001: the web Calendar copy and its queue reach Realtime.
    const published = (await db.query(
      "select tablename from pg_publication_tables where pubname = 'supabase_realtime' order by 1")).rows
      .map((r) => r.tablename);
    // 202612130001: new agent proposals reach the open app.
    for (const table of ['agenda_requests', 'agenda_snapshots', 'agent_proposals']) {
      assert.ok(published.includes(table), `${table} in supabase_realtime`);
    }
    assert.ok(!published.includes('agenda_events'), 'agenda_events stays out');
  } finally {
    await db.close();
  }
}

// 3. A database with only part of the history: nothing is invented.
{
  const db = new PGlite();
  try {
    await db.exec(prelude);
    await db.exec(files[names[0]]);
    await db.exec(registry);
    assert.deepEqual((await rowsOf(db)).map((r) => r.name), [names[0], REGISTRY]);
  } finally {
    await db.close();
  }
}

console.log('Schema migrations registry SQL: OK');
