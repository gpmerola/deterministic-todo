// Edge Function todo-agent-api with every network call faked: no Supabase,
// Google or Semble is contacted and no real credential is used.
import assert from 'node:assert/strict';
import {generateKeyPairSync} from 'node:crypto';
import {handle, appliesOn, planAvailabilityOver, parseRule, TOOLS, londonToday,
  writeEvent, addAvailability, removeRule}
  from '../../supabase/functions/todo-agent-api/index.ts';

const TOKEN = 'tda_' + 'a'.repeat(64);
const {privateKey} = generateKeyPairSync('rsa', {modulusLength: 2048});
const env = {
  SUPABASE_URL: 'https://db.test', SUPABASE_SERVICE_ROLE_KEY: 'service-test',
  GOOGLE_SERVICE_ACCOUNT_JSON: JSON.stringify({client_email: 'bot@test.iam',
    private_key: privateKey.export({type: 'pkcs8', format: 'pem'})}),
  GOOGLE_CALENDAR_ID: 'me@example.test',
  SEMBLE_API_KEY: 'semble-test', SEMBLE_USER_ID: 'u1', SEMBLE_ROOM_ID: 'r1',
};

function fake({scopes = ['tasks:read', 'tasks:write', 'calendar:read', 'calendar:write', 'semble:read', 'semble:write'],
  googleEvent = {}, rules = [], slots = []} = {}) {
  const calls = [];
  const reply = (body, status = 200) => new Response(JSON.stringify(body), {status});
  const f = async (url, init = {}) => {
    const body = init.body && typeof init.body === 'string' && init.body.startsWith('{') ? JSON.parse(init.body) : init.body;
    calls.push({url: String(url), method: init.method ?? 'GET', body, headers: init.headers});
    const u = String(url);
    if (u.startsWith('https://db.test/rest/v1/rpc/')) {
      const name = u.split('/').pop();
      if (name === 'agent_api_authenticate_v1') {
        return body.secret === TOKEN ? reply([{token_id: 't1', user_id: 'u', label: 'dot', scopes}])
          : reply({code: '42501', message: 'agent token not authorized'}, 401);
      }
      if (name === 'agent_api_log_v1') return reply(null);
      if (name === 'agent_api_tasks_v1') return reply({tasks: [], projects: []});
      if (name === 'agent_api_task_write_v1') throw new Error('agents never write tasks directly');
      if (name === 'agent_api_propose_v1') {
        return body.p_task_id === 'missing' ? reply({code: 'P0002', message: 'unknown task'}, 404)
          : reply({proposal_id: 'p1', status: 'pending', task_id: body.p_task_id ?? 'new'});
      }
      if (name === 'agent_api_proposals_v1') return reply([{proposal_id: 'p1', status: 'approved'}]);
      if (name === 'agent_api_mirror_v1') return reply({uploaded_at: 'x', events: [
        {id: 'w1', title: 'Work', starts_at: '2026-12-05T12:00:00.000Z', source: 'phone_mirror'}]});
    }
    if (u === 'https://oauth2.googleapis.com/token') return reply({access_token: 'g-access', expires_in: 3600});
    if (u.startsWith('https://www.googleapis.com/calendar/v3/')) {
      if ((init.method ?? 'GET') === 'GET' && u.includes('/events?')) {
        return reply({items: [{id: 'g1', status: 'confirmed', summary: 'Lunch',
          start: {dateTime: '2026-12-05T09:00:00Z'}, end: {dateTime: '2026-12-05T10:00:00Z'}},
          {id: 'g2', status: 'cancelled', summary: 'Gone', start: {date: '2026-12-05'}, end: {date: '2026-12-06'}}]});
      }
      if ((init.method ?? 'GET') === 'GET') return reply({id: 'g9', start: {dateTime: 'a'}, end: {dateTime: 'b'}, ...googleEvent});
      if (init.method === 'DELETE') return new Response(null, {status: 204});
      return reply({id: 'g-new', summary: body.summary, start: body.start, end: body.end, extendedProperties: body.extendedProperties});
    }
    if (u === 'https://open.semble.io/graphql') {
      if (body.query.includes('availabilityRules')) return reply({data: {availabilityRules: {data: rules}}});
      if (body.query.includes('availabilitySlots')) return reply({data: {availabilitySlots: {data: slots, pageInfo: {hasMore: false}}}});
      if (body.query.includes('createAvailability')) return reply({data: {createAvailability: {data: {id: `new-${calls.length}`}}}});
      if (body.query.includes('deleteAvailability')) return reply({data: {deleteAvailability: {data: {id: body.variables.id}}}});
    }
    throw new Error(`unexpected fetch ${u}`);
  };
  return {f, calls};
}

const base = 'https://ref.supabase.co/functions/v1/todo-agent-api';
const req = (path, {method = 'GET', body, token = TOKEN, headers = {}} = {}) => new Request(base + path, {
  method, body: body ? JSON.stringify(body) : undefined,
  headers: {...(token ? {Authorization: `Bearer ${token}`} : {}), 'Content-Type': 'application/json', ...headers},
});
const call = async (path, opts = {}, fakeOpts = {}) => {
  const {f, calls} = fake(fakeOpts);
  const res = await handle(req(path, opts), env, f);
  const text = await res.text();
  return {status: res.status, body: text ? JSON.parse(text) : null, calls};
};
// The calendar and Semble write paths, reachable only from code since API 2.0.
const direct = async (run, fakeOpts = {}) => {
  const {f, calls} = fake(fakeOpts);
  const ctx = {env, fetch: f, token: {token_id: 't1', user_id: 'u', label: 'dot', scopes: ['calendar:write', 'semble:write']}};
  try { return {status: 200, body: await run(ctx), calls}; } catch (e) {
    if (e?.status) return {status: e.status, body: {error: e.code}, calls};
    throw e;
  }
};

// OpenAPI without a token; everything else needs one.
let r = await call('/openapi.json', {token: null});
assert.equal(r.status, 200);
assert.equal(r.body.servers[0].url, 'https://db.test/functions/v1/todo-agent-api', 'public URL from SUPABASE_URL');
{
  // Supabase hands the function an internal http URL without /functions/v1.
  const {f} = fake();
  const res = await handle(new Request('http://ref.supabase.co/todo-agent-api/openapi.json'), env, f);
  assert.equal((await res.json()).servers[0].url, 'https://db.test/functions/v1/todo-agent-api');
}
assert.ok(r.body.paths['/v1/semble/availability']);
assert.equal((await call('/v1/me', {token: null})).status, 401);
assert.equal((await call('/v1/me', {token: 'tda_' + 'b'.repeat(64)})).status, 401);
r = await call('/v1/me');
assert.deepEqual([r.status, r.body.label], [200, 'dot']);

// Scopes are enforced before any external call.
r = await call('/v1/tasks', {method: 'POST', body: {title: 'x'}}, {scopes: ['tasks:read']});
assert.equal(r.status, 403);
assert.equal(r.calls.some(c => c.url.includes('propose')), false);
r = await call('/v1/semble/availability', {}, {scopes: ['tasks:read']});
assert.equal(r.status, 403);
assert.equal(r.calls.some(c => c.url.includes('semble')), false);

// Task writes become proposals (202) with the token id and the reason apart.
r = await call('/v1/tasks', {method: 'POST', body: {title: 'x', show_date: '2026-12-10', reason: 'Dalla mail'}});
assert.equal(r.status, 202);
assert.equal(r.body.status, 'pending');
const writeCall = r.calls.find(c => c.url.endsWith('agent_api_propose_v1'));
assert.deepEqual(writeCall.body, {p_token_id: 't1', p_kind: 'task.create', p_task_id: null,
  p_fields: {title: 'x', show_date: '2026-12-10'}, p_reason: 'Dalla mail'});
assert.equal((await call('/v1/tasks', {method: 'POST', body: {title: 'x', reason: 5}})).status, 400);
assert.equal((await call('/v1/tasks/missing', {method: 'PATCH', body: {title: 'y'}})).status, 404);
r = await call('/v1/tasks/abc/complete', {method: 'POST'});
assert.equal(r.status, 202);
assert.equal(r.calls.find(c => c.url.endsWith('agent_api_propose_v1')).body.p_kind, 'task.complete');
assert.equal((await call('/v1/tasks', {method: 'POST', body: [1]})).status, 400);
r = await call('/v1/proposals');
assert.deepEqual([r.status, r.body.proposals[0].status], [200, 'approved']);
assert.equal((await call('/v1/proposals', {}, {scopes: ['tasks:read']})).status, 403);

// Calendar and Semble no longer accept writes from agents.
for (const [path, method] of [['/v1/calendar/events', 'POST'], ['/v1/calendar/events/g9', 'PATCH'],
  ['/v1/calendar/events/g9', 'DELETE'], ['/v1/semble/availability', 'POST'], ['/v1/semble/availability/u-1?date=2099-01-05', 'DELETE']]) {
  r = await call(path, {method, body: method === 'DELETE' ? undefined : {title: 'x'}});
  assert.deepEqual([r.status, r.body.error], [403, 'proposals_only'], `${method} ${path}`);
  assert.equal(r.calls.some(c => c.url.includes('googleapis') || c.url.includes('semble.io')), false);
}

// Calendar: Google live + phone mirror, cancelled events dropped, account skipped in the mirror.
r = await call('/v1/calendar/events?from=2026-12-05&to=2026-12-06');
assert.equal(r.status, 200);
assert.deepEqual(r.body.events.map(e => e.id), ['g1', 'w1']);
assert.equal(r.calls.find(c => c.url.endsWith('agent_api_mirror_v1')).body.skip_account, 'me@example.test');
const list = r.calls.find(c => c.url.includes('/events?'));
assert.ok(list.url.includes('timeMin=2026-12-05T00%3A00%3A00.000Z'));
assert.equal((await call('/v1/calendar/events?from=2026-01-01&to=2026-06-01')).status, 400, 'max 62 days');

r = await direct(c => writeEvent(c, 'create', null, {title: 'Call', start: '2026-07-01T10:00', end: '2026-07-01T11:00'}));
assert.equal(r.status, 200);
const created = r.calls.find(c => c.method === 'POST' && c.url.includes('/calendars/'));
assert.equal(created.body.start.dateTime, '2026-07-01T09:00:00.000Z', 'London summer time without offset');
assert.equal(created.body.extendedProperties.private.todoAgent, 'dot');
assert.deepEqual(r.calls.filter(c => c.url.endsWith('agent_api_log_v1')).map(c => c.body.p_action),
  ['calendar.create.request', 'calendar.create']);
assert.equal(JSON.stringify(r.calls.filter(c => c.url.endsWith('agent_api_log_v1'))).includes('Call'), false,
  'no titles in the log');
r = await direct(c => writeEvent(c, 'create', null, {title: 'Winter', start: '2026-12-01T10:00', end: '2026-12-01T11:00'}));
assert.equal(r.calls.find(c => c.method === 'POST' && c.url.includes('/calendars/')).body.start.dateTime, '2026-12-01T10:00:00.000Z');

// Only events created by the API can be changed.
r = await direct(c => writeEvent(c, 'delete', 'g9', {}));
assert.equal(r.status, 403);
assert.equal(r.calls.some(c => c.method === 'DELETE'), false);
r = await direct(c => writeEvent(c, 'delete', 'g9', {}), {googleEvent: {extendedProperties: {private: {todoAgent: 'dot'}}}});
assert.equal(r.status, 200);

// Semble.
const oneDay = {id: 'u-1', unavailability: true, startDate: '2099-01-05', endDate: null, startTime: '09:00', endTime: '17:00'};
const weekly = {id: 'w-1', unavailability: false, startDate: '2098-12-29', endDate: null, startTime: '10:00:00',
  endTime: '18:00', recurrence: {frequency: 'weekly', interval: 1, daysOfTheWeek: [1]}};
r = await call('/v1/semble/availability?from=2099-01-05&to=2099-01-06', {}, {rules: [oneDay, weekly],
  slots: [{startLocal: '2099-01-05T10:00:00', endLocal: '2099-01-05T10:30:00'}]});
assert.equal(r.status, 200);
assert.deepEqual(r.body.days[0].unavailable.map(x => x.rule_id), ['u-1']);
assert.deepEqual(r.body.days[0].available.map(x => x.start), ['10:00']);
assert.deepEqual(r.body.days[0].free_slots, [{start: '10:00', end: '10:30'}]);
assert.deepEqual(r.body.days[1].available, []);
assert.equal(r.calls.find(c => c.url.includes('semble')).headers['x-token'], 'semble-test');

r = await direct(c => addAvailability(c, {date: '2099-01-05', start_time: '12:00', end_time: '14:00', available: true}),
  {rules: [oneDay]});
assert.equal(r.status, 200);
const semble = r.calls.filter(c => c.url.includes('semble')).map(c => c.body.query.match(/(availabilityRules|createAvailability|deleteAvailability)/)[1]);
assert.deepEqual(semble, ['availabilityRules', 'createAvailability', 'createAvailability', 'createAvailability', 'deleteAvailability'],
  'availability first, kept parts, then removal');
assert.deepEqual(r.body.recreated.map(x => [x.start_time, x.end_time]), [['09:00', '12:00'], ['14:00', '17:00']]);
assert.equal((await direct(c => addAvailability(c, {date: '2000-01-01', start_time: '12:00', end_time: '14:00', available: false}))).status, 400);
const day = new URLSearchParams({date: '2099-01-05'});
assert.equal((await direct(c => removeRule(c, 'w-1', day), {rules: [weekly]})).status, 409);
r = await direct(c => removeRule(c, 'u-1', day), {rules: [oneDay]});
assert.equal(r.status, 200);

// Pure helpers mirror the Dart domain.
const rule = parseRule(weekly);
assert.equal(appliesOn(rule, '2099-01-05'), true);
assert.equal(appliesOn(rule, '2099-01-06'), false);
assert.equal(appliesOn({...rule, recurrence: {frequency: 'weekly', interval: 2, days_of_week: [1]}}, '2099-01-05'), false);
const plan = planAvailabilityOver([parseRule(oneDay), rule, parseRule({...oneDay, id: 'x', recurrence: {frequency: 'daily'}})],
  '2099-01-05', '08:00', '10:00');
assert.deepEqual([plan.remove.map(x => x.id), plan.recreate, plan.kept], [['u-1'], [{start_time: '10:00', end_time: '17:00'}], 1]);
assert.match(londonToday(new Date('2026-06-30T23:30:00Z')), /^2026-07-01$/);

// MCP: tools filtered by scope, read-only hints, errors as tool results.
r = await call('/mcp', {method: 'POST', body: {jsonrpc: '2.0', id: 1, method: 'initialize', params: {protocolVersion: '2025-06-18'}}});
assert.equal(r.body.result.serverInfo.name, 'todoapp');
r = await call('/mcp', {method: 'POST', body: {jsonrpc: '2.0', id: 2, method: 'tools/list'}}, {scopes: ['tasks:read', 'calendar:read']});
assert.deepEqual(r.body.result.tools.map(t => t.name), ['list_tasks', 'list_events']);
assert.equal(r.body.result.tools[0].annotations.readOnlyHint, true);
r = await call('/mcp', {method: 'POST', body: {jsonrpc: '2.0', method: 'notifications/initialized'}});
assert.equal(r.status, 202);
r = await call('/mcp', {method: 'POST', body: {jsonrpc: '2.0', id: 3, method: 'tools/call',
  params: {name: 'create_task', arguments: {title: 'x'}}}}, {scopes: ['tasks:read']});
assert.equal(r.body.result.isError, true);
r = await call('/mcp/' + TOKEN, {method: 'POST', token: null, body: {jsonrpc: '2.0', id: 4, method: 'tools/call',
  params: {name: 'set_task_state', arguments: {id: 'abc', action: 'delete'}}}});
assert.equal(r.body.result.isError, undefined);
assert.equal(r.calls.find(c => c.url.endsWith('agent_api_propose_v1')).body.p_kind, 'task.delete');
r = await call('/mcp', {method: 'POST', body: {jsonrpc: '2.0', id: 5, method: 'tools/list'}});
assert.deepEqual(r.body.result.tools.map(t => t.name),
  ['list_tasks', 'create_task', 'update_task', 'set_task_state', 'list_proposals', 'list_events', 'semble_availability'],
  'no calendar or Semble write tools');
assert.equal(r.body.result.tools.find(t => t.name === 'list_proposals').annotations.readOnlyHint, true);
assert.ok(TOOLS.every(t => t.schema.type === 'object'));
console.log('Agent API function: auth, scopes, proposals, read-only calendar/Semble, Google, Semble, MCP, OpenAPI OK');
