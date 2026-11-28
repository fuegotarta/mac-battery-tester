const fields = new Set(['schema_version','app_version','report_id','consent_version','model','architecture','os_version','profile','workers','interval_s','duration_s','start_pct','end_pct','sample_count','capacity_health_pct','health_source','cycles','cycle_limit','assessment','finish_kind','quality','series']);
const choices = {
  architecture:['arm64','x86_64','unknown'], profile:['moderada','maxima','unknown'],
  health_source:['unavailable','macos_percentage','raw_capacity_ratio','legacy_capacity_ratio'],
  assessment:['unknown','capacity_preserved','capacity_reduced','service_recommended','battery_fault'],
  finish_kind:['manual','power_connected','pause','interrupted','error','unknown'],
  quality:['partial','wide_span_end_unconfirmed']
};
export const uuidPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export function validateReport(r) {
  const fail = message => {throw Object.assign(new Error(message), {status:422});};
  if (!r || Array.isArray(r) || typeof r !== 'object') fail('Expected object');
  for (const key of Object.keys(r)) if (!fields.has(key)) fail('Unknown field');
  for (const key of fields) if (!Object.hasOwn(r,key)) fail('Missing field');
  if (r.schema_version !== 1 || r.consent_version !== '1') fail('Unsupported version/consent');
  if (!uuidPattern.test(r.report_id)) fail('Invalid report ID');
  if (typeof r.app_version !== 'string' || !/^\d{1,3}\.\d{1,3}\.\d{1,3}$/.test(r.app_version)) fail('Invalid app version');
  if (typeof r.model !== 'string' || !/^(MacBookPro|MacBookAir|MacBook|Mac)\d{1,3},\d{1,3}$/.test(r.model)) fail('Invalid model');
  if (typeof r.os_version !== 'string' || !/^(unknown|\d{1,3}\.\d{1,3}(\.\d{1,3})?)$/.test(r.os_version)) fail('Invalid OS');
  for (const [field, allowed] of Object.entries(choices)) if (!allowed.includes(r[field])) fail(`Invalid ${field}`);
  function range(name,min,max,nullable=false,integer=false) {
    const v = r[name]; if (v === null && nullable) return;
    if (typeof v !== 'number' || !Number.isFinite(v) || v < min || v > max || (integer && !Number.isInteger(v))) fail(`Invalid ${name}`);
  }
  range('workers',1,1024,true,true); range('interval_s',1,300,false,true);
  range('duration_s',0,1209600,false,true); range('sample_count',1,200000,false,true);
  range('start_pct',0,100,true); range('end_pct',0,100,true);
  range('capacity_health_pct',1,120,true); range('cycles',0,100000,true,true); range('cycle_limit',1,5000,true,true);
  if ((r.capacity_health_pct===null) !== (r.health_source==='unavailable')) fail('Inconsistent health source');
  if (r.quality==='wide_span_end_unconfirmed' && (r.start_pct===null || r.end_pct===null || r.start_pct-r.end_pct<80 || r.duration_s<600)) fail('Inconsistent quality');
  if (!Array.isArray(r.series) || r.series.length<1 || r.series.length>2048 || r.series.length>r.sample_count) fail('Invalid series length');
  let previous = -1;
  const bounds = [[0,r.duration_s],[0,100],[0,100000],[-200000,200000],[0,100],[-20000,20000]];
  for (const row of r.series) {
    if (!Array.isArray(row) || row.length!==6) fail('Invalid series row');
    row.forEach((v,i)=>{
      if (v===null && i>0) return;
      if (typeof v!=='number' || !Number.isFinite(v) || v<bounds[i][0] || v>bounds[i][1]) fail('Invalid series value');
    });
    if (!Number.isInteger(row[0]) || row[0]<previous) fail('Nonmonotonic time');
    previous=row[0];
  }
  return r;
}
