import test from 'node:test';
import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import {mkdtempSync,rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createCollector} from '../server/server.mjs';
import {validateReport} from '../server/validation.mjs';

const admin='A'.repeat(40),secret='B'.repeat(40);
export function sample() {return {
  schema_version:1,app_version:'0.3.0',report_id:randomUUID(),consent_version:'1',
  model:'MacBookPro18,3',architecture:'arm64',os_version:'15.1.0',profile:'moderada',workers:4,interval_s:10,
  duration_s:3600,start_pct:100,end_pct:10,sample_count:361,capacity_health_pct:88,
  health_source:'raw_capacity_ratio',cycles:250,cycle_limit:1000,assessment:'capacity_preserved',
  finish_kind:'interrupted',quality:'wide_span_end_unconfirmed',series:[[0,100,12000,-1000,30,-12],[3600,10,11000,-2000,40,-22]]
};}
test('server refuses missing, shared or example administration secrets',()=>{
  assert.throws(()=>createCollector({adminToken:'short',deletionSecret:secret,dbPath:':memory:'}));
  assert.throws(()=>createCollector({adminToken:admin,deletionSecret:admin,dbPath:':memory:'}));
  assert.throws(()=>createCollector({adminToken:'REEMPLAZAR_POR_64_CARACTERES_ALEATORIOS',deletionSecret:secret,dbPath:':memory:'}));
});
async function fixture(t,options={}) {
  const collector=createCollector({adminToken:admin,deletionSecret:secret,dbPath:':memory:',onError:error=>{if(!error.status)console.error(error);},...options});
  await new Promise(resolve=>collector.server.listen(0,'127.0.0.1',resolve));
  t.after(()=>new Promise(resolve=>{collector.server.closeAllConnections();collector.server.close(resolve);}));
  const base=`http://127.0.0.1:${collector.server.address().port}`;
  const post=(body,headers={})=>fetch(base+'/v1/reports',{method:'POST',headers:{'Content-Type':'application/json',...headers},body:JSON.stringify(body)});
  return {...collector,base,post};
}
test('whitelist rejects personal data, malformed series and inconsistent quality',()=>{
  assert.doesNotThrow(()=>validateReport(sample()));
  for(const key of ['serial','uuid','username','email','specifications'])assert.throws(()=>validateReport({...sample(),[key]:'private'}));
  assert.throws(()=>validateReport({...sample(),series:[[0,100,'SERIAL',-100,30,-12]]}));
  assert.throws(()=>validateReport({...sample(),start_pct:50}));
  assert.throws(()=>validateReport({...sample(),capacity_health_pct:null}));
  assert.throws(()=>validateReport({...sample(),series:[[100,100,12000,-100,30,-12],[0,10,12000,-100,30,-12]]}));
});
test('ingest, idempotent retries, conflict and authenticated export/statistics',async t=>{
  const f=await fixture(t),r=sample();
  let response=await f.post(r);assert.equal(response.status,201);const receipt=await response.json();assert.equal(receipt.accepted,true);
  assert.equal((await f.post(r)).status,200);
  assert.equal((await f.post({...r,cycles:251})).status,409);
  assert.equal(f.db.prepare('SELECT count(*) AS n FROM reports').get().n,1);
  assert.equal((await fetch(f.base+'/v1/export.ndjson')).status,401);
  response=await fetch(f.base+'/v1/export.ndjson',{headers:{Authorization:`Bearer ${admin}`}});
  const exported=JSON.parse((await response.text()).trim());assert.deepEqual(exported.report,r);
  assert.equal(Object.hasOwn(exported,'ip'),false);
  const stats=await (await fetch(f.base+'/v1/stats?model=MacBookPro18%2C3&profile=moderada&app_version=0.3.0',{headers:{Authorization:`Bearer ${admin}`}})).json();
  assert.equal(stats.validated_reference,false);assert.equal(stats.groups[0].median_capacity_pct,88);
  assert.equal((await fetch(f.base+'/v1/reports/'+r.report_id,{method:'DELETE'})).status,401);
  assert.equal((await fetch(f.base+'/v1/reports/'+r.report_id,{method:'DELETE',headers:{Authorization:`Bearer ${receipt.deletion_token}`}})).status,200);
  assert.equal(f.db.prepare('SELECT count(*) AS n FROM reports').get().n,0);
});
test('only a small bounded body and application/json are accepted',async t=>{
  const f=await fixture(t);
  assert.equal((await f.post({...sample(),serial:'secret'})).status,422);
  assert.equal((await fetch(f.base+'/v1/reports',{method:'POST',headers:{'Content-Type':'text/plain'},body:'{}'})).status,415);
  assert.equal((await fetch(f.base+'/v1/reports',{method:'POST',headers:{'Content-Type':'application/json'},body:'{'})).status,400);
  assert.equal((await fetch(f.base+'/v1/reports',{method:'POST',headers:{'Content-Type':'application/json'},body:' '.repeat(262145)})).status,413);
});
test('public collection has rate and persistent database quotas',async t=>{
  const f=await fixture(t,{perHour:1});assert.equal((await f.post(sample())).status,201);assert.equal((await f.post(sample())).status,429);
  const g=await fixture(t,{maxReports:1});assert.equal((await g.post(sample())).status,201);assert.equal((await g.post(sample())).status,503);
  const h=await fixture(t,{dailyLimit:1});assert.equal((await h.post(sample())).status,201);assert.equal((await h.post(sample())).status,503);
});
test('SQLite retains a report across a server restart',async t=>{
  const folder=mkdtempSync(join(tmpdir(),'mbt-'));t.after(()=>rmSync(folder,{recursive:true,force:true}));
  const path=join(folder,'reports.sqlite');const first=createCollector({adminToken:admin,deletionSecret:secret,dbPath:path});
  const r=sample();first.db.prepare('INSERT INTO reports VALUES (?,?,?,?,?,?,?)').run(r.report_id,new Date().toISOString(),r.model,r.profile,r.app_version,JSON.stringify(r),'test');first.db.close();
  const second=createCollector({adminToken:admin,deletionSecret:secret,dbPath:path});assert.equal(second.db.prepare('SELECT count(*) AS n FROM reports').get().n,1);second.db.close();
});
