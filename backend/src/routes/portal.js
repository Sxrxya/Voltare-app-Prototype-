const router = require('express').Router();
const { z } = require('zod');
const { requireFirebaseAuth,requireAdmin,requireBrowserOrigin,getFirebaseAdmin } = require('../middleware/auth');
const {config} = require('../config/env');
const {resolveCandidate,getCandidateReport,getCandidateApplications,candidateField,appField} = require('../services/recruitment');
const {findAccountByFirebaseUid} = require('../services/teableClient');
const {scorecard,reviewDate} = require('../services/scorecard');
const {workflowError} = require('../services/operationGuard');
const admin = [requireFirebaseAuth,requireAdmin,requireBrowserOrigin];
const db = ()=>getFirebaseAdmin().firestore();
const uid = z.string().regex(/^[a-zA-Z0-9_-]{1,128}$/);
const run = fn=>async(req,res,next)=>{
  try {
    res.set('Cache-Control','private, no-store');
    res.json(await fn(req));
  } catch(e) {
    if(e instanceof z.ZodError) return res.sendStatus(400);
    next(e);
  }
};
const deny=()=>{throw workflowError(403,'DENIED','Access unavailable.');};
router.get('/blogs',requireFirebaseAuth,run(async()=>{
  const posts=await db().collection('careerBlogs').orderBy('createdAt','desc').limit(50).get();
  return {items:posts.docs.map(doc=>({id:doc.id,...doc.data()}))};
}));
router.post('/admin/blogs',...admin,run(async req=>{
  const post=z.object({title:z.string().trim().min(1).max(140),body:z.string().trim().min(1).max(12000)}).parse(req.body);
  const doc=await db().collection('careerBlogs').add({...post,createdAt:new Date().toISOString()});
  return {id:doc.id};
}));
router.delete('/admin/blogs/:id',...admin,run(async req=>{
  await db().collection('careerBlogs').doc(uid.parse(req.params.id)).delete();
  return {removed:true};
}));
router.post('/vci/review',requireFirebaseAuth,run(async req=>{
  if(req.user.role!=='candidate') deny();
  const account=await findAccountByFirebaseUid(req.user.uid);
  if(!account?.fields.has_completed_vci) deny();
  const report=await getCandidateReport(await resolveCandidate(req.user));
  if(!report) deny();
  const ref=db().collection('vciReleases').doc(req.user.uid);
  await require('../services/scorecard').releaseFor(db(),req.user.uid,report);
  return db().runTransaction(async tx=>{
    const release=(await tx.get(ref)).data();
    const now=new Date().toISOString();
    if(release?.reportId!==report.id || now<reviewDate(release.vciReleasedAt)) deny();
    if(!release.requestedAt) tx.update(ref,{requestedAt:now});
    return {requested:true};
  });
}));
router.get('/admin/reviews',...admin,run(async()=>{
  const rows=await db().collection('vciReleases').orderBy('requestedAt','asc').get();
  return {items:rows.docs.map(doc=>({uid:doc.id,...doc.data()}))};
}));
router.post('/admin/reviews/:uid/complete',...admin,run(async req=>{
  const ref=db().collection('vciReleases').doc(uid.parse(req.params.uid));
  await db().runTransaction(async tx=>{
    const old=(await tx.get(ref)).data();
    if(!old?.requestedAt || old.requestedAt!==req.body.requestedAt) deny();
    tx.create(ref.collection('history').doc(),{...old,reviewer:req.user.uid});
    tx.set(ref,{reportId:old.reportId,vciReleasedAt:new Date().toISOString()});
  });
  return {completed:true};
}));
async function verifiedStudent(id){
  const user=await getFirebaseAdmin().auth().getUser(id);
  const profile=(await db().collection(config.profileCollection).doc(id).get()).data();
  if(!user.emailVerified || user.disabled || profile?.role!=='candidate') deny();
  const candidate=await resolveCandidate({uid:id,email:user.email,emailVerified:true});
  if(!candidate) throw workflowError(409,'UNLINKED','No verified Teable candidate found.');
  return candidate;
}
router.put('/admin/students/:uid/college',...admin,run(async req=>{
  const id=uid.parse(req.params.uid);
  const ref=db().collection(config.profileCollection).doc(id);
  if((await ref.get()).data()?.role!=='candidate')deny();
  if(req.body.collegeId===null){
    const from=(await db().collection(config.profileCollection).doc(uid.parse(req.body.from)).get()).data();
    if(from?.role!=='college'||!from.institutionId||from.institutionId!==(await ref.get()).data()?.institutionId)deny();
    await ref.update({institutionId:null});return {removed:true};
  }
  const collegeId=uid.parse(req.body.collegeId);
  const college=(await db().collection(config.profileCollection).doc(collegeId).get()).data();
  if(college?.role!=='college'||college.collegeApprovalStatus!=='approved'||!college.institutionId) deny();
  await ref.update({institutionId:college.institutionId,assignedBy:req.user.uid});
  return {assigned:true};
}));
async function roster(collegeId){
  const profiles=db().collection(config.profileCollection);
  const college=(await profiles.doc(collegeId).get()).data();
  if(college?.role!=='college'||college.collegeApprovalStatus!=='approved'||!college.institutionId)deny();
  const rows=await profiles.where ('institutionId','==',college.institutionId).get();
  const students=[], totals={};
  for(let i=0;i<rows.docs.length;i+=4){
    await Promise.all(rows.docs.slice(i,i+4).map(async doc=>{
      if(doc.data().role!=='candidate')return;
      if(!doc.data().candidateUniqueId){
        students.push({name:doc.data().fullName,statuses:[],applications:0});
        return;
      }
      const c=await verifiedStudent(doc.id);
      if(c.id!==doc.data().candidateRecord||c.fields[candidateField.uniqueId]!==doc.data().candidateUniqueId)deny();
      const apps=await getCandidateApplications(c);
      const statuses=new Set(apps.map(({fields:f})=>{
        const result=f[appField.round2]||f[appField.round1]||f[appField.decision];
        if(result==='Rejected') return 'Rejected';
        if(result==='Placed') return 'Placed';
        if(['Selected','Shortlisted'].includes(result)||['Round 1','Round 2'].includes(f[appField.stage])) return 'Shortlisted';
        return 'Submitted';
      }));
      if(apps.length){
        const placements=await db().getAll(...apps.map(a=>db().collection('confirmedPlacements').doc(a.id)));
        if(placements.some(p=>p.data()?.candidate===c.id))statuses.add('Placed');
      }
      students.push({name:c.fields[candidateField.name],statuses:[...statuses],applications:apps.length});
      const account=await findAccountByFirebaseUid(doc.id);
      if(account?.fields.has_completed_vci!==true)return;
      const report=await getCandidateReport(c);
      if(!report)return;
      const {scores,aggregate}=scorecard(report.fields);
      if(aggregate!=null)scores.Aggregate=aggregate;
      for(const [key,value] of Object.entries(scores)){
        const item=totals[key]??={sum:0,count:0};
        item.sum+=value;
        item.count++;
      }
    }));
  }
  const averages=Object.entries(totals).map(([skill,t])=>({skill,count:t.count,mean:+(t.sum/t.count).toFixed(2)})).sort((a,b)=>a.mean-b.mean);
  return {students,averages};
}
router.get('/admin/colleges/:uid/students',...admin,run(req=>roster(uid.parse(req.params.uid))));
router.get(['/college/dashboard','/college/students'],requireFirebaseAuth,run(async req=>{
  if(req.user.role!=='college'||!req.user.emailVerified||req.user.collegeApprovalStatus!=='approved'||!req.user.institutionId) deny();
  return roster(req.user.uid);
}));
router.get('/candidate-id',requireFirebaseAuth,run(async req=>{
 if(req.user.role!=='candidate')deny();
 const profile=(await db().collection(config.profileCollection).doc(req.user.uid).get()).data();
 return {id:profile?.candidateUniqueId||null};
}));
router.put('/admin/identity/:uid',...admin,run(async req=>{
 const id=uid.parse(req.params.uid);
 const part=z.string().trim().min(1).max(60).regex(/^[A-Za-z0-9 ._&+()]+$/);
 const inputs=z.object({year:z.string().regex(/^20[0-9]{2}$/),type:part,cycle:z.enum(['B1','B2','']),degree:part,specialization:part.or(z.literal('')),roll:z.string().trim().min(4).max(80).regex(/[A-Za-z0-9]{4}$/)}).parse(req.body);
 const owner=await getFirebaseAdmin().auth().getUser(id);
 if(owner.disabled||!owner.emailVerified)deny();
 const c=await require('../services/identity').assignIdentity({uid:id,email:owner.email,emailVerified:true},inputs);
 return {candidateId:c.fields[candidateField.uniqueId]};
}));
router.put('/admin/release-date/:uid',...admin,run(async req=>{
 const id=uid.parse(req.params.uid);
 const date=z.string().datetime().parse(req.body.date);
 if(Date.parse(date)>Date.now())deny();
 const report=await getCandidateReport(await verifiedStudent(id));
 if(!report||!(await findAccountByFirebaseUid(id))?.fields.has_completed_vci)deny();
 await db().collection('vciReleases').doc(id).create({reportId:report.id,vciReleasedAt:date,backfilledBy:req.user.uid});
 return {saved:true};
}));
router.put('/admin/placements/:id',...admin,run(async req=>{
 const id=uid.parse(req.params.id);
 const ref=db().collection('confirmedPlacements').doc(id);
 if(req.body.confirmed===false){await ref.delete();return {confirmed:false};}
 if(req.body.confirmed!==true)deny();
 const {table,fieldIds,linkIds}=require('../services/recruitment');
 const row=await require('../services/teable/teableService').getRecord(table.applications,id,fieldIds);
 const [candidate]=linkIds(row.fields[appField.candidate]);
 if(!candidate||row.fields[appField.round2]!=='Selected')deny();
 await ref.set({candidate,by:req.user.uid,at:new Date().toISOString()});
 return {confirmed:true};
}));
module.exports=router;
