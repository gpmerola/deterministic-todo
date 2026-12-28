import assert from 'node:assert/strict';
import {readdir, readFile} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';

// Synthetic data only. Dates are relative to now(), like the function.
const directory = new URL('../../supabase/migrations/', import.meta.url);
const db = new PGlite();
const id = n => `00000000-0000-4000-8000-${String(n).padStart(12, '0')}`;
const A = id(1), B = id(2), PROJECT = id(50), SERIES = id(60), token = 'a'.repeat(64);
try {
  await db.exec(`create role anon; create role authenticated; create role service_role; create schema auth;
    create table auth.users(id uuid primary key);
    create function auth.uid() returns uuid language sql stable as $$select null::uuid$$;
    alter default privileges in schema public grant all on tables to anon, authenticated;
    alter default privileges in schema public grant all on functions to anon, authenticated;
    create publication supabase_realtime;
    insert into auth.users values ('${A}'), ('${B}');`);
  for (const name of (await readdir(directory)).filter(n => n.endsWith('.sql')).sort()) {
    await db.exec(await readFile(new URL(name, directory), 'utf8'));
  }
  await db.query(`insert into public.projects(id,user_id,name,position,logical_version,device_id)
    values ($1,$2,'Synthetic project',0,1,$2)`, [PROJECT, A]);

  // Local time in London of day D of the month M months ago, in microseconds.
  const at = async (months, rest) => (await db.query(`select (extract(epoch from
    ((date_trunc('month', now() at time zone 'Europe/London') - make_interval(months => $1) + $2::interval)
      at time zone 'Europe/London')) * 1000000)::bigint::text as us`, [months, rest])).rows[0].us;
  const add = async (n, title, completed, extra = {}) => {
    const row = {id: id(n), user_id: A, title, notes: 'DO NOT EXPORT', status: completed ? 'completed' : 'available',
      position: n, created_at: await at(14, '1 day'), updated_at: 1, completed_at: completed,
      logical_version: 1, device_id: A, ...extra};
    const keys = Object.keys(row);
    await db.query(`insert into public.tasks(${keys}) values (${keys.map((_, i) => `$${i + 1}`)})`, Object.values(row));
  };
  const last = await at(1, '3 days 12 hours');
  await add(100, 'Kept', last, {project_id: PROJECT, show_date: '2026-01-02'});
  await add(101, 'From AI', last, {external_source: 'agent:AI', external_id: 'x'});
  await add(102, 'Open', null);
  await add(103, 'Trashed', last, {deleted_at: last});
  await add(104, 'Foreign', last, {user_id: B});
  await add(105, 'Reference', last, {item_kind: 'reference'});
  await add(106, 'This month', await at(0, '0 seconds'));
  await add(107, 'Last instant', await at(0, '-1 second'));
  await add(108, 'First instant', await at(12, '0 seconds'));
  await add(109, 'Too old', await at(12, '-1 second'));
  for (const n of [110, 111]) {
    await add(n, `Series ${n}`, await at(1, `${n - 105} days`), {series_id: SERIES, occurrence_key: `k${n}`});
  }
  let op = 900;
  const receipt = (entity, payload, user = A) => db.query(
    `insert into public.sync_operations(operation_id,user_id,entity_id,operation,payload) values ($1,$2,$3,'upsert',$4)`,
    [id(op++), user, id(entity), payload]);
  const patch = {schema: 2, kind: 'patch', changed_fields: ['showDate', 'status']};
  await receipt(100, patch); await receipt(100, patch);
  await receipt(100, {...patch, changed_fields: ['title']});
  await receipt(100, {...patch, kind: 'create'});
  await receipt(100, {title: 'OLD FORMAT', showDate: '2026-01-01'});
  await receipt(100, patch, B);
  await receipt(110, patch);

  await db.query(`insert into public.second_brain_archive_grants(user_id,token_hash,expires_at)
    values ($1,sha256(convert_to($2,'UTF8')),now()+interval '1 day')`, [A, token]);
  const call = async () => (await db.query('select public.second_brain_archive_v1() as a')).rows[0].a;
  const header = value => db.query("select set_config('request.headers',$1,false)", [JSON.stringify(value)]);

  await db.exec('set role anon');
  await assert.rejects(call(), /not authorized/);
  for (const wrong of ['b'.repeat(64), 'short']) {
    await header({'x-second-brain-archive-token': wrong});
    await assert.rejects(call(), /not authorized/);
  }
  await header({'x-second-brain-token': token});
  await assert.rejects(call(), /not authorized/, 'the header of the hourly copy is not enough');
  await header({'x-second-brain-archive-token': token});
  const archive = await call();
  const tasks = archive.items.filter(i => i.type === 'task');
  assert.deepEqual(tasks.map(i => i.title).sort(), ['First instant', 'From AI', 'Kept', 'Last instant']);
  const kept = tasks.find(i => i.title === 'Kept');
  assert.equal(kept.project, 'Synthetic project');
  assert.equal(kept.planned, '2026-01-02');
  assert.equal(kept.date_changes, 2);
  assert.equal(kept.origin, 'utente');
  assert.equal(tasks.find(i => i.title === 'From AI').origin, 'AI');
  assert.equal(tasks.find(i => i.title === 'First instant').completed, archive.from);
  assert.deepEqual(archive.items.filter(i => i.type === 'series')
    .map(i => [i.id, i.title, i.count, i.date_changes]), [[SERIES, 'Series 111', 2, undefined]]);
  const months = archive.items.map(i => i.month);
  assert.deepEqual(months, [...months].sort().reverse(), 'newest month first');
  for (const text of ['DO NOT EXPORT', 'OLD FORMAT', 'Foreign']) {
    assert.ok(!JSON.stringify(archive).includes(text), text);
  }
  assert.deepEqual((await call()).items, archive.items, 'same state, same answer');

  for (const role of ['anon', 'authenticated']) {
    await db.exec(`reset role; set role ${role}`);
    await assert.rejects(db.query('select * from public.second_brain_archive_grants'), /permission denied/);
    await assert.rejects(db.query('delete from public.second_brain_archive_grants'), /permission denied/);
  }
  await assert.rejects(call(), /permission denied/, 'signed in clients have no use for it');
  await db.exec(`reset role; update public.second_brain_archive_grants set expires_at = now() - interval '1 second'; set role anon`);
  await assert.rejects(call(), /not authorized/);
  await db.exec('reset role; delete from public.second_brain_archive_grants; set role anon');
  await assert.rejects(call(), /not authorized/);
  console.log('Second Brain archive SQL: isolation, months, series, date changes, revocation OK');
} finally { await db.close(); }
