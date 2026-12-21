import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';

// Synthetic data only: no production credential, account or content.
const db = new PGlite();
try {
  await db.exec(`create role anon; create role authenticated; create role service_role;
    create schema auth;
    create table auth.users(id uuid primary key, email text);
    create function auth.uid() returns uuid language sql
      as $$select nullif(current_setting('test.uid', true), '')::uuid$$;
    alter default privileges in schema public grant all on tables to anon, authenticated;
    alter default privileges in schema public grant all on functions to anon, authenticated;
    grant usage on schema public to anon, authenticated, service_role;`);
  for (const name of ['202608040001_initial', '202608040002_todoist_import',
    '202608080001_references', '202610040001_agenda_mirror', '202612040001_agent_api',
    '202612060002_schema_migrations']) {
    await db.exec(await readFile(new URL(`../../supabase/migrations/${name}.sql`, import.meta.url), 'utf8'));
  }
  // Archived, never applied: kept working for the day it comes back.
  await db.exec(await readFile(new URL(
    '../../supabase/archived_migrations/202612130001_agent_proposals.sql', import.meta.url), 'utf8'));
  const a = '00000000-0000-4000-8000-00000000000a';
  const b = '00000000-0000-4000-8000-00000000000b';
  const task = '00000000-0000-4000-8000-0000000000d1';
  const foreign = '00000000-0000-4000-8000-0000000000d2';
  await db.query("insert into auth.users values ($1,'a@example.test'),($2,'b@example.test')", [a, b]);
  const issue = async (label, scopes) => (await db.query(
    'select public.agent_api_issue_token_v1($1,$2,30,$3) as t', [label, scopes, 'a@example.test'])).rows[0].t;
  const writer = await issue('Claude', ['tasks:read', 'tasks:write']);
  const reader = await issue('reader', ['tasks:read']);
  await db.query(`insert into public.tasks(id,user_id,title,status,position,created_at,updated_at,logical_version,device_id)
    values ($1,$3,'Synthetic task','inbox',1,1,1,3,$3),($2,$4,'Other owner task','inbox',1,1,1,4,$4)`,
    [task, foreign, a, b]);

  await db.exec('set role service_role');
  const auth = async token => (await db.query('select * from public.agent_api_authenticate_v1($1)', [token])).rows[0];
  const w = await auth(writer);
  const r = await auth(reader);
  const propose = async (token, kind, id, fields, reason) => (await db.query(
    'select public.agent_api_propose_v1($1,$2,$3,$4,$5) as r', [token, kind, id, fields, reason])).rows[0].r;

  // Agents can no longer write tasks directly.
  await assert.rejects(db.query("select public.agent_api_task_write_v1($1,'create',null,'{\"title\":\"x\"}')",
    [w.token_id]), /permission denied/);

  await assert.rejects(propose(r.token_id, 'task.create', null, {title: 'x'}), /not authorized/);
  await assert.rejects(propose(w.token_id, 'task.create', null, {title: 'x', user_id: b}), /field not allowed/);
  await assert.rejects(propose(w.token_id, 'task.create', null, {notes: 'x'}), /title is required/);
  await assert.rejects(propose(w.token_id, 'task.create', null, {title: 'x', show_date: '2026-02-30'}));
  await assert.rejects(propose(w.token_id, 'task.complete', task, {title: 'x'}), /no fields/);
  await assert.rejects(propose(w.token_id, 'task.update', foreign, {title: 'hijack'}), /unknown task/);
  await assert.rejects(propose(w.token_id, 'task.update', task, {}), /nothing to update/);
  await assert.rejects(propose(w.token_id, 'task.drop', task, {}), /unknown proposal kind/);
  await assert.rejects(propose(w.token_id, 'task.create', null, {title: 'x'}, 'r'.repeat(501)), /reason/);

  const created = await propose(w.token_id, 'task.create', null,
    {title: 'Synthetic proposal', show_date: '2099-03-01', priority: 4}, 'Dal riepilogo email');
  assert.equal(created.status, 'pending');
  assert.match(created.task_id, /^[0-9a-f-]{36}$/);
  const done = await propose(w.token_id, 'task.complete', task, {});
  assert.equal(done.task_id, task);

  await db.exec('reset role');
  const rows = (await db.query('select * from public.agent_proposals order by created_at, id')).rows;
  assert.equal(rows.length, 2);
  assert.equal(rows[0].agent_label, 'Claude');
  assert.equal((await db.query('select title from public.tasks where id=$1', [task])).rows[0].title,
    'Synthetic task', 'a proposal changes nothing by itself');
  assert.equal((await db.query('select count(*)::int n from public.tasks')).rows[0].n, 2);
  const log = (await db.query('select action, detail from public.agent_api_audit order by id')).rows;
  assert.deepEqual(log.map(x => x.action), ['proposal.task.create', 'proposal.task.complete']);
  assert.equal(JSON.stringify(log).includes('Synthetic proposal'), false, 'no titles in the log');

  // The agent reads only status of its own proposals.
  await db.exec('set role service_role');
  const mine = (await db.query('select public.agent_api_proposals_v1($1) as r', [w.token_id])).rows[0].r;
  assert.equal(mine.length, 2);
  assert.equal(JSON.stringify(mine).includes('Synthetic proposal'), false);
  assert.deepEqual((await db.query('select public.agent_api_proposals_v1($1) as r', [r.token_id])).rows[0].r, []);
  await assert.rejects(db.query("select public.agent_proposal_decide_v1($1,'approved')", [created.proposal_id]),
    /permission denied/, 'agents cannot decide');

  // The owner decides from the app; another account cannot.
  const asUser = async (uid, sql, params) => {
    await db.exec('reset role');
    await db.query("select set_config('test.uid', $1, false)", [uid]);
    await db.exec('set role authenticated');
    try { return (await db.query(sql, params)).rows; } finally { await db.exec('reset role'); }
  };
  assert.equal((await asUser(b, 'select * from public.agent_proposals')).length, 0, 'RLS');
  await assert.rejects(asUser(b, "select public.agent_proposal_decide_v1($1,'approved')", [created.proposal_id]),
    /unknown proposal/);
  await assert.rejects(asUser(a, "update public.agent_proposals set status='approved'"), /permission denied/);
  await assert.rejects(asUser(a, "insert into public.agent_proposals(user_id,agent_label,kind,task_id) values ($1,'x','task.create',$1)", [a]),
    /permission denied/);
  assert.equal((await asUser(a, 'select * from public.agent_proposals')).length, 2);
  await assert.rejects(asUser(a, "select public.agent_proposal_decide_v1($1,'maybe')", [created.proposal_id]), /decision/);
  assert.equal((await asUser(a, "select public.agent_proposal_decide_v1($1,'approved') d", [created.proposal_id]))[0].d,
    'approved');
  assert.equal((await asUser(a, "select public.agent_proposal_decide_v1($1,'approved') d", [created.proposal_id]))[0].d,
    'approved', 'idempotent');
  assert.equal((await asUser(a, "select public.agent_proposal_decide_v1($1,'rejected') d", [created.proposal_id]))[0].d,
    'approved', 'a decision is final');
  assert.equal((await asUser(a, "select public.agent_proposal_decide_v1($1,'rejected') d", [done.proposal_id]))[0].d,
    'rejected');
  const decided = (await db.query('select status, decided_at from public.agent_proposals order by created_at, id')).rows;
  assert.ok(decided.every(x => x.decided_at));

  // Pending limit.
  await db.query(`insert into public.agent_proposals(user_id,agent_label,kind,task_id)
    select $1,'Claude','task.complete',$2 from generate_series(1,200)`, [a, task]);
  await db.exec('set role service_role');
  await assert.rejects(propose(w.token_id, 'task.complete', task, {}), /too many pending/);
  console.log('Agent proposals SQL: no direct writes, validation, isolation, RLS, decisions, log, limit OK');
} finally { await db.close(); }
