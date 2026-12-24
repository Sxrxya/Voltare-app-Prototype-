const router = require('express').Router();
const { z } = require('zod');
const { requireFirebaseAuth,requireAdmin,requireBrowserOrigin,getFirebaseAdmin } = require('../middleware/auth');
const {config} = require('../config/env');
const {resolveCandidate,getCandidateReport,getCandidateApplications,candidateField,appField} = require('../services/recruitment');
const {findAccountByFirebaseUid} = require('../services/teableClient');
const {scorecard} = require('../services/scorecard');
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
const blogs=require('../services/blogs');
router.get('/blogs',requireFirebaseAuth,run(()=>blogs.list()));
router.post('/admin/blogs',...admin,run(async req=>{
  const post=z.object({title:z.string().trim().min(1).max(140),body:z.string().trim().min(1).max(12000)}).parse(req.body);
  return blogs.publish(post,req.user);
}));
router.delete('/admin/blogs/:id',...admin,run(async req=>{
  return blogs.remove(uid.parse(req.params.id),req.user);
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
  await verifiedStudent(id);
  await db().runTransaction(async tx=>{
    const p=(await tx.get(ref)).data();
    const live=(await tx.get(db().collection(config.profileCollection).doc(collegeId))).data();
    if(!approvedCollege(live)||live.institutionId!==college.institutionId||p?.role!=='candidate'||p.identityReview||
      (p.institutionId&&p.institutionId!==college.institutionId))deny();
    tx.update(ref,{institutionId:college.institutionId,assignedBy:req.user.uid});
  });
  return {assigned:true};
}));
const {documentKey}=require('../services/operationGuard');
const {publishNotification}=require('../services/recruitmentNotifications');
const suggestions=()=>db().collection('collegeRosterSuggestions');
const approvedCollege=p=>p?.role==='college'&&p.collegeApprovalStatus==='approved'&&p.institutionId&&p.status!=='inactive';

router.post('/college/roster',requireFirebaseAuth,run(async req=>{
  if(req.user.role!=='college'||!req.user.emailVerified)deny();
  const {emails}=z.object({emails:z.array(z.string().trim().email().max(254).toLowerCase()).min(1).max(200)}).parse(req.body);
  const college=(await db().collection(config.profileCollection).doc(req.user.uid).get()).data();
  if(!approvedCollege(college))deny();
  const unique=[...new Set(emails)];
  const refs=unique.map(email=>suggestions().doc(documentKey(college.institutionId,email)));
  await db().runTransaction(async tx=>{
    const prior=await tx.getAll(...refs);
    prior.forEach((doc,index)=>{
      if(doc.exists&&doc.data().status!=='Rejected')return;
      tx.set(refs[index],{email:unique[index],collegeId:req.user.uid,institutionId:college.institutionId,
        college:college.collegeName||college.institutionName||'',status:'Pending',submittedAt:new Date().toISOString()});
    });
  });
  return {received:unique.length};
}));
router.get('/admin/roster',...admin,run(async()=>{
  const pending=await suggestions().where('status','in',['Pending','Invited']).limit(250).get();
  return {items:pending.docs.map(d=>({id:d.id,...d.data()}))};
}));
router.put('/admin/roster/:id',...admin,run(async req=>{
  const ref=suggestions().doc(uid.parse(req.params.id));
  const approve=z.boolean().parse(req.body.approve);
  const row=(await ref.get()).data();
  if(!row)deny();
  const owner=approve?await getFirebaseAdmin().auth().getUserByEmail(row.email).catch(e=>{
    if(e.code==='auth/user-not-found')return null;
    throw e;
  }):null;
  const profiles=db().collection(config.profileCollection);
  const status=!approve?'Rejected':owner?.emailVerified?'Approved':'Invited';
  await db().runTransaction(async tx=>{
    const previous=(await tx.get(ref)).data();
    const college=(await tx.get(profiles.doc(row.collegeId))).data();
    if(!approvedCollege(college)||college.institutionId!==row.institutionId||
       !['Pending','Invited'].includes(previous?.status)||previous.email!==row.email||previous.submittedAt!==row.submittedAt)deny();
    if(status==='Approved'){
      const profile=profiles.doc(owner.uid);
      const p=(await tx.get(profile)).data();
      if(owner.disabled||p?.role!=='candidate'||p.status==='inactive'||!p.candidateUniqueId||p.identityReview||
         (p.institutionId&&p.institutionId!==row.institutionId))deny();
      tx.update(profile,{institutionId:college.institutionId,assignedBy:req.user.uid});
    }
    tx.update(ref,{status,reviewedBy:req.user.uid,reviewedAt:new Date().toISOString()});
  });
  if(status==='Approved')await publishNotification({uid:owner.uid,eventId:ref.id,title:'College membership approved',body:'Your placement office can now track your applications.',type:'COLLEGE_MEMBERSHIP'});
  return {status};
}));
router.put('/admin/colleges/:id/officers',...admin,run(async req=>{
  const profiles=db().collection(config.profileCollection);
  const primary=profiles.doc(uid.parse(req.params.id)), officer=profiles.doc(uid.parse(req.body.officer));
  const auth=await getFirebaseAdmin().auth().getUser(officer.id);
  if(!auth.emailVerified||auth.disabled||primary.id===officer.id)deny();
  await db().runTransaction(async tx=>{
    const college=(await tx.get(primary)).data();
    const p=(await tx.get(officer)).data();
    if(!approvedCollege(college)||p?.role!=='college'||p.collegeApprovalStatus!=='pending'||p.institutionId)deny();
    tx.update(officer,{institutionId:college.institutionId,collegeApprovalStatus:'approved',assignedBy:req.user.uid,
      collegeName:college.collegeName||college.institutionName||''});
  });
  return {approved:true};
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
      const student={name:doc.data().fullName,id:doc.data().candidateUniqueId,statuses:[],applications:0};
      students.push(student);
      if(doc.data().identityReview||doc.data().status==='inactive'){student.unavailable=true;return;}
      try{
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
      Object.assign(student,{name:c.fields[candidateField.name],statuses:[...statuses],applications:apps.length});
      const account=await findAccountByFirebaseUid(doc.id);
      if(account?.fields.has_completed_vci!==true)return;
      const release=(await db().collection('vciReleases').doc(doc.id).get()).data();
      const report=await getCandidateReport(c,'name',release?.reportId);
      if(!report)return;
      const {scores,aggregate}=scorecard(report.fields);
      if(aggregate!=null)scores.Aggregate=aggregate;
      for(const [key,value] of Object.entries(scores)){
        const item=totals[key]??={sum:0,count:0};
        item.sum+=value;
        item.count++;
      }
      }catch{student.unavailable=true;}
    }));
  }
  const averages=Object.entries(totals).map(([skill,t])=>({skill,count:t.count,mean:+(t.sum/t.count).toFixed(2)})).sort((a,b)=>a.mean-b.mean);
  const submissions=await suggestions().where('institutionId','==',college.institutionId).get();
  const invites=submissions.docs.map(d=>d.data()).filter(r=>['Pending','Invited'].includes(r.status)).map(({email,status})=>({email,status}));
  return {students:students.sort((a,b)=>String(a.name).localeCompare(String(b.name))),averages,invites};
}
router.get('/admin/colleges/:uid/students',...admin,run(req=>roster(uid.parse(req.params.uid))));
router.get(['/college/dashboard','/college/students'],requireFirebaseAuth,run(async req=>{
  if(req.user.role!=='college'||!req.user.emailVerified||req.user.collegeApprovalStatus!=='approved'||!req.user.institutionId) deny();
  return roster(req.user.uid);
}));
router.get('/candidate-id',requireFirebaseAuth,run(async req=>{
 if(req.user.role!=='candidate')deny();
 const profile=(await db().collection(config.profileCollection).doc(req.user.uid).get()).data();
 return {id:profile?.candidateUniqueId||null,review:!!profile?.identityReview};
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
 if(typeof req.body.confirmed!=='boolean')deny();
 const {table,fieldIds,linkIds}=require('../services/recruitment');
 const row=await require('../services/teable/teableService').getRecord(table.applications,id,fieldIds);
 await require('../services/recruitment').validateLinks(row);
 if(!req.body.confirmed){await ref.delete();return {confirmed:false};}
 const [candidate]=linkIds(row.fields[appField.candidate]);
 if(!candidate||row.fields[appField.round2]!=='Selected')deny();
 await ref.set({candidate,by:req.user.uid,at:new Date().toISOString()});
 return {confirmed:true};
}));
router.post('/identity/corrections',requireFirebaseAuth,run(async req=>{
  if(req.user.role!=='candidate'||!req.user.emailVerified) deny();
  const details=z.string().trim().min(5).max(500).parse(req.body.details);
  await db().collection('identityReviews').doc(req.user.uid).set({
    email:req.user.email,details,requestedAt:new Date().toISOString()
  },{merge:true});
  return {requested:true};
}));
router.get('/admin/identity-reviews',...admin,run(async()=>{
  const docs=await db().collection('identityReviews').limit(250).get();
  return {items:docs.docs.map(doc=>({uid:doc.id,...doc.data()}))};
}));
module.exports=router;
