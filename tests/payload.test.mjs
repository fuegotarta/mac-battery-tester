import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync,existsSync} from 'node:fs';
import {validateReport} from '../server/validation.mjs';
const latest=new URL('../.test-output/latest.txt',import.meta.url);
test('the real awk client payload conforms to server schema',{skip:!existsSync(latest)},()=>{
  const raw=readFileSync(latest,'utf8').trim();
  const path=process.platform==='win32'?raw.replace(/^\/([a-z])\//,(_,drive)=>drive.toUpperCase()+':/'):raw;
  const payload=JSON.parse(readFileSync(path+'/payload.json','utf8'));
  assert.doesNotThrow(()=>validateReport(payload));
  assert.equal(payload.capacity_health_pct,88);assert.equal(payload.cycle_limit,1000);
  assert.equal(payload.finish_kind,'interrupted');assert.equal(payload.quality,'wide_span_end_unconfirmed');
  assert.equal(payload.model,'MacBookPro18,3');assert.equal(payload.architecture,'arm64');assert.equal(payload.os_version,'15.1.0');
  assert.ok(!JSON.stringify(payload).includes('SERIE-PRIVADA'));
});
