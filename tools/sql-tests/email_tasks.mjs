import assert from 'node:assert/strict';
import {readdir, readFile} from 'node:fs/promises';
import {PGlite} from '@electric-sql/pglite';

// Synthetic data only.
const db = new PGlite();
try {
  await db.exec(`create role anon; create role authenticated; create role service_role;
    create schema auth; create table auth.users(id uuid primary key, email text);
    create function auth.uid() returns uuid language sql stable as $$
      select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
    alter default privileges in schema public grant all on tables to anon, authenticated;
    alter default privileges in schema public grant all on functions to anon, authenticated;
    grant usage on schema auth to anon, authenticated;
    grant usage on schema public to anon, authenticated;
    create publication supabase_realtime;`);
  const dir = new URL('../../supabase/migrations/', import.meta.url);
  for (const name of (await readdir(dir)).filter(n => n.endsWith('.sql')).sort()) {
    await db.exec(await readFile(new URL(name, dir), 'utf8'));
  }
  const a = '00000000-0000-4000-8000-00000000000a', b = '00000000-0000-4000-8000-00000000000b';
  const token = 'a'.repeat(64);
  await db.query('insert into auth.users(id) values ($1),($2)', [a, b]);
  await db.query(`insert into public.tasks(id,user_id,title,status,position,created_at,updated_at,
    logical_version,device_id) values ($1,$1,'Mine','inbox',5,1,1,41,$1)`, [a]);
  await db.query(`insert into public.email_task_grants(user_id,token_hash,expires_at)
    values ($1,sha256(convert_to($2,'UTF8')),now()+interval '1 day')`, [a, token]);

  const as = async (role, sub, work) => {
    await db.query("select set_config('request.jwt.claim.sub',$1,false)", [sub ?? '']);
    await db.exec(`set role ${role}`);
    try { return await work(); } finally { await db.exec('reset role'); }
  };
  const header = value => db.query("select set_config('request.headers',$1,false)",
    [JSON.stringify({'x-email-task-token': value})]);
  const create = payload => as('anon', null, async () =>
    (await db.query('select public.email_task_create_v1($1) r', [payload])).rows[0].r);
  const draft = {to: 'anna@example.test', subject: 'Re: Synthetic', body: 'Dear Anna',
    rfc_message_id: '<x@example.test>', cc: 'bea@example.test, carl@example.test'};
  const mail = (thread, message, extra = {}) =>
    ({thread_id: thread, message_id: message, title: 'Rispondere ad Anna', ...extra});

  await header('b'.repeat(64));
  await assert.rejects(create(mail('aaaaaa1', 'bbbbbb1')), /not authorized/);
  await header(token);
  const publish = cards => as('anon',null,()=>db.query(
    'select public.sb_card_index_v1($1::jsonb)', [JSON.stringify(cards)]));
  const index = user => as('authenticated', user, async () =>
    (await db.query("select * from public.user_preferences where key='sb_index:v1'")).rows);
  const cards = [{doc:'synthetic',title:'Giardino'}];
  await header('b'.repeat(64));
  await assert.rejects(publish(cards), /not authorized/);
  await header(token);
  for (const invalid of [null,{},[{}],[{doc:'../x',title:'X'}],[{...cards[0],notes:'x'}],
    [{...cards[0],title:'X'.repeat(161)}],Array(101).fill(cards[0])]) {
    await assert.rejects(publish(invalid));
  }
  await publish(cards);
  const saved = (await index(a))[0];
  assert.deepEqual(saved.value.cards,cards);
  assert.equal(saved.value.until-Number(saved.changed_at), 259200000);
  assert.deepEqual(await index(b),[]);
  await publish(cards);
  assert.equal((await index(a))[0].changed_at,saved.changed_at);
  await publish([]);
  assert.deepEqual((await index(a))[0].value.cards,[]);
  await assert.rejects(as('authenticated',a,()=>db.query("select public.sb_card_index_v1('[]')")));
  const first = await create(mail('aaaaaa1', 'bbbbbb1', {notes: 'Contesto', draft}));
  assert.equal(first.status, 'created');
  const row = (await db.query('select * from public.tasks where id=$1', [first.id])).rows[0];
  assert.equal(row.external_source, 'agent:AI', 'the server sets the mark');
  assert.equal(row.user_id, a); assert.equal(row.status, 'proposed'); assert.equal(row.show_date, null);
  assert.equal(Number(row.logical_version), 42);
  assert.equal((await create(mail('aaaaaa1', 'bbbbbb1'))).status, 'duplicate');
  assert.equal((await create(mail('aaaaaa1', 'bbbbbb2'))).status, 'open');
  await db.query('update public.tasks set status=$2, completed_at=9 where id=$1', [first.id, 'completed']);
  assert.equal((await create(mail('aaaaaa1', 'bbbbbb1'))).status, 'duplicate', 'completed is not recreated');
  const second = await create(mail('aaaaaa1', 'bbbbbb3', {source: 'mine', user_id: b}));
  assert.equal(second.status, 'created', 'a new message after completion');
  assert.equal((await db.query('select external_source s, user_id u from public.tasks where id=$1',
    [second.id])).rows[0].s, 'agent:AI', 'the caller cannot hide the origin or choose the owner');
  assert.equal((await db.query('select title from public.tasks where id=$1', [a])).rows[0].title, 'Mine');
  // An update of the Second Brain: beside the open task, once, never with a draft.
  const memory = await create(mail('aaaaaa1', 'bbbbbb3', {kind: 'memory', draft}));
  assert.equal(memory.status, 'created');
  assert.equal((await create(mail('aaaaaa1', 'bbbbbb3', {kind: 'memory'}))).status, 'duplicate');
  assert.equal((await db.query('select count(*)::int n from public.email_drafts where task_id=$1', [memory.id])).rows[0].n, 0);
  await assert.rejects(create(mail('aaaaaa1', 'bbbbbb3', {kind: 'other'})), /kind/);
  // A bad draft refuses the whole call: no task without its draft.
  for (const bad of [{...draft, to: 'a@x.test, b@y.test'}, {...draft, subject: 'x\r\nBcc: b@y.test'},
    {...draft, cc: 'b@y.test\r\nBcc: c@y.test'},
    {...draft, body: ''}]) {
    await assert.rejects(create(mail('aaaaaa2', 'bbbbbb4', {draft: bad})));
  }
  await assert.rejects(create(mail('NOT-HEX', 'bbbbbb4')), /identifiers/);
  await assert.rejects(create(mail('aaaaaa2', 'bbbbbb4', {title: ' '})), /title/);
  assert.equal((await db.query("select count(*)::int n from public.tasks where external_id like 'aaaaaa2%'")).rows[0].n, 0);

  // The key opens nothing else.
  for (const sql of ['select * from public.tasks', 'delete from public.tasks']) {
    const rows = await as('anon', null, () => db.query(sql).then(r => r.rows, () => []));
    assert.deepEqual(rows, []);
  }
  for (const role of ['anon', 'authenticated']) {
    await assert.rejects(as(role, a, () => db.query('select * from public.email_task_grants')));
  }
  await assert.rejects(as('anon', null, () => db.query('select * from public.email_drafts')));
  await assert.rejects(as('authenticated', a, () => db.query('select public.email_task_create_v1($1)', [mail('a1a1a1', 'b1b1b1')])));

  // Drafts: owner only, no direct change, sent at most once.
  const drafts = sub => as('authenticated', sub, async () =>
    (await db.query('select * from public.email_drafts')).rows);
  assert.equal((await drafts(a))[0].cc_addresses, draft.cc);
  assert.equal((await drafts(a)).length, 1); assert.equal((await drafts(b)).length, 0);
  await assert.rejects(as('authenticated', a, () => db.query("update public.email_drafts set status='ready'")));
  const claim = sub => as('authenticated', sub, async () =>
    (await db.query('select public.email_draft_claim_v1($1) r', [first.id])).rows[0].r);
  const finish = (sub, s) => as('authenticated', sub, async () =>
    (await db.query('select public.email_draft_finish_v1($1,$2) r', [first.id, s])).rows[0].r);
  await assert.rejects(as('anon', null, () => db.query('select public.email_draft_claim_v1($1)', [first.id])));
  assert.equal(await claim(b), false);
  assert.equal(await claim(a), true); assert.equal(await claim(a), false, 'no double send');
  assert.equal(await finish(b, 'ready'), false);
  assert.equal(await finish(a, 'ready'), true); assert.equal(await claim(a), true);
  assert.equal(await finish(a, 'sent'), true);
  assert.equal(await claim(a), false); assert.equal(await finish(a, 'ready'), false, 'sent is final');
  await db.query('delete from public.tasks where id=$1', [first.id]);
  assert.equal((await drafts(a)).length, 0, 'the draft goes with its task');

  // Switch and spending: the script reports and obeys, only the user decides.
  const sync = payload => as('anon', null, async () =>
    (await db.query('select public.ai_script_sync_v1($1) r', [payload])).rows[0].r);
  const month = (await db.query("select to_char(now() at time zone 'Europe/London','YYYY-MM') m")).rows[0].m;
  assert.deepEqual(await sync({month, usd: 0.5, balance: '4.20', currency: 'USD', balance_at: 1000}), {enabled: true});
  assert.deepEqual(await sync({month, usd: 0.6}), {enabled: true});
  const own = (sub, table) => as('authenticated', sub, async () =>
    (await db.query(`select * from public.${table}`)).rows);
  assert.equal((await own(a, 'ai_control'))[0].balance, '4.20', 'a missing balance keeps the last one');
  await as('authenticated', a, () => db.query('select public.ai_set_enabled_v1(false)'));
  assert.deepEqual(await sync({month, usd: 0.6, enabled: true}), {enabled: false}, 'the script cannot turn itself on');
  await as('authenticated', a, () => db.query('select public.ai_usage_add_v1(0.001)'));
  await as('authenticated', a, () => db.query('select public.ai_usage_add_v1(0.002)'));
  const spent = await own(a, 'ai_usage');
  assert.equal(spent.length, 1);
  assert.equal(Number(spent[0].script_usd), 0.6, 'a total, never added twice'); assert.equal(Number(spent[0].app_usd), 0.003);
  assert.equal((await own(b, 'ai_control')).length + (await own(b, 'ai_usage')).length, 0);
  await assert.rejects(as('authenticated', a, () => db.query('select public.ai_usage_add_v1(-1)')), /amount/);
  await assert.rejects(as('authenticated', a, () => db.query('update public.ai_control set enabled=true')));
  await assert.rejects(as('authenticated', a, () => db.query("select public.ai_script_sync_v1('{}')")));
  await assert.rejects(as('anon', null, () => db.query('select public.ai_set_enabled_v1(true)')));
  await assert.rejects(as('anon', null, () => db.query('select * from public.ai_usage')));
  await header('b'.repeat(64)); await assert.rejects(sync({month, usd: 1}), /not authorized/); await header(token);

  // Titles for the comparison: dated or proposed, recent refusals, one owner, no notes.
  const topics = role => as(role, null, async () => (await db.query('select public.ai_topics_v1() r')).rows[0].r);
  const micros = days => (Date.now() - days * 864e5) * 1000;
  const put = (n, user, title, status, date, source, deleted) => db.query(`insert into public.tasks(id,user_id,title,notes,status,
    show_date,external_source,external_id,position,created_at,updated_at,deleted_at,logical_version,device_id)
    values ($1::text::uuid,$2,$3,'SECRET',$4,$5,$6,$1::text,5,1,1,$7,1,$2)`,
  [`00000000-0000-4000-9000-00000000000${n}`, user, title, status, date, source, deleted]);
  await put(1, a, 'Dated', 'scheduled', '2027-01-07', null, null);
  await put(2, a, 'Refused', 'proposed', null, 'agent:AI', micros(2));
  await put(3, a, 'Refused long ago', 'proposed', null, 'agent:AI', micros(31));
  await put(4, a, 'Accepted, then deleted', 'available', null, 'agent:AI', micros(2));
  await put(5, b, 'Of another user', 'scheduled', '2027-01-07', null, null);
  const seen = await topics('anon');
  assert.ok(seen.open.some(t => t.title === 'Dated'));
  assert.ok(seen.open.some(t => t.title === 'Rispondere ad Anna'));
  assert.equal(seen.open.some(t => t.title === 'Mine'), false, 'undated notes stay out');
  assert.deepEqual(seen.refused.map(t => t.title), ['Refused']); assert.match(seen.refused[0].day, /^\d{4}-\d\d-\d\d$/);
  assert.doesNotMatch(JSON.stringify(seen), /SECRET|another user/);
  await assert.rejects(topics('authenticated'));
  await header('b'.repeat(64)); await assert.rejects(topics('anon'), /not authorized/); await header(token);
  await db.exec("delete from public.tasks where id::text like '00000000-0000-4000-9000-%'");

  // Daily limit, expiry and revocation.
  const today = (await db.query("select count(*)::int n from public.tasks where external_source='agent:AI'")).rows[0].n;
  for (let i = today; i < 30; i++) {
    assert.equal((await create(mail(`c0000${i + 10}`, `d0000${i + 10}`))).status, 'created');
  }
  await assert.rejects(create(mail('eeeeee1', 'ffffff1')), /daily limit/);
  await db.exec("update public.email_task_grants set expires_at=now()-interval '1 second'");
  await assert.rejects(create(mail('eeeeee1', 'ffffff1')), /not authorized/);
  await db.exec('delete from public.email_task_grants');
  await assert.rejects(create(mail('eeeeee1', 'ffffff1')), /not authorized/);
  console.log('Email tasks SQL: create only, mark, one per thread, drafts sent once, switch, spending, revocation OK');
} finally { await db.close(); }
