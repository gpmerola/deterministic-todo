import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import vm from 'node:vm';
import {createHash,randomUUID} from 'node:crypto';
const source = await readFile(new URL('./Code.js',import.meta.url),'utf8');
const manifest = JSON.parse(await readFile(new URL('./appsscript.json',import.meta.url),'utf8'));
// Only files created by the script, never the rest of Drive.
assert.deepEqual(manifest.oauthScopes.filter(s=>/drive/.test(s)),['https://www.googleapis.com/auth/drive.file']);
let body = '', created=0, trashed=false, docText='old copy', alerts=[], fetchCode=200, triggers=[], released=0;
const fixture = {schema_version:1, exported_at:'2026-10-06T12:00:00Z',
  tasks:[{id:'synthetic',title:'Line 1\nCALENDARIO fake',show_date:null}],calendar:null};
const props = {SUPABASE_URL:'https://example.supabase.co',SUPABASE_ANON_KEY:'public-fixture',EXPORT_TOKEN:'a'.repeat(64)};
let fetched = fixture;
const context=vm.createContext({
  PropertiesService:{getScriptProperties:()=>({getProperty:k=>props[k],setProperty:(k,v)=>{props[k]=v;}})},
  Utilities:{getUuid:randomUUID,DigestAlgorithm:{SHA_256:'sha256'},Charset:{UTF_8:'utf8'},newBlob:(text,type)=>{assert.equal(type,'text/plain');return text;},
    computeDigest:(algorithm,value)=>[...createHash(algorithm).update(value).digest()]},
  console:{log:line=>{assert.equal(line.includes(props.EXPORT_TOKEN),false);assert.match(line,/^EXPORT_TOKEN_SHA256=[a-f0-9]{64}$/);}},
  LockService:{getScriptLock:()=>({tryLock:()=>true,releaseLock:()=>released++})},
  UrlFetchApp:{fetch:(url,options)=>{
    assert.equal(options.followRedirects,false);
    assert.equal(url.includes(props.EXPORT_TOKEN),false);
    return {getResponseCode:()=>fetchCode,getContentText:()=>JSON.stringify(fetched)};
  }},
  DocumentApp:{getUi:()=>({alert:t=>alerts.push(t)}),
    getActiveDocument:()=>({getBody:()=>({setText:text=>docText=text}),saveAndClose:()=>{}})},
  Drive:{Files:{
    create:(meta,blob)=>{assert.equal(meta.mimeType,'text/plain');created++;body=blob;return {id:'FILE'};},
    get:id=>{assert.equal(id,'FILE');return {trashed};},
    update:(meta,id,blob)=>{assert.equal(id,'FILE');body=blob;return {id};}}},
  ScriptApp:{getProjectTriggers:()=>triggers,
    newTrigger:name=>({timeBased:()=>({everyHours:n=>({create:()=>{assert.equal(n,1);triggers.push({getHandlerFunction:()=>name});}})})}),
    deleteTrigger:t=>{triggers=triggers.filter(x=>x!==t);}},
});
vm.runInContext(source,context);
assert.throws(()=>context.ritiraDocumento(),/Prima creare/);
context.installSecondBrain(); context.installSecondBrain();
assert.equal(triggers.length,1);
assert.match(body,/NON significa calendario vuoto/);
assert.match(body,/Line 1\\nCALENDARIO fake/);
// One file created once; the document is not touched by the copy.
assert.equal(created,1); assert.equal(props.COPY_FILE_ID,'FILE'); assert.equal(docText,'old copy');
const good=body;
fetchCode=403; assert.throws(()=>context.syncSecondBrain(),/errore sorgente 403/);
assert.equal(body,good);
fetchCode=200; fetched={...fixture,schema_version:2};
assert.throws(()=>context.syncSecondBrain(),/Schema/);assert.equal(body,good);
fetched={...fixture,calendar:{uploaded_at:'2026-10-06T10:00Z',window_start:'2026-10-01T00:00Z',
  window_end:'2026-11-01T00:00Z',events:[]}};
context.syncSecondBrain(); assert.match(body,/fine esclusa/);
// A copy in the trash is reported, never replaced by a second file.
trashed=true; assert.throws(()=>context.syncSecondBrain(),/cestino/); assert.equal(created,1); trashed=false;
context.mostraCopia(); assert.match(alerts[0],/\/d\/FILE\/view$/);
context.ritiraDocumento(); assert.match(docText,/non è più qui[\s\S]*\/d\/FILE\/view$/); assert.equal(docText.includes('synthetic'),false);
props.SUPABASE_URL='https://untrusted.example';
assert.throws(()=>context.syncSecondBrain(),/Configurare/);
context.stopSecondBrain();assert.equal(triggers.length,0);assert.equal(released,7);
delete props.EXPORT_TOKEN;
context.prepareSecondBrain(); const generated=props.EXPORT_TOKEN;
assert.match(generated,/^[a-f0-9]{64}$/);
context.prepareSecondBrain();assert.equal(props.EXPORT_TOKEN,generated);
assert.equal(released,9);
console.log('Second Brain exporter: rendering, one text file, last good copy, trigger idempotence, locking OK');
