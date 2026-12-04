import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';

// Synthetic data only: no production credential, account or content.
const db = new PGlite();
try {
  await db.exec(`create role anon; create role authenticated; create role service_role;
    create schema auth;
    create table auth.users(id uuid primary key, email text);
    create function auth.uid() returns uuid language sql as $$select null::uuid$$;
    alter default privileges in schema public grant all on tables to anon, authenticated;
    alter default privileges in schema public grant all on functions to anon, authenticated;
    grant usage on schema public to anon, authenticated, service_role;`);
  for (const name of ['202608040001_initial', '202608040002_todoist_import',
    '202608080001_references', '202610040001_agenda_mirror', '202612040001_agent_api']) {
    await db.exec(await readFile(new URL(`../../supabase/migrations/${name}.sql`, import.meta.url), 'utf8'));
  }
  const a = '00000000-0000-4000-8000-00000000000a';
  const b = '00000000-0000-4000-8000-00000000000b';
  const project = '00000000-0000-4000-8000-0000000000c1';
  const otherProject = '00000000-0000-4000-8000-0000000000c2';
  const recurring = '00000000-0000-4000-8000-0000000000d1';
  const foreign = '00000000-0000-4000-8000-0000000000d2';
  await db.query("insert into auth.users values ($1,'a@example.test')", [a]);
  // With a single account the email is optional.
  assert.match((await db.query("select public.agent_api_issue_token_v1('x', array['tasks:read']) as t")).rows[0].t,
    /^tda_/);
  await db.query('delete from public.agent_api_tokens');
  await db.query('delete from auth.users');
  await db.query("insert into auth.users values ($1,'a@example.test'),($2,'b@example.test')", [a, b]);
  await assert.rejects(db.query("select public.agent_api_issue_token_v1('x', array['tasks:read'])"),
    /more than one account/);
  await assert.rejects(db.query(
    "select public.agent_api_issue_token_v1('bad', array['patients:read'], 30, 'a@example.test')"));
  const issue = async (label, scopes) => (await db.query(
    'select public.agent_api_issue_token_v1($1,$2,30,$3) as t', [label, scopes, 'a@example.test'])).rows[0].t;
  const reader = await issue('dot read', ['tasks:read', 'calendar:read']);
  const writer = await issue('dot write', ['tasks:read', 'tasks:write']);
  assert.match(writer, /^tda_[a-f0-9]{64}$/);
  const stored = (await db.query('select encode(token_hash,\'hex\') h from public.agent_api_tokens')).rows;
  assert.equal(JSON.stringify(stored).includes(writer.slice(4)), false, 'only the hash is stored');

  await db.query(`insert into public.projects(id,user_id,name,position,logical_version,device_id)
    values ($1,$3,'Synthetic project',1,1,$3),($2,$4,'Other owner',1,1,$4)`, [project, otherProject, a, b]);
  await db.query(`insert into public.tasks(id,user_id,title,notes,status,show_date,position,recurrence,series_id,
    created_at,updated_at,logical_version,device_id) values
    ($1,$3,'Synthetic recurring','PRIVATE NOTE','scheduled','2099-01-01',1,'every day',$1,1,1,7,$3),
    ($2,$4,'Other owner task',null,'inbox',null,1,null,null,1,1,50,$4)`, [recurring, foreign, a, b]);

  // Clients cannot reach any of it.
  for (const role of ['anon', 'authenticated']) {
    await db.exec(`set role ${role}`);
    await assert.rejects(db.query('select * from public.agent_api_tokens'));
    await assert.rejects(db.query('select * from public.agent_api_authenticate_v1($1)', [writer]));
    await assert.rejects(db.query("select public.agent_api_issue_token_v1('y', array['tasks:read'],1,'a@example.test')"));
    await db.exec('reset role');
  }

  await db.exec('set role service_role');
  await assert.rejects(db.query("select public.agent_api_issue_token_v1('y', array['tasks:read'],1,'a@example.test')"),
    undefined, 'service role cannot issue tokens');
  await assert.rejects(db.query('select * from public.agent_api_authenticate_v1($1)', ['tda_' + 'f'.repeat(64)]),
    /not authorized/);
  await assert.rejects(db.query('select * from public.agent_api_authenticate_v1($1)', ['garbage']), /not authorized/);
  const auth = async token => (await db.query('select * from public.agent_api_authenticate_v1($1)', [token])).rows[0];
  const w = await auth(writer);
  const r = await auth(reader);
  assert.equal(w.user_id, a);
  assert.deepEqual(r.scopes, ['tasks:read', 'calendar:read']);

  const admin = async (sql, params) => {
    await db.exec('reset role');
    try { return (await db.query(sql, params)).rows; } finally { await db.exec('set role service_role'); }
  };
  const write = async (token, op, id, fields) => (await db.query(
    'select public.agent_api_task_write_v1($1,$2,$3,$4) as r', [token, op, id, fields])).rows[0].r;
  await assert.rejects(write(r.token_id, 'create', null, {title: 'x'}), /not authorized/, 'read token cannot write');
  await assert.rejects(write(w.token_id, 'create', null, {title: 'x', user_id: b}), /field not allowed/);
  await assert.rejects(write(w.token_id, 'create', null, {title: '  '}), /title/);
  await assert.rejects(write(w.token_id, 'create', null, {title: 'x', show_date: '2026-02-30'}));
  await assert.rejects(write(w.token_id, 'create', null, {title: 'x', project_id: otherProject}), /unknown project/);

  const created = await write(w.token_id, 'create', null,
    {title: 'Synthetic agent task', show_date: '2099-03-01', priority: 4, project_id: project, notes: 'n'});
  assert.equal(created.version, 8, 'above every version of the owner');
  let row = (await admin('select * from public.tasks where id=$1', [created.id]))[0];
  assert.equal(row.user_id, a);
  assert.equal(row.status, 'scheduled');
  assert.equal(row.device_id, w.token_id);
  assert.equal(Number(row.position), 1025);
  assert.ok(Number(row.created_at) > 1e15, 'microseconds');

  const updated = await write(w.token_id, 'update', created.id, {show_date: null});
  assert.equal(updated.version, 9);
  row = (await admin('select status, show_date from public.tasks where id=$1', [created.id]))[0];
  assert.deepEqual([row.status, row.show_date], ['inbox', null]);
  await write(w.token_id, 'complete', created.id, {});
  row = (await admin('select status, completed_at from public.tasks where id=$1', [created.id]))[0];
  assert.equal(row.status, 'completed');
  await assert.rejects(write(w.token_id, 'update', created.id, {title: 'y'}), /deleted or completed/);
  await write(w.token_id, 'reopen', created.id, {});
  await write(w.token_id, 'delete', created.id, {});
  await write(w.token_id, 'restore', created.id, {});
  await assert.rejects(write(w.token_id, 'complete', recurring, {}), /recurring/);
  await assert.rejects(write(w.token_id, 'update', recurring, {show_date: '2099-02-02'}), /recurring/);
  await write(w.token_id, 'update', recurring, {title: 'Renamed recurring'});
  await assert.rejects(write(w.token_id, 'update', foreign, {title: 'hijack'}), /unknown task/);
  assert.equal((await admin('select title from public.tasks where id=$1', [foreign]))[0].title,
    'Other owner task');

  const list = (await db.query('select public.agent_api_tasks_v1($1) as r', [a])).rows[0].r;
  assert.equal(list.tasks.length, 2);
  assert.equal(JSON.stringify(list).includes('PRIVATE NOTE'), false, 'notes are never read');
  assert.equal(list.tasks.find(t => t.id === recurring).has_notes, true);
  assert.equal(list.projects.length, 1);
  assert.equal(JSON.stringify(list).includes('Other owner'), false);
  const filtered = (await db.query("select public.agent_api_tasks_v1($1,false,null,null,null,'renamed') as r", [a])).rows[0].r;
  assert.equal(filtered.tasks.length, 1);

  const log = (await admin('select action, target, detail from public.agent_api_audit order by id'));
  assert.deepEqual(log.map(x => x.action), ['task.create', 'task.update', 'task.complete', 'task.reopen',
    'task.delete', 'task.restore', 'task.update']);
  assert.equal(JSON.stringify(log).includes('Synthetic agent task'), false, 'no titles in the log');

  // Budget: 300 recorded actions per hour.
  await db.exec('reset role');
  await db.query(`insert into public.agent_api_audit(user_id, token_id, action)
    select $1, $2, 'tasks.read' from generate_series(1, 300)`, [a, w.token_id]);
  await db.exec('set role service_role');
  await assert.rejects(write(w.token_id, 'update', recurring, {title: 'again'}), /budget/);

  // Mirror: Semble titles hidden, skipped account left out.
  await db.exec('reset role');
  await db.query(`insert into public.agenda_snapshots(user_id,device_id,window_start,window_end,calendars)
    values ($1,'synthetic','2099-01-01','2099-02-01',$2)`, [a, JSON.stringify([
      {key: 'g', name: 'Personale', account: 'a@example.test'},
      {key: 'w', name: 'Lavoro', account: 'work@example.test'},
      {key: 's', name: 'Semble', account: 'a@example.test'}])]);
  await db.query(`insert into public.agenda_events(user_id,instance_key,calendar_keys,title,starts_at,ends_at,meeting_url) values
    ($1,'g1','["g"]','Google event','2099-01-02T10:00Z','2099-01-02T11:00Z',null),
    ($1,'w1','["w"]','Work meeting','2099-01-02T12:00Z','2099-01-02T13:00Z','https://private.example'),
    ($1,'s1','["s"]','Patient Name (15 min)','2099-01-02T14:00Z','2099-01-02T14:30Z',null),
    ($1,'semble-booking:1','[]','Follow-up','2099-01-03T09:00Z','2099-01-03T09:30Z',null),
    ($1,'semble-booking:cancelled:2','[]','Annullata','2099-01-03T10:00Z','2099-01-03T10:30Z',null)`, [a]);
  await db.exec('set role service_role');
  const mirror = (await db.query("select public.agent_api_mirror_v1($1,'2099-01-01','2099-01-10','A@example.test') as r",
    [a])).rows[0].r;
  assert.deepEqual(mirror.events.map(e => [e.id, e.title]), [
    ['w1', 'Work meeting'], ['s1', 'Visita Semble'], ['semble-booking:1', 'Visita Semble']]);
  assert.equal(JSON.stringify(mirror).includes('Patient Name'), false);
  assert.equal(JSON.stringify(mirror).includes('private.example'), false);

  // Revocation and expiry.
  await db.exec('reset role');
  assert.equal((await db.query("select public.agent_api_revoke_token_v1('dot read') as r")).rows[0].r, true);
  await db.query("update public.agent_api_tokens set expires_at = now() - interval '1 second' where label='dot write'");
  await db.exec('set role service_role');
  await assert.rejects(auth(reader), /not authorized/);
  await assert.rejects(auth(writer), /not authorized/);
  await assert.rejects(write(w.token_id, 'create', null, {title: 'late'}), /not authorized/);
  console.log('Agent API SQL: scopes, isolation, Lamport, recurring guard, log, budget, mirror privacy, revocation OK');
} finally { await db.close(); }
