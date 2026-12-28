import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import vm from 'node:vm';
import {createHash, randomUUID} from 'node:crypto';

const source = await readFile(new URL('./Code.js', import.meta.url), 'utf8');
let body = 'last good copy', code = 200, triggers = [], locked = 0, logs = [];
const task = (id, title, extra = {}) => ({type: 'task', id, month: '2026-11', title, project: null,
  created: '2026-10-01', completed: '2026-11-03', planned: null, date_changes: 0, origin: 'utente', ...extra});
const fixture = {schema_version: 1, exported_at: '2026-12-02T06:00:00Z', from: '2025-12-01', to: '2026-12-01',
  items: [task('a', 'Inviare\n2026-10 finta', {date_changes: 4, secret: 'DO NOT WRITE'}),
    task('b', 'Chiamare PAZIENTE Rossi'), task('c', 'Sentire Verdì', {project: 'Verdi'}),
    {type: 'series', id: 's', month: '2026-10', title: 'Palestra', project: null, completed: '2026-10-30', count: 9}]};
let fetched = fixture, reads = 0;
const props = {SUPABASE_URL: 'https://example.supabase.co', SUPABASE_ANON_KEY: 'public-fixture',
  HIDDEN_WORDS: 'verdi, '};
const context = vm.createContext({
  PropertiesService: {getScriptProperties: () => ({getProperty: k => { reads++; return props[k] ?? null; },
    setProperty: (k, v) => { props[k] = v; }, deleteProperty: k => { delete props[k]; }})},
  Utilities: {getUuid: randomUUID, DigestAlgorithm: {SHA_256: 'sha256'}, Charset: {UTF_8: 'utf8'},
    computeDigest: (algorithm, value) => [...createHash(algorithm).update(value).digest()]},
  console: {log: line => logs.push(line)},
  LockService: {getScriptLock: () => ({tryLock: () => { locked++; return true; }, releaseLock: () => locked--})},
  UrlFetchApp: {fetch: (url, options) => {
    assert.equal(options.followRedirects, false);
    assert.equal(url.includes(props.ARCHIVE_TOKEN), false);
    assert.equal(options.headers['x-second-brain-archive-token'], props.ARCHIVE_TOKEN);
    return {getResponseCode: () => code, getContentText: () => JSON.stringify(fetched)};
  }},
  DocumentApp: {getActiveDocument: () => ({getBody: () => ({setText: text => { body = text; }}), saveAndClose: () => {}})},
  ScriptApp: {getProjectTriggers: () => triggers,
    newTrigger: name => ({timeBased: () => ({onMonthDay: d => ({atHour: () => ({create: () => {
      assert.equal(d, 2); triggers.push({getHandlerFunction: () => name});
    }})})})}),
    deleteTrigger: t => { triggers = triggers.filter(x => x !== t); }},
});
vm.runInContext(source, context);

context.prepareArchive();
const token = props.ARCHIVE_TOKEN;
context.prepareArchive();
assert.equal(props.ARCHIVE_TOKEN, token, 'the key does not rotate');
assert.match(token, /^[a-f0-9]{64}$/);
assert.ok(logs.every(l => /^ARCHIVE_TOKEN_SHA256=[a-f0-9]{64}$/.test(l) && !l.includes(token)));

// Nothing is written or scheduled before the titles have been approved.
assert.throws(() => context.installArchive(), /Prima leggere/);
code = 403;
assert.throws(() => context.approvaTitoli(), /errore sorgente 403/);
code = 200;
assert.throws(() => context.installArchive(), /Prima leggere/, 'a failed approval does not count');
assert.equal(body, 'last good copy');
assert.equal(triggers.length, 0);

context.approvaTitoli();
assert.equal(body, 'last good copy', 'the approval writes nothing');
context.installArchive(); context.installArchive();
assert.equal(triggers.length, 1);
assert.match(body, /2026-11: 3 attività concluse, 1 con data cambiata, 0 completamenti/);
assert.match(body, /2026-10: 0 attività concluse, 0 con data cambiata, 9 completamenti/);
assert.match(body, /Inviare\\n2026-10 finta/, 'a title cannot start a line');
for (const text of ['Rossi', 'Verd', 'DO NOT WRITE']) assert.ok(!body.includes(text), text);
assert.equal(body.split('[titolo omesso]').length - 1, 3, 'two titles and one project');

// Errors keep the last good copy.
const good = body;
const fails = (change, pattern) => {
  fetched = {...fixture, ...change};
  assert.throws(() => context.syncArchive(), pattern);
  assert.equal(body, good);
};
fails({schema_version: 2}, /Schema/);
fails({items: [{...fixture.items[0], completed: null}]}, /non valida/);
fails({items: [task('x', 'y'.repeat(900001))]}, /troppo grande/);
fetched = fixture; code = 403;
assert.throws(() => context.syncArchive(), /errore sorgente 403/);
assert.equal(body, good);
code = 200;
context.syncArchive();
assert.equal(body, good, 'same state, same document');

// Reading a property is a slow remote call: never once per title.
fetched = {...fixture, items: Array.from({length: 2000}, (_, n) => task(`n${n}`, `Voce ${n}`))};
reads = 0;
context.syncArchive();
assert.ok(reads < 15, `${reads} property reads`);
fetched = fixture;

// A changed filter needs a new approval.
props.HIDDEN_WORDS = '';
assert.throws(() => context.syncArchive(), /Prima leggere/);
props.TITLES = 'off';
context.approvaTitoli(); context.syncArchive();
assert.ok(!body.includes('Palestra'));
fetched = {...fixture, items: []};
context.syncArchive();
assert.match(body, /Nessuna attività conclusa/);

props.SUPABASE_URL = 'https://untrusted.example';
assert.throws(() => context.syncArchive(), /Configurare/);
context.stopArchive();
assert.equal(triggers.length, 0);
assert.equal(locked, 0, 'every lock released');
assert.equal(logs.length, 2, 'no title or error in the logs');
console.log('Second Brain archive: approval, filter, rendering, last good copy, trigger OK');
