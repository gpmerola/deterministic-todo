import assert from 'node:assert/strict';
import { readdir, readFile } from 'node:fs/promises';
import { PGlite } from '@electric-sql/pglite';

// Build 367: Calendar copy by differences. Synthetic data only; every
// migration applied in order, as in production.
const directory = new URL('../../supabase/migrations/', import.meta.url);
const names = (await readdir(directory)).filter((n) => n.endsWith('.sql')).sort();
const NAME = '202612100002_agenda_snapshot_delta.sql';
const body = (await readFile(new URL(NAME, directory), 'utf8'))
  .replace(/--.*$/gm, '').replace(/\$\$[\s\S]*?\$\$/g, '$$$$');
assert.doesNotMatch(body, /\b(drop|truncate)\b/i, 'nothing dropped');
const alters = body.match(/\balter\s+\w+\s+[\w.]+[^;]*/gi) ?? [];
assert.deepEqual(alters.map((s) => s.replace(/\s+/g, ' ').trim()),
  ['alter table public.agenda_snapshots add column if not exists events_digest text']);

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
  for (const name of names) await db.exec(await readFile(new URL(name, directory), 'utf8'));

  for (const role of ['anon', 'authenticated']) {
    for (const fn of ['replace_agenda_snapshot_v1', 'apply_agenda_snapshot_delta_v1']) {
      assert.equal((await db.query(`select has_function_privilege($1, 'public.${fn}(jsonb)', 'EXECUTE') as ok`,
        [role])).rows[0].ok, role === 'authenticated', `${role} ${fn}`);
    }
    for (const privilege of ['INSERT', 'UPDATE', 'DELETE', 'TRUNCATE']) {
      assert.equal((await db.query('select has_table_privilege($1, $2, $3) as ok',
        [role, 'public.agenda_events', privilege])).rows[0].ok, false, `${role} cannot ${privilege}`);
    }
  }

  const a = '00000000-0000-4000-8000-0000000000c1';
  const b = '00000000-0000-4000-8000-0000000000c2';
  await db.exec(`insert into auth.users values ('${a}'), ('${b}'); set role authenticated;`);
  const as = (user) => db.query("select set_config('request.jwt.claim.sub', $1, false)", [user]);
  const event = (key, title) => ({
    instance_key: key, calendar_keys: ['c1'], title,
    starts_at: '2026-12-11T09:00:00Z', ends_at: '2026-12-11T10:00:00Z', all_day: false,
  });
  const meta = {
    device_id: 'device', zone_label: 'Europe/London · UTC+0',
    window_start: '2026-11-10T00:00:00Z', window_end: '2027-03-10T00:00:00Z',
    calendars: [{key: 'c1', name: 'Sintetico'}], task_links: [],
  };
  const replace = (events, digest) => db.query('select public.replace_agenda_snapshot_v1($1::jsonb)',
    [JSON.stringify({...meta, events, ...(digest ? {events_digest: digest} : {})})]);
  const delta = async (upserts, deletes, base, digest, extra = {}) => (await db.query(
    'select public.apply_agenda_snapshot_delta_v1($1::jsonb) as ok',
    [JSON.stringify({...meta, ...extra, upserts, deletes, base_digest: base, events_digest: digest})])).rows[0].ok;
  const titles = async () => (await db.query(
    'select instance_key, title from public.agenda_events order by instance_key')).rows
    .map((r) => `${r.instance_key}=${r.title}`);
  const digest = async () => (await db.query('select events_digest from public.agenda_snapshots')).rows[0]?.events_digest;

  await as(b);
  await replace([event('x', 'Altro utente')], 'db');

  await as(a);
  // An old phone sends no digest: a delta never applies over its copy.
  await replace([event('e1', 'Uno'), event('e2', 'Due')]);
  assert.equal(await digest(), null);
  assert.equal(await delta([], [], null, 'd1'), false);
  assert.equal(await delta([], [], 'anything', 'd1'), false);

  await replace([event('e1', 'Uno'), event('e2', 'Due')], 'd1');
  assert.equal(await digest(), 'd1');
  // Wrong base: nothing changes.
  assert.equal(await delta([event('e3', 'Tre')], ['e1'], 'other', 'd2'), false);
  assert.deepEqual(await titles(), ['e1=Uno', 'e2=Due']);
  assert.equal(await digest(), 'd1');

  // Matching base: add, change and remove in one step.
  assert.equal(await delta([event('e2', 'Due bis'), event('e3', 'Tre')], ['e1'], 'd1', 'd2',
    {task_links: ['task:t1']}), true);
  assert.deepEqual(await titles(), ['e2=Due bis', 'e3=Tre']);
  const snap = (await db.query('select events_digest, task_links from public.agenda_snapshots')).rows[0];
  assert.equal(snap.events_digest, 'd2');
  assert.deepEqual(snap.task_links, ['task:t1']);
  // The old base no longer applies.
  assert.equal(await delta([], ['e2'], 'd1', 'd3'), false);
  assert.deepEqual(await titles(), ['e2=Due bis', 'e3=Tre']);

  // The other user is untouched and cannot be targeted.
  await as(b);
  assert.deepEqual(await titles(), ['x=Altro utente']);
  assert.equal(await delta([], ['x'], 'd2', 'z'), false);
  assert.deepEqual(await titles(), ['x=Altro utente']);

  // Too many changes are refused whole.
  await as(a);
  await assert.rejects(delta(Array.from({length: 5001}, (_, i) => event(`n${i}`, 'N')), [], 'd2', 'd4'),
    /delta too large/);
  await assert.rejects(delta(Array.from({length: 4999}, (_, i) => event(`n${i}`, 'N')), [], 'd2', 'd4'),
    /snapshot too large/);
  assert.equal(await digest(), 'd2', 'a refused delta changes nothing');

  // Unauthenticated.
  await as('');
  await assert.rejects(delta([], [], 'd2', 'd5'), /not authenticated/);
} finally {
  await db.close();
}
console.log('agenda snapshot delta: ok');
