import http from 'node:http';
import {DatabaseSync} from 'node:sqlite';
import {createHash, createHmac, timingSafeEqual} from 'node:crypto';
import {mkdirSync, chmodSync} from 'node:fs';
import {dirname, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {isIP} from 'node:net';
import {validateReport, uuidPattern} from './validation.mjs';

const digest = value => createHash('sha256').update(value).digest('hex');
const equal = (a,b) => typeof a==='string' && typeof b==='string' && Buffer.byteLength(a)===Buffer.byteLength(b) && timingSafeEqual(Buffer.from(a),Buffer.from(b));
export function createCollector(options={}) {
  const adminToken=options.adminToken ?? process.env.ADMIN_TOKEN;
  const deletionSecret=options.deletionSecret ?? process.env.DELETION_SECRET;
  if (!adminToken || adminToken.length<32 || !deletionSecret || deletionSecret.length<32 || adminToken===deletionSecret || /REEMPLAZAR|CHANGE_ME/.test(adminToken+deletionSecret)) throw Error('Set distinct ADMIN_TOKEN and DELETION_SECRET (32+ characters each, no example values)');
  const dbPath=options.dbPath ?? process.env.DB_PATH ?? './data/reports.sqlite';
  const retentionDays=Number(options.retentionDays ?? process.env.RETENTION_DAYS ?? 365);
  const maxReports=Number(options.maxReports ?? process.env.MAX_REPORTS ?? 100000);
  const dailyLimit=Number(options.dailyLimit ?? process.env.DAILY_LIMIT ?? 5000);
  if (![retentionDays,maxReports,dailyLimit].every(x=>Number.isInteger(x)&&x>0)) throw Error('Invalid limits');
  if (dbPath!==':memory:') mkdirSync(dirname(resolve(dbPath)),{recursive:true,mode:0o700});
  const db=new DatabaseSync(dbPath);
  db.exec('PRAGMA journal_mode=WAL; PRAGMA synchronous=FULL; PRAGMA busy_timeout=5000; CREATE TABLE IF NOT EXISTS reports (id TEXT PRIMARY KEY, received_at TEXT NOT NULL, model TEXT NOT NULL, profile TEXT NOT NULL, app_version TEXT NOT NULL, payload TEXT NOT NULL, hash TEXT NOT NULL); CREATE INDEX IF NOT EXISTS reports_group ON reports(model,profile,app_version);');
  if (dbPath!==':memory:') chmodSync(dbPath,0o600);
  const insert=db.prepare('INSERT INTO reports VALUES (?,?,?,?,?,?,?)');
  const get=db.prepare('SELECT * FROM reports WHERE id=?');
  const count=db.prepare('SELECT count(*) AS n FROM reports');
  const dayCount=db.prepare('SELECT count(*) AS n FROM reports WHERE received_at>=?');
  const remove=db.prepare('DELETE FROM reports WHERE id=?');
  const prune=db.prepare('DELETE FROM reports WHERE received_at<?');
  const ips=new Map();
  const perHour=Number(options.perHour ?? 60);
  const trustProxy=options.trustProxy ?? process.env.TRUST_PROXY==='1';
  const receipt=id=>createHmac('sha256',deletionSecret).update(`delete:${id}`).digest('hex');
  let lastPrune=0;
  function reply(res,status,body) {
    res.writeHead(status,{'Content-Type':'application/json; charset=utf-8','Cache-Control':'no-store','X-Content-Type-Options':'nosniff'});
    res.end(JSON.stringify(body));
  }
  function authorized(req) {return equal(req.headers.authorization,`Bearer ${adminToken}`);}
  function acceptRate(req) {
    const now=Date.now(), hour=Math.floor(now/3600000);
    let ip=req.socket.remoteAddress ?? 'unknown';
    if (trustProxy && ['127.0.0.1','::1','::ffff:127.0.0.1'].includes(ip)) {
      const forwarded=String(req.headers['x-forwarded-for']??'').split(',').at(-1).trim();
      if (isIP(forwarded)) ip=forwarded;
    }
    // Only an in-memory salted hash of the source address; no IP is saved to SQLite.
    const key=createHmac('sha256',deletionSecret).update(`${hour}:${ip}`).digest('hex');
    if (ips.size>10000) for (const [k,v] of ips) if(v.hour!==hour) ips.delete(k);
    if (ips.size>10000 && !ips.has(key)) return false;
    const entry=ips.get(key)??{hour,n:0}; entry.n++; ips.set(key,entry);
    return entry.n<=perHour;
  }
  const server=http.createServer(async(req,res)=>{
    try {
      const url=new URL(req.url,'http://localhost');
      if(req.method==='GET' && url.pathname==='/healthz') return reply(res,200,{ok:true});
      if(req.method==='POST' && url.pathname==='/v1/reports') {
        if(!acceptRate(req)) return reply(res,429,{error:'Rate limit'});
        if(!/^application\/json(?:\s*;.*)?$/i.test(req.headers['content-type']??'')) return reply(res,415,{error:'Expected JSON'});
        const limit=256*1024;
        if(Number(req.headers['content-length'])>limit) return reply(res,413,{error:'Body too large'});
        let size=0;const chunks=[];
        for await(const chunk of req) {size+=chunk.length;if(size>limit){reply(res,413,{error:'Body too large'});req.resume();return;}chunks.push(chunk);}
        let payload;try{payload=JSON.parse(Buffer.concat(chunks).toString('utf8'));}catch{return reply(res,400,{error:'Invalid JSON'});}
        const r=validateReport(payload), id=r.report_id.toLowerCase();
        r.report_id=id;
        // Canonical key order makes retries independent of JSON object ordering.
        const canonical=JSON.stringify(Object.fromEntries(Object.keys(r).sort().map(k=>[k,r[k]])));
        const hash=digest(canonical), existing=get.get(id);
        if(existing){if(existing.hash!==hash)return reply(res,409,{error:'ID already used with different data'});return reply(res,200,{accepted:true,id,deletion_token:receipt(id),duplicate:true});}
        const now=new Date();
        if(Date.now()-lastPrune>3600000){prune.run(new Date(Date.now()-retentionDays*86400000).toISOString());lastPrune=Date.now();}
        if(count.get().n>=maxReports || dayCount.get(now.toISOString().slice(0,10)).n>=dailyLimit)return reply(res,503,{error:'Collection quota reached'});
        insert.run(id,now.toISOString(),r.model,r.profile,r.app_version,canonical,hash);
        return reply(res,201,{accepted:true,id,deletion_token:receipt(id)});
      }
      const match=/^\/v1\/reports\/([a-fA-F0-9-]+)$/.exec(url.pathname);
      if(req.method==='DELETE' && match && uuidPattern.test(match[1])) {
        const id=match[1].toLowerCase();
        if(!authorized(req)&&!equal(req.headers.authorization,`Bearer ${receipt(id)}`))return reply(res,401,{error:'Unauthorized'});
        remove.run(id);return reply(res,200,{deleted:true,id});
      }
      if(req.method==='GET' && url.pathname==='/v1/export.ndjson') {
        if(!authorized(req))return reply(res,401,{error:'Unauthorized'});
        res.writeHead(200,{'Content-Type':'application/x-ndjson','Cache-Control':'no-store','X-Content-Type-Options':'nosniff'});
        for(const row of db.prepare('SELECT received_at,payload FROM reports ORDER BY received_at').iterate()){
          if(!res.write(JSON.stringify({received_at:row.received_at,report:JSON.parse(row.payload)})+'\n'))await new Promise(resolve=>res.once('drain',resolve));
        }
        return res.end();
      }
      if(req.method==='GET' && url.pathname==='/v1/stats') {
        if(!authorized(req))return reply(res,401,{error:'Unauthorized'});
        const model=url.searchParams.get('model'),profile=url.searchParams.get('profile'),version=url.searchParams.get('app_version');
        if(!model || !profile || !version)return reply(res,400,{error:'Specify model, profile and app_version'});
        const groups=new Map();
        for(const row of db.prepare('SELECT payload FROM reports WHERE model=? AND profile=? AND app_version=?').iterate(model,profile,version)){
          const r=JSON.parse(row.payload), key=JSON.stringify([r.workers,r.architecture,r.os_version]);
          const group=groups.get(key)??{workers:r.workers,architecture:r.architecture,os_version:r.os_version,total:0,wide_span:0,capacities:[]};
          group.total++;if(r.quality==='wide_span_end_unconfirmed')group.wide_span++;
          if(r.capacity_health_pct!==null)group.capacities.push(r.capacity_health_pct);groups.set(key,group);
        }
        return reply(res,200,{model,profile,app_version:version,groups:[...groups.values()].map(g=>{
          g.capacities.sort((a,b)=>a-b);const n=g.capacities.length;const median=n?(g.capacities[Math.floor((n-1)/2)]+g.capacities[Math.floor(n/2)])/2:null;
          return {workers:g.workers,architecture:g.architecture,os_version:g.os_version,total:g.total,wide_span:g.wide_span,capacity_samples:n,median_capacity_pct:median};
        }),validated_reference:false,note:'Public contributions are unverified and may repeat devices; no automatic health or runtime baseline is inferred.'});
      }
      return reply(res,404,{error:'Not found'});
    }catch(error){options.onError?.(error);if(!res.headersSent)reply(res,error.status??500,{error:error.status?error.message:'Internal error'});else res.destroy();}
  });
  server.requestTimeout=20000;server.headersTimeout=10000;server.maxHeadersCount=32;
  server.on('close',()=>db.close());
  return {server,db};
}
if(process.argv[1] && resolve(process.argv[1])===fileURLToPath(import.meta.url)) {
  const {server}=createCollector();
  server.listen(Number(process.env.PORT??8080),process.env.HOST??'127.0.0.1',()=>console.log('Mac Battery tester collector ready'));
  for(const signal of ['SIGTERM','SIGINT'])process.on(signal,()=>server.close());
}
