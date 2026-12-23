const behavior = ['Professionalism','Communication','Reasoning','Aptitude','Leadership'];
const profile = ['Skills','Academic','Projects','Experience','Role Fit'];
const round = n => Math.round((n + Number.EPSILON)*100)/100;
function scorecard(row) {
  const scores = {};
  for (const key of [...behavior,...profile]) {
    const n = row[key];
    if (Number.isFinite(n) && n >= 0 && n <= 10) scores[key] = n;
  }
  const sum = keys => keys.every(k => k in scores) ? round(keys.reduce((n,k)=>n+scores[k],0)) : null;
  const core = sum(behavior);
  const technical = sum(profile);
  const raw = row['Assessment Score (Max 40)'];
  const test = Number.isFinite(raw) && raw >= 0 && raw <= 40 ? round(raw*1.25) : null;
  const matrix=core==null||technical==null?null:round(core+technical);
  const assessment=test==null?null:raw;
  const calculated=matrix==null||assessment==null?null:round(assessment+matrix*0.6);
  const final = calculated ?? row['Final Score'];
  return {scores,core,test,matrix,assessment,weightedMatrix:matrix==null?null:round(matrix*.6),calculated:calculated!=null,aggregate: core == null || test == null ? null : round(core+test),
    composite:technical == null ? null : round(technical*2),
    final:Number.isFinite(final) && final>=0 && final<=100 ? final : null};
}
function reviewDate(date) {
  const d = new Date(date);
  const day = d.getUTCDate();
  d.setUTCMonth(d.getUTCMonth()+3,1);
  const end = new Date(Date.UTC(d.getUTCFullYear(),d.getUTCMonth()+1,0)).getUTCDate();
  d.setUTCDate(Math.min(day,end));
  return d.toISOString();
}
async function releaseFor(db,uid,report){
 const ref=db.collection('vciReleases').doc(uid);
 const current=(await ref.get()).data();
 if(current?.reportId===report.id)return current;
 if(current)return null;
 const raw=report.fields['Evaluation Date']||report.createdTime;
 if(!raw||!Number.isFinite(Date.parse(raw)))return null;
 const fallback={reportId:report.id,vciReleasedAt:new Date(raw).toISOString()};
 try{await ref.create(fallback);return fallback;}catch(e){
 if(e.code!==6)throw e;
 const saved=(await ref.get()).data();
 return saved?.reportId===report.id?saved:null;
 }
}
module.exports = {releaseFor,scorecard,reviewDate,behavior,profile};
