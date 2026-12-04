// TodoApp API per agenti esterni (ChatGPT/Dot, Claude, script): REST + MCP.
// Contratto, sicurezza e attivazione: docs/architecture/AGENT_API.md.
//
// Un solo file senza dipendenze, incollabile nell'editor delle Edge Function
// di Supabase. Deploy con «Verify JWT» disattivato: l'autenticazione è il
// token dell'agente (tda_…), verificato dal database, che conserva solo il
// suo SHA-256. Nessun titolo, nota o dato di evento entra nei log.

type Env = {
  SUPABASE_URL: string;
  SUPABASE_SERVICE_ROLE_KEY: string;
  GOOGLE_SERVICE_ACCOUNT_JSON?: string;
  GOOGLE_CALENDAR_ID?: string;
  GOOGLE_READ_CALENDAR_IDS?: string;
  AGENT_CALENDAR_EDIT_ANY?: string;
  SEMBLE_API_KEY?: string;
  SEMBLE_USER_ID?: string;
  SEMBLE_ROOM_ID?: string;
};
type Fetch = typeof fetch;
type Json = Record<string, unknown>;
type Token = { token_id: string; user_id: string; label: string; scopes: string[] };
type Ctx = { env: Env; fetch: Fetch; token: Token };

export const API_VERSION = '1.0.0';
const LONDON = 'Europe/London';

export class ApiError extends Error {
  status: number;
  code: string;
  constructor(status: number, code: string, message: string) {
    super(message);
    this.status = status;
    this.code = code;
  }
}

// ---------------------------------------------------------------- database

async function rpc(env: Env, f: Fetch, name: string, args: Json): Promise<unknown> {
  const response = await f(`${env.SUPABASE_URL}/rest/v1/rpc/${name}`, {
    method: 'POST',
    headers: {
      apikey: env.SUPABASE_SERVICE_ROLE_KEY,
      Authorization: `Bearer ${env.SUPABASE_SERVICE_ROLE_KEY}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify(args),
  });
  const text = await response.text();
  let body: unknown = null;
  try { body = text ? JSON.parse(text) : null; } catch { body = null; }
  if (response.ok) return body;
  const code = String((body as Json | null)?.code ?? '');
  const message = String((body as Json | null)?.message ?? 'database error');
  if (code === '42501') throw new ApiError(401, 'unauthorized', 'Token non valido, scaduto o senza permesso.');
  if (code === '54000') throw new ApiError(429, 'rate_limited', 'Limite di 300 azioni per ora raggiunto.');
  if (code === 'P0002') throw new ApiError(404, 'not_found', message);
  if (code === '55000') throw new ApiError(409, 'conflict', message);
  if (code.startsWith('22')) throw new ApiError(400, 'invalid', message);
  throw new ApiError(502, 'database', 'Errore del database.');
}

async function audit(ctx: Ctx, action: string, target: string | null, detail: Json, ok = true) {
  await rpc(ctx.env, ctx.fetch, 'agent_api_log_v1', {
    p_token_id: ctx.token.token_id, p_action: action, p_target: target,
    p_detail: detail, p_ok: ok,
  });
}

function need(ctx: Ctx, scope: string) {
  if (!ctx.token.scopes.includes(scope)) {
    throw new ApiError(403, 'forbidden', `Questo token non ha il permesso ${scope}.`);
  }
}

// ---------------------------------------------------------------- dates

const DATE = /^\d{4}-\d{2}-\d{2}$/;
const HM = /^([01]\d|2[0-4]):[0-5]\d$/;

function civil(value: unknown, name: string): string {
  if (typeof value !== 'string' || !DATE.test(value) ||
      new Date(`${value}T00:00:00Z`).toISOString().slice(0, 10) !== value) {
    throw new ApiError(400, 'invalid', `${name} deve essere AAAA-MM-GG.`);
  }
  return value;
}

function addDays(date: string, days: number): string {
  const d = new Date(`${date}T00:00:00Z`);
  d.setUTCDate(d.getUTCDate() + days);
  return d.toISOString().slice(0, 10);
}

function daysBetween(a: string, b: string): number {
  return Math.round((Date.parse(`${b}T00:00:00Z`) - Date.parse(`${a}T00:00:00Z`)) / 86400000);
}

export function londonToday(now = new Date()): string {
  return new Intl.DateTimeFormat('en-CA', { timeZone: LONDON }).format(now);
}

/** Offset in minutes of Europe/London at [instant] (0 or 60). */
function londonOffset(instant: Date): number {
  const parts = new Intl.DateTimeFormat('en-GB', {
    timeZone: LONDON, hourCycle: 'h23', year: 'numeric', month: '2-digit',
    day: '2-digit', hour: '2-digit', minute: '2-digit',
  }).formatToParts(instant);
  const get = (t: string) => Number(parts.find(p => p.type === t)?.value);
  const asUtc = Date.UTC(get('year'), get('month') - 1, get('day'), get('hour'), get('minute'));
  return Math.round((asUtc - Math.floor(instant.getTime() / 60000) * 60000) / 60000);
}

/** Instant of London midnight starting [date]. */
function londonMidnight(date: string): Date {
  const guess = new Date(`${date}T00:00:00Z`);
  return new Date(guess.getTime() - londonOffset(guess) * 60000);
}

function range(params: URLSearchParams, maxDays: number): { from: string; to: string } {
  const from = civil(params.get('from') ?? londonToday(), 'from');
  const to = civil(params.get('to') ?? addDays(from, 7), 'to');
  const span = daysBetween(from, to);
  if (span < 0 || span > maxDays) {
    throw new ApiError(400, 'invalid', `L'intervallo va da 0 a ${maxDays} giorni (to incluso).`);
  }
  return { from, to };
}

function instant(value: unknown, name: string): string {
  if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}/.test(value)) {
    throw new ApiError(400, 'invalid', `${name} deve essere data e ora ISO 8601.`);
  }
  // Without an offset the time is London's.
  if (!/(Z|[+-]\d{2}:?\d{2})$/.test(value)) {
    const naive = new Date(`${value.length === 16 ? `${value}:00` : value}Z`);
    if (Number.isNaN(naive.getTime())) throw new ApiError(400, 'invalid', `${name} non valido.`);
    const first = new Date(naive.getTime() - londonOffset(naive) * 60000);
    return new Date(naive.getTime() - londonOffset(first) * 60000).toISOString();
  }
  const d = new Date(value);
  if (Number.isNaN(d.getTime())) throw new ApiError(400, 'invalid', `${name} non valido.`);
  return d.toISOString();
}

// ---------------------------------------------------------------- tasks

async function listTasks(ctx: Ctx, q: URLSearchParams) {
  need(ctx, 'tasks:read');
  const from = q.get('from'); const to = q.get('to');
  const result = await rpc(ctx.env, ctx.fetch, 'agent_api_tasks_v1', {
    owner: ctx.token.user_id,
    include_completed: q.get('include_completed') === 'true',
    from_date: from ? civil(from, 'from') : null,
    to_date: to ? civil(to, 'to') : null,
    project: q.get('project_id') || null,
    search: q.get('q') || null,
    max_count: Number(q.get('limit') ?? 200) || 200,
  });
  await audit(ctx, 'tasks.read', null, {});
  return result;
}

async function writeTask(ctx: Ctx, op: string, id: string | null, fields: Json) {
  need(ctx, 'tasks:write');
  return await rpc(ctx.env, ctx.fetch, 'agent_api_task_write_v1', {
    p_token_id: ctx.token.token_id, op, task_id: id, fields,
  });
}

// ---------------------------------------------------------------- Google

let googleToken: { value: string; until: number; key: string } | null = null;

function b64url(data: ArrayBuffer | string): string {
  const bytes = typeof data === 'string' ? new TextEncoder().encode(data) : new Uint8Array(data);
  let s = '';
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

async function googleAccess(env: Env, f: Fetch): Promise<string> {
  if (!env.GOOGLE_SERVICE_ACCOUNT_JSON || !env.GOOGLE_CALENDAR_ID) {
    throw new ApiError(503, 'google_not_configured', 'Google Calendar non è configurato sul server.');
  }
  if (googleToken && googleToken.until > Date.now() + 60000 &&
      googleToken.key === env.GOOGLE_SERVICE_ACCOUNT_JSON) return googleToken.value;
  const account = JSON.parse(env.GOOGLE_SERVICE_ACCOUNT_JSON) as { client_email: string; private_key: string };
  const now = Math.floor(Date.now() / 1000);
  const unsigned = `${b64url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }))}.${b64url(JSON.stringify({
    iss: account.client_email, scope: 'https://www.googleapis.com/auth/calendar.events',
    aud: 'https://oauth2.googleapis.com/token', iat: now, exp: now + 3600,
  }))}`;
  const pem = account.private_key.replace(/-----[^-]+-----/g, '').replace(/\s+/g, '');
  const der = Uint8Array.from(atob(pem), c => c.charCodeAt(0));
  const key = await crypto.subtle.importKey('pkcs8', der,
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign']);
  const signature = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, new TextEncoder().encode(unsigned));
  const response = await f('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: `${unsigned}.${b64url(signature)}`,
    }).toString(),
  });
  if (!response.ok) throw new ApiError(502, 'google_auth', 'Google ha rifiutato l\'accesso del server.');
  const body = await response.json() as { access_token: string; expires_in: number };
  googleToken = { value: body.access_token, until: Date.now() + body.expires_in * 1000,
    key: env.GOOGLE_SERVICE_ACCOUNT_JSON };
  return body.access_token;
}

async function google(ctx: Ctx, method: string, path: string, body?: Json): Promise<Json | null> {
  const access = await googleAccess(ctx.env, ctx.fetch);
  const response = await ctx.fetch(`https://www.googleapis.com/calendar/v3${path}`, {
    method,
    headers: { Authorization: `Bearer ${access}`, 'Content-Type': 'application/json' },
    body: body ? JSON.stringify(body) : undefined,
  });
  if (response.status === 404 || response.status === 410) {
    throw new ApiError(404, 'not_found', 'Evento non trovato nel calendario Google.');
  }
  if (response.status === 403) throw new ApiError(502, 'google_forbidden',
    'Il server non ha accesso in scrittura a questo calendario Google.');
  if (!response.ok) throw new ApiError(502, 'google', 'Errore di Google Calendar.');
  return response.status === 204 ? null : await response.json() as Json;
}

const AGENT_MARK = 'todoAgent';

function googleEvent(item: Json, calendar: string, main: boolean) {
  const start = item.start as Json; const end = item.end as Json;
  const allDay = typeof start?.date === 'string';
  const priv = ((item.extendedProperties as Json | undefined)?.private ?? {}) as Json;
  return {
    id: item.id,
    title: item.summary ?? '(senza titolo)',
    starts_at: allDay ? londonMidnight(start.date as string).toISOString() : start?.dateTime,
    ends_at: allDay ? londonMidnight(end.date as string).toISOString() : end?.dateTime,
    all_day: allDay,
    start_date: allDay ? start.date : null,
    end_date: allDay ? end.date : null,
    busy: item.transparency !== 'transparent',
    calendar: main ? 'Google principale' : calendar,
    source: 'google',
    created_by_agent: priv[AGENT_MARK] != null,
    editable: main,
  };
}

async function listEvents(ctx: Ctx, q: URLSearchParams) {
  need(ctx, 'calendar:read');
  const { from, to } = range(q, 62);
  const start = londonMidnight(from); const end = londonMidnight(addDays(to, 1));
  const events: unknown[] = [];
  const sources: Json = {};
  const main = ctx.env.GOOGLE_CALENDAR_ID;
  if (ctx.env.GOOGLE_SERVICE_ACCOUNT_JSON && main) {
    const ids = [main, ...(ctx.env.GOOGLE_READ_CALENDAR_IDS ?? '').split(',').map(s => s.trim())
      .filter(s => s && s !== main)];
    for (const id of ids) {
      let pageToken = '';
      for (let page = 0; page < 10; page++) {
        const params = new URLSearchParams({
          timeMin: start.toISOString(), timeMax: end.toISOString(), singleEvents: 'true',
          orderBy: 'startTime', maxResults: '250', timeZone: LONDON,
          fields: 'nextPageToken,items(id,status,summary,start,end,transparency,extendedProperties)',
        });
        if (pageToken) params.set('pageToken', pageToken);
        const body = await google(ctx, 'GET', `/calendars/${encodeURIComponent(id)}/events?${params}`);
        for (const item of (body?.items ?? []) as Json[]) {
          if (item.status !== 'cancelled') events.push(googleEvent(item, `Google ${id}`, id === main));
        }
        pageToken = String(body?.nextPageToken ?? '');
        if (!pageToken) break;
      }
    }
    sources.google = { calendars: ids.length, live: true };
  }
  const mirror = await rpc(ctx.env, ctx.fetch, 'agent_api_mirror_v1', {
    owner: ctx.token.user_id, range_start: start.toISOString(), range_end: end.toISOString(),
    skip_account: ctx.env.GOOGLE_SERVICE_ACCOUNT_JSON ? main ?? null : null,
  }) as Json;
  events.push(...((mirror?.events ?? []) as unknown[]));
  sources.phone_mirror = {
    uploaded_at: mirror?.uploaded_at ?? null, window_start: mirror?.window_start ?? null,
    window_end: mirror?.window_end ?? null,
    note: 'Calendari di lavoro copiati dal telefono: aggiornati quando il telefono li carica.',
  };
  (events as Json[]).sort((a, b) => String(a.starts_at).localeCompare(String(b.starts_at)));
  await audit(ctx, 'calendar.read', null, { from, to });
  return { from, to, time_zone: LONDON, sources, events };
}

function eventBody(input: Json, partial: boolean): Json {
  const out: Json = {};
  if ('title' in input) {
    const title = typeof input.title === 'string' ? input.title.trim() : '';
    if (!title || title.length > 300) throw new ApiError(400, 'invalid', 'title: da 1 a 300 caratteri.');
    out.summary = title;
  } else if (!partial) throw new ApiError(400, 'invalid', 'title è obbligatorio.');
  if ('description' in input) {
    if (input.description != null && (typeof input.description !== 'string' || input.description.length > 4000)) {
      throw new ApiError(400, 'invalid', 'description troppo lunga.');
    }
    out.description = input.description ?? '';
  }
  if ('location' in input) out.location = input.location == null ? '' : String(input.location).slice(0, 300);
  if (input.all_day === true) {
    const date = civil(input.date, 'date');
    const last = input.end_date == null ? date : civil(input.end_date, 'end_date');
    if (last < date) throw new ApiError(400, 'invalid', 'end_date prima di date.');
    out.start = { date }; out.end = { date: addDays(last, 1) };
  } else if ('start' in input || 'end' in input || !partial) {
    const start = instant(input.start, 'start'); const end = instant(input.end, 'end');
    if (end <= start) throw new ApiError(400, 'invalid', 'end deve essere dopo start.');
    out.start = { dateTime: start, timeZone: LONDON }; out.end = { dateTime: end, timeZone: LONDON };
  }
  return out;
}

async function ensureEditable(ctx: Ctx, id: string): Promise<Json> {
  const main = encodeURIComponent(ctx.env.GOOGLE_CALENDAR_ID ?? '');
  const current = await google(ctx, 'GET', `/calendars/${main}/events/${encodeURIComponent(id)}`) as Json;
  const priv = ((current.extendedProperties as Json | undefined)?.private ?? {}) as Json;
  if (priv[AGENT_MARK] == null && ctx.env.AGENT_CALENDAR_EDIT_ANY !== 'true') {
    throw new ApiError(403, 'forbidden',
      'Si possono modificare o cancellare solo gli eventi creati tramite questa API.');
  }
  if (current.recurringEventId || current.recurrence) {
    throw new ApiError(409, 'conflict', 'Evento ricorrente: modificalo dal calendario.');
  }
  return current;
}

function span(body: Json): Json {
  const s = body.start as Json | undefined; const e = body.end as Json | undefined;
  return { start: s?.dateTime ?? s?.date ?? null, end: e?.dateTime ?? e?.date ?? null };
}

async function writeEvent(ctx: Ctx, op: 'create' | 'update' | 'delete', id: string | null, input: Json) {
  need(ctx, 'calendar:write');
  const main = encodeURIComponent(ctx.env.GOOGLE_CALENDAR_ID ?? '');
  await googleAccess(ctx.env, ctx.fetch);
  if (op === 'create') {
    const body = eventBody(input, false);
    body.extendedProperties = { private: { [AGENT_MARK]: ctx.token.label } };
    await audit(ctx, 'calendar.create.request', null, span(body));
    const created = await google(ctx, 'POST', `/calendars/${main}/events`, body) as Json;
    await audit(ctx, 'calendar.create', String(created.id), span(body));
    return googleEvent(created, '', true);
  }
  const current = await ensureEditable(ctx, id!);
  if (op === 'update') {
    const body = eventBody(input, true);
    if (Object.keys(body).length === 0) throw new ApiError(400, 'invalid', 'Niente da modificare.');
    await audit(ctx, 'calendar.update.request', id, { ...span(body), fields: Object.keys(body) });
    const updated = await google(ctx, 'PATCH', `/calendars/${main}/events/${encodeURIComponent(id!)}`, body) as Json;
    await audit(ctx, 'calendar.update', id, { before: span(current), after: span(updated) });
    return googleEvent(updated, '', true);
  }
  await audit(ctx, 'calendar.delete.request', id, span(current));
  await google(ctx, 'DELETE', `/calendars/${main}/events/${encodeURIComponent(id!)}`);
  await audit(ctx, 'calendar.delete', id, span(current));
  return { id, deleted: true };
}

// ---------------------------------------------------------------- Semble

const SEMBLE = 'https://open.semble.io/graphql';
const RULES = `query($userIds: [String], $range: DateRange, $page: Pagination) {
  availabilityRules(userIds: $userIds, dateRange: $range, pagination: $page) {
    data { id unavailability startDate endDate startTime endTime exclusions
      recurrence { frequency interval daysOfTheWeek } } } }`;
const SLOTS = 'query($userIds: [String], $range: AvailabilitySlotsDateRange!, $page: Pagination) { availabilitySlots(userIds: $userIds, dateRange: $range, pagination: $page) { data { startLocal endLocal } pageInfo { hasMore } } }';
const CREATE = 'mutation($data: CreateResourceAvailabilityInput!) { createAvailability(data: $data) { data { id } } }';
const DELETE = 'mutation($id: ID!) { deleteAvailability(id: $id) { data { id } } }';

export type Rule = {
  id: string; unavailable: boolean; start_date: string; end_date: string | null;
  start_time: string; end_time: string;
  recurrence: { frequency: 'daily' | 'weekly'; interval: number; days_of_week: number[] } | null;
  exclusions: string[];
};

function sembleConfig(env: Env) {
  if (!env.SEMBLE_API_KEY || !env.SEMBLE_USER_ID) {
    throw new ApiError(503, 'semble_not_configured', 'Semble non è configurato sul server.');
  }
  return { key: env.SEMBLE_API_KEY, user: env.SEMBLE_USER_ID, room: env.SEMBLE_ROOM_ID };
}

async function semble(ctx: Ctx, query: string, variables: Json): Promise<Json> {
  const { key } = sembleConfig(ctx.env);
  let response: Response;
  try {
    response = await ctx.fetch(SEMBLE, {
      method: 'POST', headers: { 'x-token': key, 'Content-Type': 'application/json' },
      body: JSON.stringify({ query, variables }),
    });
  } catch {
    throw new ApiError(502, 'semble_unreachable', 'Semble non raggiungibile.');
  }
  if (response.status === 401 || response.status === 403) {
    throw new ApiError(502, 'semble_rejected', 'Semble ha rifiutato la chiave del server.');
  }
  const body = await response.json().catch(() => null) as Json | null;
  const errors = body?.errors as Json[] | undefined;
  if (errors?.length) {
    const codes = errors.map(e => (e.extensions as Json | undefined)?.code);
    if (codes.includes('UNAUTHENTICATED')) throw new ApiError(502, 'semble_rejected', 'Semble ha rifiutato la chiave del server.');
    if (codes.includes('FORBIDDEN')) throw new ApiError(502, 'semble_forbidden', 'La chiave Semble non ha questo permesso.');
    throw new ApiError(502, 'semble', 'Risposta di Semble non comprensibile.');
  }
  if (!response.ok || !body?.data) throw new ApiError(502, 'semble', 'Errore di Semble.');
  return body.data as Json;
}

const minutes = (t: string) => { const [h, m] = t.split(':').map(Number); return h * 60 + m; };
const hm = (n: number) => `${String(Math.floor(n / 60)).padStart(2, '0')}:${String(n % 60).padStart(2, '0')}`;

export function parseRule(raw: Json): Rule | null {
  const time = (v: unknown) => typeof v === 'string' && /^\d{1,2}:\d{2}/.test(v)
    ? hm(minutes(v.slice(0, 5).replace(/^(\d):/, '0$1:'))) : null;
  const date = (v: unknown) => typeof v === 'string' && DATE.test(v.slice(0, 10)) ? v.slice(0, 10) : null;
  const start = date(raw.startDate); const st = time(raw.startTime); const et = time(raw.endTime);
  if (typeof raw.id !== 'string' || typeof raw.unavailability !== 'boolean' || !start || !st || !et ||
      minutes(et) <= minutes(st)) return null;
  const rec = raw.recurrence as Json | null | undefined;
  let recurrence: Rule['recurrence'] = null;
  if (rec) {
    if (rec.frequency !== 'daily' && rec.frequency !== 'weekly') return null;
    recurrence = {
      frequency: rec.frequency, interval: Number(rec.interval ?? 1) || 1,
      days_of_week: ((rec.daysOfTheWeek ?? []) as unknown[]).map(Number).filter(n => n >= 0 && n <= 6),
    };
  }
  return {
    id: raw.id, unavailable: raw.unavailability, start_date: start,
    end_date: raw.endDate == null ? null : date(raw.endDate), start_time: st, end_time: et,
    recurrence, exclusions: Array.isArray(raw.exclusions)
      ? raw.exclusions.map(date).filter((d): d is string => d != null) : [],
  };
}

/** Same rule as SembleRule.appliesOn (lib/domain/semble_availability.dart). */
export function appliesOn(rule: Rule, day: string): boolean {
  if (day < rule.start_date) return false;
  if (rule.end_date && day > rule.end_date) return false;
  if (rule.exclusions.includes(day)) return false;
  const rec = rule.recurrence;
  if (!rec) return rule.end_date != null || day === rule.start_date;
  const days = daysBetween(rule.start_date, day);
  if (rec.frequency === 'daily') return days % rec.interval === 0;
  const weekday = new Date(`${day}T00:00:00Z`).getUTCDay();
  const startWeekday = new Date(`${rule.start_date}T00:00:00Z`).getUTCDay();
  const allowed = rec.days_of_week.length ? rec.days_of_week : [startWeekday];
  if (!allowed.includes(weekday)) return false;
  const firstMonday = addDays(rule.start_date, -((startWeekday + 6) % 7));
  return Math.floor(daysBetween(firstMonday, day) / 7) % rec.interval === 0;
}

/** Same plan as planAvailabilityOver (lib/domain/semble_replace.dart). */
export function planAvailabilityOver(rules: Rule[], date: string, startTime: string, endTime: string) {
  const from = minutes(startTime); const to = minutes(endTime);
  const remove: Rule[] = []; const recreate: { start_time: string; end_time: string }[] = [];
  let kept = 0;
  for (const rule of rules) {
    if (!rule.unavailable || !appliesOn(rule, date)) continue;
    if (minutes(rule.end_time) <= from || minutes(rule.start_time) >= to) continue;
    const oneDay = !rule.recurrence && rule.start_date === date && (!rule.end_date || rule.end_date === date);
    if (!oneDay) { kept++; continue; }
    remove.push(rule);
    if (minutes(rule.start_time) < from) recreate.push({ start_time: rule.start_time, end_time: startTime });
    if (minutes(rule.end_time) > to) recreate.push({ start_time: endTime, end_time: rule.end_time });
  }
  return { remove, recreate, kept };
}

async function sembleRules(ctx: Ctx, from: string, to: string): Promise<Rule[]> {
  const { user } = sembleConfig(ctx.env);
  const rules: Rule[] = [];
  for (let page = 1; page <= 10; page++) {
    const data = await semble(ctx, RULES, {
      userIds: [user], range: { start: from, end: addDays(to, 1) }, page: { page, pageSize: 50 },
    });
    const list = ((data.availabilityRules as Json | undefined)?.data ?? []) as Json[];
    for (const raw of list) { const rule = parseRule(raw); if (rule) rules.push(rule); }
    if (list.length < 50) break;
  }
  return rules;
}

async function sembleSlots(ctx: Ctx, from: string, to: string) {
  const { user } = sembleConfig(ctx.env);
  const slots: { start: string; end: string }[] = [];
  for (let page = 1; page <= 10; page++) {
    const data = await semble(ctx, SLOTS, {
      userIds: [user], range: { start: from, end: addDays(to, 1) }, page: { page, pageSize: 100 },
    });
    const node = (data.availabilitySlots ?? {}) as Json;
    for (const s of (node.data ?? []) as Json[]) {
      if (typeof s.startLocal === 'string' && typeof s.endLocal === 'string') {
        slots.push({ start: s.startLocal.slice(0, 16), end: s.endLocal.slice(0, 16) });
      }
    }
    if (!(node.pageInfo as Json | undefined)?.hasMore) break;
  }
  return slots;
}

async function readAvailability(ctx: Ctx, q: URLSearchParams) {
  need(ctx, 'semble:read');
  const { from, to } = range(q, 28);
  const rules = await sembleRules(ctx, from, to);
  let slots: { start: string; end: string }[] | null = null;
  try { slots = await sembleSlots(ctx, from, to); } catch { slots = null; }
  const days = [];
  for (let day = from; day <= to; day = addDays(day, 1)) {
    const applying = rules.filter(r => appliesOn(r, day));
    days.push({
      date: day,
      available: applying.filter(r => !r.unavailable).map(r => ({ start: r.start_time, end: r.end_time, rule_id: r.id, recurring: !!r.recurrence })),
      unavailable: applying.filter(r => r.unavailable).map(r => ({ start: r.start_time, end: r.end_time, rule_id: r.id, recurring: !!r.recurrence })),
      free_slots: slots?.filter(s => s.start.startsWith(day)).map(s => ({ start: s.start.slice(11), end: s.end.slice(11) })) ?? null,
    });
  }
  await audit(ctx, 'semble.read', null, { from, to });
  return {
    from, to, time_zone: LONDON,
    note: 'Orari di Londra. In Semble l\'indisponibilità prevale sulla disponibilità. free_slots è ciò che Semble offrirebbe da prenotare (null se non leggibile).',
    days,
  };
}

async function createRule(ctx: Ctx, date: string, start: string, end: string, available: boolean): Promise<string> {
  const { user, room } = sembleConfig(ctx.env);
  if (!room) throw new ApiError(503, 'semble_not_configured', 'Manca SEMBLE_ROOM_ID sul server.');
  const data = await semble(ctx, CREATE, { data: {
    unavailability: !available, room, user, startDate: date, startTime: start, endTime: end,
    ...(available ? {} : { unavailabilityType: 'other' }),
  } });
  const id = ((data.createAvailability as Json | undefined)?.data as Json | undefined)?.id;
  if (typeof id !== 'string') throw new ApiError(502, 'semble', 'Semble non ha restituito l\'id.');
  return id;
}

async function addAvailability(ctx: Ctx, input: Json) {
  need(ctx, 'semble:write');
  const date = civil(input.date, 'date');
  const start = String(input.start_time ?? ''); const end = String(input.end_time ?? '');
  if (!HM.test(start) || !HM.test(end) || minutes(end) <= minutes(start) || minutes(end) > 1440) {
    throw new ApiError(400, 'invalid', 'start_time e end_time: HH:MM (ora di Londra), fine dopo inizio.');
  }
  if (date < londonToday()) throw new ApiError(400, 'invalid', 'Non si modificano giorni passati.');
  const available = input.available === true;
  if (typeof input.available !== 'boolean') throw new ApiError(400, 'invalid', 'available: true o false.');
  const detail = { date, start, end, available };
  await audit(ctx, 'semble.create.request', null, detail);
  const result: Json = { date, start_time: start, end_time: end, available, time_zone: LONDON };
  if (!available) {
    result.id = await createRule(ctx, date, start, end, false);
  } else {
    // Build 355: an availability over a one-day unavailability replaces it.
    const plan = planAvailabilityOver(await sembleRules(ctx, date, date), date, start, end);
    result.id = await createRule(ctx, date, start, end, true);
    result.recreated = [];
    for (const part of plan.recreate) {
      (result.recreated as unknown[]).push({ id: await createRule(ctx, date, part.start_time, part.end_time, false), ...part });
    }
    for (const rule of plan.remove) {
      await semble(ctx, DELETE, { id: rule.id });
    }
    result.removed = plan.remove.map(r => ({ id: r.id, start_time: r.start_time, end_time: r.end_time }));
    if (plan.kept) result.warning = `${plan.kept} indisponibilità ricorrenti o di più giorni restano e prevalgono: vanno tolte da Semble.`;
  }
  await audit(ctx, 'semble.create', String(result.id), { ...detail, removed: (result.removed as unknown[] | undefined)?.length ?? 0 });
  return result;
}

async function removeRule(ctx: Ctx, id: string, q: URLSearchParams) {
  need(ctx, 'semble:write');
  const date = civil(q.get('date'), 'date');
  const rule = (await sembleRules(ctx, date, date)).find(r => r.id === id && appliesOn(r, date));
  if (!rule) throw new ApiError(404, 'not_found', 'Regola Semble non trovata in quel giorno.');
  if (rule.recurrence || (rule.end_date && rule.end_date !== rule.start_date)) {
    throw new ApiError(409, 'conflict', 'Regola ricorrente o di più giorni: si toglie solo da Semble.');
  }
  if (rule.start_date < londonToday()) throw new ApiError(400, 'invalid', 'Non si modificano giorni passati.');
  const detail = { date: rule.start_date, start: rule.start_time, end: rule.end_time, available: !rule.unavailable };
  await audit(ctx, 'semble.delete.request', id, detail);
  await semble(ctx, DELETE, { id });
  await audit(ctx, 'semble.delete', id, detail);
  return { id, deleted: true, ...detail };
}

// ---------------------------------------------------------------- MCP tools

type Tool = { name: string; description: string; scope: string; write: boolean; schema: Json;
  run: (ctx: Ctx, a: Json) => Promise<unknown> };

const str = (description: string) => ({ type: 'string', description });
const params = (a: Json, keys: string[]) => {
  const p = new URLSearchParams();
  for (const k of keys) if (a[k] != null) p.set(k, String(a[k]));
  return p;
};
const pick = (a: Json, keys: string[]) => Object.fromEntries(keys.filter(k => k in a).map(k => [k, a[k]]));
const TASK_FIELDS = ['title', 'notes', 'show_date', 'priority', 'project_id', 'section_id'];
const taskProps = {
  title: str('Titolo'), notes: str('Note (solo scrittura: le note non si leggono)'),
  show_date: { type: ['string', 'null'], description: 'Giorno AAAA-MM-GG in cui l\'attività compare; null = Inbox' },
  priority: { type: 'integer', minimum: 1, maximum: 4, description: '4 = P1 (massima), 1 = nessuna' },
  project_id: { type: ['string', 'null'] }, section_id: { type: ['string', 'null'] },
};

export const TOOLS: Tool[] = [
  { name: 'list_tasks', scope: 'tasks:read', write: false,
    description: 'Attività aperte di TodoApp (senza note) e progetti con sezioni.',
    schema: { type: 'object', properties: { from: str('AAAA-MM-GG'), to: str('AAAA-MM-GG'),
      project_id: str('Progetto'), q: str('Testo nel titolo'), include_completed: { type: 'boolean' },
      limit: { type: 'integer' } } },
    run: (c, a) => listTasks(c, params(a, ['from', 'to', 'project_id', 'q', 'include_completed', 'limit'])) },
  { name: 'create_task', scope: 'tasks:write', write: true,
    description: 'Crea un\'attività in TodoApp.',
    schema: { type: 'object', properties: taskProps, required: ['title'] },
    run: (c, a) => writeTask(c, 'create', null, pick(a, TASK_FIELDS)) },
  { name: 'update_task', scope: 'tasks:write', write: true,
    description: 'Modifica titolo, note, giorno, priorità o progetto di un\'attività. Per le ricorrenti il giorno si cambia solo dall\'app.',
    schema: { type: 'object', properties: { id: str('ID attività'), ...taskProps }, required: ['id'] },
    run: (c, a) => writeTask(c, 'update', String(a.id), pick(a, TASK_FIELDS)) },
  { name: 'set_task_state', scope: 'tasks:write', write: true,
    description: 'Completa, riapre, sposta nel cestino o ripristina un\'attività (non ricorrente per completa/riapri).',
    schema: { type: 'object', properties: { id: str('ID attività'),
      action: { type: 'string', enum: ['complete', 'reopen', 'delete', 'restore'] } }, required: ['id', 'action'] },
    run: (c, a) => {
      if (!['complete', 'reopen', 'delete', 'restore'].includes(String(a.action))) {
        throw new ApiError(400, 'invalid', 'action non valida.');
      }
      return writeTask(c, String(a.action), String(a.id), {});
    } },
  { name: 'list_events', scope: 'calendar:read', write: false,
    description: 'Eventi del calendario (Google in diretta, calendari di lavoro dalla copia del telefono, visite Semble solo come orari) in un intervallo fino a 62 giorni.',
    schema: { type: 'object', properties: { from: str('AAAA-MM-GG (default oggi)'), to: str('AAAA-MM-GG incluso (default +7)') } },
    run: (c, a) => listEvents(c, params(a, ['from', 'to'])) },
  { name: 'create_event', scope: 'calendar:write', write: true,
    description: 'Crea un evento nel calendario Google principale. Orari ISO; senza offset valgono come ora di Londra.',
    schema: { type: 'object', properties: { title: str('Titolo'), start: str('Inizio ISO'), end: str('Fine ISO'),
      all_day: { type: 'boolean' }, date: str('Giorno se all_day'), end_date: str('Ultimo giorno se all_day'),
      description: str('Descrizione'), location: str('Luogo') }, required: ['title'] },
    run: (c, a) => writeEvent(c, 'create', null, a) },
  { name: 'update_event', scope: 'calendar:write', write: true,
    description: 'Modifica un evento creato tramite questa API (titolo, orari, descrizione, luogo).',
    schema: { type: 'object', properties: { id: str('ID evento Google'), title: str('Titolo'), start: str('Inizio ISO'),
      end: str('Fine ISO'), all_day: { type: 'boolean' }, date: str(''), end_date: str(''),
      description: str(''), location: str('') }, required: ['id'] },
    run: (c, a) => { const { id, ...rest } = a; return writeEvent(c, 'update', String(id), rest); } },
  { name: 'delete_event', scope: 'calendar:write', write: true,
    description: 'Cancella un evento creato tramite questa API.',
    schema: { type: 'object', properties: { id: str('ID evento Google') }, required: ['id'] },
    run: (c, a) => writeEvent(c, 'delete', String(a.id), {}) },
  { name: 'semble_availability', scope: 'semble:read', write: false,
    description: 'Fasce Semble per giorno (disponibile, indisponibile, slot liberi), ora di Londra, fino a 28 giorni. Nessun dato di prenotazioni o pazienti.',
    schema: { type: 'object', properties: { from: str('AAAA-MM-GG'), to: str('AAAA-MM-GG incluso') } },
    run: (c, a) => readAvailability(c, params(a, ['from', 'to'])) },
  { name: 'semble_set_availability', scope: 'semble:write', write: true,
    description: 'Aggiunge in Semble una disponibilità (available=true) o indisponibilità (false) di un giorno, orari di Londra. Una disponibilità sopra un\'indisponibilità di un solo giorno la sostituisce, come nell\'app.',
    schema: { type: 'object', properties: { date: str('AAAA-MM-GG'), start_time: str('HH:MM'), end_time: str('HH:MM'),
      available: { type: 'boolean' } }, required: ['date', 'start_time', 'end_time', 'available'] },
    run: (c, a) => addAvailability(c, a) },
  { name: 'semble_remove_rule', scope: 'semble:write', write: true,
    description: 'Toglie da Semble una regola di un solo giorno (mai le ricorrenti).',
    schema: { type: 'object', properties: { rule_id: str('rule_id da semble_availability'), date: str('AAAA-MM-GG') },
      required: ['rule_id', 'date'] },
    run: (c, a) => removeRule(c, String(a.rule_id), params(a, ['date'])) },
];

async function mcp(ctx: Ctx, message: Json): Promise<Json | null> {
  const id = message.id ?? null;
  const ok = (result: unknown) => ({ jsonrpc: '2.0', id, result });
  const method = String(message.method ?? '');
  if (id === null && method.startsWith('notifications/')) return null;
  switch (method) {
    case 'initialize':
      return ok({ protocolVersion: (message.params as Json | undefined)?.protocolVersion ?? '2025-06-18',
        capabilities: { tools: {} }, serverInfo: { name: 'todoapp', version: API_VERSION },
        instructions: 'TodoApp del Dr Merola: attività, calendario e fasce Semble. Ora di Londra. ' +
          'Nessun dato clinico o di pazienti è disponibile. Chiedi conferma all\'utente prima di ogni scrittura.' });
    case 'ping': return ok({});
    case 'tools/list':
      return ok({ tools: TOOLS.filter(t => ctx.token.scopes.includes(t.scope)).map(t => ({
        name: t.name, description: t.description, inputSchema: t.schema,
        annotations: { readOnlyHint: !t.write, destructiveHint: t.write, openWorldHint: false } })) });
    case 'tools/call': {
      const p = (message.params ?? {}) as Json;
      const tool = TOOLS.find(t => t.name === p.name);
      if (!tool) return { jsonrpc: '2.0', id, error: { code: -32602, message: 'Unknown tool' } };
      try {
        need(ctx, tool.scope);
        const result = await tool.run(ctx, (p.arguments ?? {}) as Json);
        return ok({ content: [{ type: 'text', text: JSON.stringify(result) }], structuredContent: result as Json });
      } catch (e) {
        const text = e instanceof ApiError ? `${e.code}: ${e.message}` : 'internal error';
        return ok({ content: [{ type: 'text', text }], isError: true });
      }
    }
    default:
      return { jsonrpc: '2.0', id, error: { code: -32601, message: 'Method not found' } };
  }
}

// ---------------------------------------------------------------- HTTP

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, content-type, x-agent-token, mcp-session-id, mcp-protocol-version',
  'Access-Control-Allow-Methods': 'GET, POST, PATCH, DELETE, OPTIONS',
};

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status, headers: { ...CORS, 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' },
  });
}

function tokenOf(req: Request, segments: string[]): string | null {
  const auth = req.headers.get('authorization') ?? '';
  const bearer = /^Bearer\s+(tda_[a-f0-9]{64})$/i.exec(auth.trim())?.[1];
  if (bearer) return bearer;
  const header = req.headers.get('x-agent-token');
  if (header) return header.trim();
  // MCP clients that cannot send headers: /mcp/<token> (see the docs on risk).
  if (segments[0] === 'mcp' && segments[1]?.startsWith('tda_')) return segments[1];
  return null;
}

export async function handle(req: Request, env: Env, f: Fetch = fetch): Promise<Response> {
  if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: CORS });
  const url = new URL(req.url);
  const all = url.pathname.split('/').filter(Boolean);
  const at = all.indexOf('todo-agent-api');
  const segments = at >= 0 ? all.slice(at + 1) : all;
  const route = segments.join('/');
  try {
    if (req.method === 'GET' && (route === 'openapi.json' || route === '')) {
      // Inside Supabase the request URL is internal (http, no /functions/v1):
      // the public address comes from SUPABASE_URL.
      const server = env.SUPABASE_URL
        ? `${env.SUPABASE_URL.replace(/\/+$/, '')}/functions/v1/todo-agent-api`
        : `${url.origin}${at >= 0 ? `/${all.slice(0, at + 1).join('/')}` : ''}`;
      return json(200, openapi(server));
    }
    const secret = tokenOf(req, segments);
    if (!secret) throw new ApiError(401, 'unauthorized', 'Manca il token: Authorization: Bearer tda_…');
    const rows = await rpc(env, f, 'agent_api_authenticate_v1', { secret }) as Token[];
    if (!rows?.length) throw new ApiError(401, 'unauthorized', 'Token non valido.');
    const ctx: Ctx = { env, fetch: f, token: rows[0] };
    const body = async (): Promise<Json> => {
      if (req.method === 'GET' || req.method === 'DELETE') return {};
      const parsed = await req.json().catch(() => { throw new ApiError(400, 'invalid', 'Corpo JSON non valido.'); });
      if (typeof parsed !== 'object' || parsed === null || Array.isArray(parsed)) {
        throw new ApiError(400, 'invalid', 'Il corpo deve essere un oggetto JSON.');
      }
      return parsed as Json;
    };

    if (segments[0] === 'mcp') {
      if (req.method !== 'POST') return json(405, { error: 'method_not_allowed' });
      const message = await req.json().catch(() => null);
      if (Array.isArray(message)) {
        const out = (await Promise.all(message.map(m => mcp(ctx, m as Json)))).filter(Boolean);
        return out.length ? json(200, out) : new Response(null, { status: 202, headers: CORS });
      }
      if (!message || typeof message !== 'object') {
        return json(400, { jsonrpc: '2.0', id: null, error: { code: -32700, message: 'Parse error' } });
      }
      const out = await mcp(ctx, message as Json);
      return out ? json(200, out) : new Response(null, { status: 202, headers: CORS });
    }

    const q = url.searchParams;
    const [v, area, id, action] = segments;
    if (v !== 'v1') throw new ApiError(404, 'not_found', 'Percorso sconosciuto.');
    const m = req.method;
    if (area === 'me' && m === 'GET') return json(200, { label: ctx.token.label, scopes: ctx.token.scopes, time_zone: LONDON, api_version: API_VERSION });
    if (area === 'tasks') {
      if (!id && m === 'GET') return json(200, await listTasks(ctx, q));
      if (!id && m === 'POST') return json(201, await writeTask(ctx, 'create', null, await body()));
      if (id && !action && m === 'PATCH') return json(200, await writeTask(ctx, 'update', id, await body()));
      if (id && !action && m === 'DELETE') return json(200, await writeTask(ctx, 'delete', id, {}));
      if (id && m === 'POST' && ['complete', 'reopen', 'restore'].includes(action)) {
        return json(200, await writeTask(ctx, action, id, {}));
      }
    }
    if (area === 'calendar' && id === 'events') {
      const eventId = action;
      if (!eventId && m === 'GET') return json(200, await listEvents(ctx, q));
      if (!eventId && m === 'POST') return json(201, await writeEvent(ctx, 'create', null, await body()));
      if (eventId && m === 'PATCH') return json(200, await writeEvent(ctx, 'update', eventId, await body()));
      if (eventId && m === 'DELETE') return json(200, await writeEvent(ctx, 'delete', eventId, {}));
    }
    if (area === 'semble' && id === 'availability') {
      if (!action && m === 'GET') return json(200, await readAvailability(ctx, q));
      if (!action && m === 'POST') return json(201, await addAvailability(ctx, await body()));
      if (action && m === 'DELETE') return json(200, await removeRule(ctx, action, q));
    }
    throw new ApiError(404, 'not_found', 'Percorso sconosciuto.');
  } catch (e) {
    if (e instanceof ApiError) return json(e.status, { error: e.code, message: e.message });
    // Never log request bodies or titles: only the error class.
    console.error('agent-api internal error', (e as Error)?.name ?? 'unknown');
    return json(500, { error: 'internal', message: 'Errore interno.' });
  }
}

// ---------------------------------------------------------------- OpenAPI

export function openapi(server: string): Json {
  const bearer = [{ bearer: [] }];
  const ok = { '200': { description: 'OK', content: { 'application/json': { schema: { type: 'object' } } } } };
  const q = (name: string, description: string, required = false) =>
    ({ name, in: 'query', required, description, schema: { type: 'string' } });
  const bodyOf = (properties: Json, required: string[] = []) =>
    ({ required: true, content: { 'application/json': { schema: { type: 'object', properties, required } } } });
  const idParam = { name: 'id', in: 'path', required: true, schema: { type: 'string' } };
  const tool = (n: string) => TOOLS.find(t => t.name === n)!.schema.properties as Json;
  return {
    openapi: '3.1.0',
    info: { title: 'TodoApp Agent API', version: API_VERSION,
      description: 'Attività, calendario e fasce Semble di TodoApp. Orari di Londra. Nessun dato clinico. Chiedere conferma all\'utente prima di ogni scrittura.' },
    servers: [{ url: server }],
    components: { securitySchemes: { bearer: { type: 'http', scheme: 'bearer' } }, schemas: {} },
    security: bearer,
    paths: {
      '/v1/me': { get: { operationId: 'whoAmI', summary: 'Permessi del token', responses: ok } },
      '/v1/tasks': {
        get: { operationId: 'listTasks', summary: 'Attività aperte e progetti (senza note)',
          parameters: [q('from', 'AAAA-MM-GG'), q('to', 'AAAA-MM-GG'), q('project_id', ''), q('q', 'Testo nel titolo'),
            q('include_completed', 'true per includere le completate'), q('limit', 'max 500')], responses: ok },
        post: { operationId: 'createTask', summary: 'Crea attività', requestBody: bodyOf(taskProps, ['title']), responses: ok },
      },
      '/v1/tasks/{id}': {
        patch: { operationId: 'updateTask', summary: 'Modifica attività', parameters: [idParam], requestBody: bodyOf(taskProps), responses: ok },
        delete: { operationId: 'deleteTask', summary: 'Sposta nel cestino', parameters: [idParam], responses: ok },
      },
      '/v1/tasks/{id}/complete': { post: { operationId: 'completeTask', summary: 'Completa', parameters: [idParam], responses: ok } },
      '/v1/tasks/{id}/reopen': { post: { operationId: 'reopenTask', summary: 'Riapri', parameters: [idParam], responses: ok } },
      '/v1/tasks/{id}/restore': { post: { operationId: 'restoreTask', summary: 'Ripristina dal cestino', parameters: [idParam], responses: ok } },
      '/v1/calendar/events': {
        get: { operationId: 'listEvents', summary: 'Eventi (max 62 giorni)', parameters: [q('from', 'AAAA-MM-GG'), q('to', 'AAAA-MM-GG incluso')], responses: ok },
        post: { operationId: 'createEvent', summary: 'Crea evento nel calendario Google principale', requestBody: bodyOf(tool('create_event'), ['title']), responses: ok },
      },
      '/v1/calendar/events/{id}': {
        patch: { operationId: 'updateEvent', summary: 'Modifica evento creato dall\'API', parameters: [idParam], requestBody: bodyOf(tool('create_event')), responses: ok },
        delete: { operationId: 'deleteEvent', summary: 'Cancella evento creato dall\'API', parameters: [idParam], responses: ok },
      },
      '/v1/semble/availability': {
        get: { operationId: 'sembleAvailability', summary: 'Fasce Semble per giorno (max 28 giorni)', parameters: [q('from', 'AAAA-MM-GG'), q('to', 'AAAA-MM-GG incluso')], responses: ok },
        post: { operationId: 'sembleSetAvailability', summary: 'Aggiunge disponibilità o indisponibilità di un giorno', requestBody: bodyOf(tool('semble_set_availability'), ['date', 'start_time', 'end_time', 'available']), responses: ok },
      },
      '/v1/semble/availability/{id}': {
        delete: { operationId: 'sembleRemoveRule', summary: 'Toglie una regola di un solo giorno', parameters: [idParam, q('date', 'AAAA-MM-GG', true)], responses: ok },
      },
    },
  };
}

// ---------------------------------------------------------------- entry

declare const Deno: { serve: (h: (r: Request) => Promise<Response>) => void; env: { get(k: string): string | undefined } } | undefined;

if (typeof Deno !== 'undefined') {
  const read = (k: string) => Deno!.env.get(k);
  Deno.serve(req => handle(req, {
    SUPABASE_URL: read('SUPABASE_URL') ?? '',
    SUPABASE_SERVICE_ROLE_KEY: read('SUPABASE_SERVICE_ROLE_KEY') ?? '',
    GOOGLE_SERVICE_ACCOUNT_JSON: read('GOOGLE_SERVICE_ACCOUNT_JSON'),
    GOOGLE_CALENDAR_ID: read('GOOGLE_CALENDAR_ID'),
    GOOGLE_READ_CALENDAR_IDS: read('GOOGLE_READ_CALENDAR_IDS'),
    AGENT_CALENDAR_EDIT_ANY: read('AGENT_CALENDAR_EDIT_ANY'),
    SEMBLE_API_KEY: read('SEMBLE_API_KEY'),
    SEMBLE_USER_ID: read('SEMBLE_USER_ID'),
    SEMBLE_ROOM_ID: read('SEMBLE_ROOM_ID'),
  }));
}
