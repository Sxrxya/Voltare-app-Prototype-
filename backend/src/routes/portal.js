const router = require('express').Router();
const { z } = require('zod');
const { requireFirebaseAuth,requireAdmin,requireApprovedCollege,requireBrowserOrigin,getFirebaseAdmin } = require('../middleware/auth');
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
router.get('/blogs',requireFirebaseAuth,run(req=>blogs.list({refresh:req.query.refresh==='true'})));
router.post('/admin/blogs',...admin,run(async req=>{
  const post=z.object({title:z.string().trim().min(1).max(140),body:z.string().trim().min(1).max(12000)}).parse(req.body);
  const saved=await blogs.publish(post,req.user);
  await log(req,'article_published',String(saved?.id||'article'),post.title);
  return saved;
}));
router.delete('/admin/blogs/:id',...admin,run(async req=>{
  const id=uid.parse(req.params.id);
  const removed=await blogs.remove(id,req.user);
  await log(req,'article_removed',id);
  return removed;
}));
async function verifiedStudent(id){
  const user=await getFirebaseAdmin().auth().getUser(id);
  const profile=(await db().collection(config.profileCollection).doc(id).get()).data();
  if(!user.emailVerified || user.disabled || profile?.role!=='candidate') deny();
  const candidate=await resolveCandidate({uid:id,email:user.email,emailVerified:true});
  if(!candidate) throw workflowError(409,'UNLINKED','No verified Teable candidate found.');
  return {...candidate,previousIds:profile.candidateIdHistory||[]};
}
router.put('/admin/students/:uid/college',...admin,run(async req=>{
  const id=uid.parse(req.params.uid);
  const ref=db().collection(config.profileCollection).doc(id);
  if((await ref.get()).data()?.role!=='candidate')deny();
  if(req.body.collegeId===null){
    const from=(await db().collection(config.profileCollection).doc(uid.parse(req.body.from)).get()).data();
    if(from?.role!=='college'||!from.institutionId||from.institutionId!==(await ref.get()).data()?.institutionId)deny();
    await ref.update({institutionId:null});
    await log(req,'student_removed_from_college',id,(await ref.get()).data()?.fullName,'',
      {changes:[{label:'College',from:from.collegeName||from.institutionName||'',to:''}]});
    return {removed:true};
  }
  const collegeId=uid.parse(req.body.collegeId);
  const college=(await db().collection(config.profileCollection).doc(collegeId).get()).data();
  if(college?.role!=='college'||college.collegeApprovalStatus!=='approved'||!college.institutionId) deny();
  await verifiedStudent(id);
  let student='';
  await db().runTransaction(async tx=>{
    const p=(await tx.get(ref)).data();
    student=p?.fullName||'';
    const live=(await tx.get(db().collection(config.profileCollection).doc(collegeId))).data();
    if(!approvedCollege(live)||live.institutionId!==college.institutionId||p?.role!=='candidate'||p.identityReview||
      (p.institutionId&&p.institutionId!==college.institutionId))deny();
    tx.update(ref,{institutionId:college.institutionId,assignedBy:req.user.uid});
  });
  await log(req,'student_assigned_to_college',id,student,'',{changes:[{label:'College',from:'',to:college.collegeName||college.institutionName||''}]});
  return {assigned:true};
}));
const {documentKey}=require('../services/operationGuard');
const {publishNotification,notifyCollege}=require('../services/recruitmentNotifications');
const {writeActivity}=require('../services/adminStore');
const {collegeStatus}=require('../services/collegeStatus');
const {logFailure}=require('../services/requestErrors');
const log=(req,action,targetId,targetName='',reason='',details={})=>writeActivity(getFirebaseAdmin(),{adminUserId:req.user.uid,
  actorName:req.user.fullName||req.user.email,actorEmail:req.user.email,actorRole:req.user.adminLevel,action,targetId,targetName,reason,...details,result:'success'});
const suggestions=()=>db().collection('collegeRosterSuggestions');
const approvedCollege=p=>p?.role==='college'&&p.collegeApprovalStatus==='approved'&&p.institutionId&&p.status!=='inactive';

router.post('/college/roster',requireFirebaseAuth,requireApprovedCollege,run(async req=>{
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
  await log(req,'roster_'+status.toLowerCase(),ref.id,row.email,'',{previousStatus:row.status,newStatus:status,
    facts:{College:row.college,'Student email':row.email}});
  if(status==='Approved')await publishNotification({uid:owner.uid,eventId:ref.id,title:'College membership approved',body:'Your placement office can now track your applications.',type:'COLLEGE_MEMBERSHIP'});
  return {status};
}));
// Everyone with access to a college. Suspending one officer leaves the others active.
router.get('/admin/colleges/:id/officers',...admin,run(async req=>{
  const profiles=db().collection(config.profileCollection);
  const college=(await profiles.doc(uid.parse(req.params.id)).get()).data();
  if(college?.role!=='college')deny();
  if(!college.institutionId)return {items:[]};
  const members=(await profiles.where('institutionId','==',college.institutionId).get()).docs.filter(d=>d.data().role==='college');
  return {items:members.map(d=>{const p=d.data();return {id:d.id,fullName:p.fullName||'',email:p.email||'',
    designation:p.representativeDesignation||'',status:collegeStatus(p),primary:!p.officerOf};})};
}));
router.put('/admin/colleges/:id/officers',...admin,run(async req=>{
  const profiles=db().collection(config.profileCollection);
  const primary=profiles.doc(uid.parse(req.params.id)), officer=profiles.doc(uid.parse(req.body.officer));
  const auth=await getFirebaseAdmin().auth().getUser(officer.id);
  if(!auth.emailVerified||auth.disabled||primary.id===officer.id)deny();
  let name='',person='';
  await db().runTransaction(async tx=>{
    const college=(await tx.get(primary)).data();
    const p=(await tx.get(officer)).data();
    // Registration gives every college a provisional institutionId. A pending
    // account cannot submit rosters or hold students, so it is safe to replace.
    if(!approvedCollege(college)||p?.role!=='college'||collegeStatus(p,auth.emailVerified)!=='pending')deny();
    name=college.collegeName||college.institutionName||'';
    person=p.fullName||auth.email;
    tx.update(officer,{institutionId:college.institutionId,provisionalInstitutionId:p.institutionId||null,
      collegeApprovalStatus:'approved',collegeApprovalReason:'',collegeRejectionReason:'',assignedBy:req.user.uid,officerOf:primary.id,
      collegeReviewedBy:req.user.uid,collegeReviewedAt:new Date(),collegeName:name,institutionName:name});
  });
  const eventId=await log(req,'college_officer_approved',officer.id,person,'',{facts:{College:name}});
  await notifyCollege({uid:officer.id,status:'approved',eventId}).catch(e=>logFailure(e,req,'COLLEGE_NOTIFICATION'));
  return {approved:true};
}));
// Batched roster: a fixed number of Teable requests per 20 students instead of
// ~5 + one per application for every student. Authorization checks match the
// per-student path (verified, enabled, bound record, exclusive owner, unique report).
const rosterStatus=f=>{
  const result=f[appField.round2]||f[appField.round1]||f[appField.decision];
  if(result==='Rejected') return 'Rejected';
  if(result==='Placed') return 'Placed';
  if(['Selected','Shortlisted'].includes(result)||['Round 1','Round 2'].includes(f[appField.stage])) return 'Shortlisted';
  return 'Submitted';
};
async function getAllDocs(refs){
  const out=[];
  for(let i=0;i<refs.length;i+=100) if(refs.slice(i,i+100).length) out.push(...await db().getAll(...refs.slice(i,i+100)));
  return out;
}
async function roster(collegeId,{forAdmin=false}={}){
  const {queryAnyOf}=require('../services/teable/teableService');
  const {table,linkIds,normalizeEmail,canonicalCandidate,sameOwner}=require('../services/recruitment');
  const profiles=db().collection(config.profileCollection);
  const college=(await profiles.doc(collegeId).get()).data();
  if(college?.role!=='college'||college.collegeApprovalStatus!=='approved'||!college.institutionId)deny();
  const docs=(await profiles.where('institutionId','==',college.institutionId).get()).docs.filter(d=>d.data().role==='candidate');
  const students=new Map(docs.map(d=>{const p=d.data();
    return [d.id,{name:p.fullName,...(p.candidateUniqueId?{id:p.candidateUniqueId}:{}),statuses:[],applications:0}];}));
  const auth=new Map();
  for(let i=0;i<docs.length;i+=100){
    const {users}=await getFirebaseAdmin().auth().getUsers(docs.slice(i,i+100).map(d=>({uid:d.id})));
    users.forEach(u=>auth.set(u.uid,u));
  }
  const eligible=docs.filter(d=>{const p=d.data(),u=auth.get(d.id);
    if(!p.candidateUniqueId)return false;
    const ok=u&&u.emailVerified&&!u.disabled&&normalizeEmail(u.email)&&p.candidateRecord&&!p.identityReview&&p.status!=='inactive';
    if(!ok)students.get(d.id).unavailable=true;
    return ok;});
  const emailOf=id=>normalizeEmail(auth.get(id).email);
  const [candidateRows,appRows,accounts]=await Promise.all([
    queryAnyOf(table.candidates,candidateField.email,eligible.map(d=>emailOf(d.id)),{operator:'contains',fieldKeyType:'id'}),
    queryAnyOf(table.applications,'fldw3QYV88RTG7Ddl3k',eligible.map(d=>emailOf(d.id)),{operator:'contains',fieldKeyType:'id'}),
    queryAnyOf(config.teableTableAppAccounts,'fldX7y32q8dr4HPAAfo',eligible.map(d=>d.id)),
  ]);
  const group=(rows,field)=>{const m=new Map();for(const r of rows){const e=normalizeEmail(r.fields[field]);if(e)m.set(e,[...(m.get(e)||[]),r]);}return m;};
  const candidatesByEmail=group(candidateRows,candidateField.email), appsByEmail=group(appRows,'fldw3QYV88RTG7Ddl3k');
  const released=new Set(accounts.filter(a=>a.fields.has_completed_vci===true&&a.fields.firebase_uid).map(a=>a.fields.firebase_uid));
  const owners=new Map((await getAllDocs(candidateRows.map(r=>db().collection('voltareCandidateOwners').doc(r.id)))).map(d=>[d.id,d.data()?.uid]));
  const resolved=[];
  for(const d of eligible){
    const p=d.data(),student=students.get(d.id);
    try{
      const c=canonicalCandidate(candidatesByEmail.get(emailOf(d.id))||[],emailOf(d.id),p.candidateRecord);
      if(!c||c.fields[candidateField.uniqueId]!==p.candidateUniqueId)deny();
      const records=[c,...c.aliases];
      if(records.some(r=>owners.get(r.id)&&owners.get(r.id)!==d.id))deny();
      const ids=new Set(records.map(r=>r.id));
      const apps=(appsByEmail.get(emailOf(d.id))||[]).filter(a=>linkIds(a.fields[appField.candidate]).some(id=>ids.has(id)));
      Object.assign(student,{name:c.fields[candidateField.name],statuses:[...new Set(apps.map(a=>rosterStatus(a.fields)))],applications:apps.length});
      resolved.push({uid:d.id,candidate:c,apps});
    }catch{student.unavailable=true;}
  }
  const allApps=resolved.flatMap(r=>r.apps);
  const placed=new Map((await getAllDocs(allApps.map(a=>db().collection('confirmedPlacements').doc(a.id)))).map(x=>[x.id,x.data()?.candidate]));
  for(const r of resolved) if(r.apps.some(a=>placed.get(a.id)===r.candidate.id)){
    const s=students.get(r.uid); if(!s.statuses.includes('Placed'))s.statuses.push('Placed');
  }
  // Aggregate VCI only for released, uniquely matched reports owned by one email.
  const withVci=resolved.filter(r=>released.has(r.uid));
  const vciIds=withVci.map(r=>r.candidate.fields[candidateField.uniqueId]);
  const [reports,sharers,releases]=await Promise.all([
    queryAnyOf(table.vci,'fldUhMjn5z6Qv7M1sLW',vciIds),
    queryAnyOf(table.candidates,candidateField.uniqueId,vciIds,{fieldKeyType:'id'}),
    getAllDocs(withVci.map(r=>db().collection('vciReleases').doc(r.uid))),
  ]);
  const releaseOf=new Map(releases.map(x=>[x.id,x.data()]));
  const totals={};
  for(const r of withVci){
    const id=r.candidate.fields[candidateField.uniqueId];
    if(!sameOwner(sharers.filter(c=>c.fields[candidateField.uniqueId]===id),r.candidate))continue;
    const mine=reports.filter(x=>String(x.fields['Unique ID']||'').trim()===id);
    const reportId=releaseOf.get(r.uid)?.reportId;
    const report=reportId?mine.find(x=>x.id===reportId):(mine.length===1?mine[0]:null);
    if(!report)continue;
    const {scores,aggregate}=scorecard(report.fields);
    if(aggregate!=null)scores.Aggregate=aggregate;
    for(const [key,value] of Object.entries(scores)){
      const item=totals[key]??={sum:0,count:0};
      item.sum+=value;
      item.count++;
    }
  }
  const averages=Object.entries(totals).map(([skill,t])=>({skill,count:t.count,mean:+(t.sum/t.count).toFixed(2)})).sort((a,b)=>a.mean-b.mean);
  const submissions=await suggestions().where('institutionId','==',college.institutionId).get();
  const invites=submissions.docs.map(d=>d.data()).filter(r=>['Pending','Invited'].includes(r.status)).map(({email,status})=>({email,status}));
  if(forAdmin)for(const [id,student] of students)student.uid=id;
  return {students:[...students.values()].sort((a,b)=>String(a.name).localeCompare(String(b.name))),averages,invites};
}
router.get('/admin/colleges/:uid/students',...admin,run(req=>roster(uid.parse(req.params.uid),{forAdmin:true})));
router.get(['/college/dashboard','/college/students'],requireFirebaseAuth,requireApprovedCollege,run(req=>roster(req.user.uid)));
router.get('/candidate-id',requireFirebaseAuth,run(async req=>{
 if(req.user.role!=='candidate')deny();
 const read=async()=>(await db().collection(config.profileCollection).doc(req.user.uid).get()).data();
 let profile=await read();
 if(!req.user.emailVerified)return {id:profile?.candidateUniqueId||null,review:false,state:'verify_email'};
 // Issued here too, so the ID appears as soon as the email is verified.
 if(profile&&(!profile.candidateUniqueId||profile.identityReview)){
  try{await require('../services/identity').assignIdentity(req.user);}
  catch(error){
   if(error.publicCode==='DETAILS_REQUIRED')return {id:null,review:false,state:'details_required'};
   if(error.publicCode!=='ID_REVIEW')throw error;
  }
  profile=await read();
 }
 return {id:profile?.candidateUniqueId||null,review:!!profile?.identityReview,state:profile?.identityReview?'review':'ready'};
}));
router.put('/admin/identity/:uid',...admin,run(async req=>{
 const id=uid.parse(req.params.uid);
 const part=z.string().trim().min(1).max(80).regex(/^[A-Za-z0-9 ,.:_&+()/]+$/);
 const inputs=z.object({year:z.string().regex(/^20[0-9]{2}$/),type:part,cycle:z.enum(['B1','B2','']),degree:part,department:part,roll:z.string().trim().min(4).max(80).regex(/[A-Za-z0-9]{4}$/)}).parse(req.body);
 const owner=await getFirebaseAdmin().auth().getUser(id);
 if(owner.disabled||!owner.emailVerified)deny();
 const before=(await db().collection(config.profileCollection).doc(id).get()).data()?.candidateUniqueId||'';
 const c=await require('../services/identity').assignIdentity({uid:id,email:owner.email,emailVerified:true},inputs);
 await log(req,'candidate_id_verified',id,owner.displayName||owner.email,'',{facts:{Email:owner.email},
  changes:[{label:'Candidate ID',from:before,to:c.fields[candidateField.uniqueId]}]});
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
const placed=row=>[row.fields[appField.candidate]?.title,row.fields[appField.role]?.title].flat().filter(Boolean).join(' · ');
router.put('/admin/placements/:id',...admin,run(async req=>{
 const id=uid.parse(req.params.id);
 const ref=db().collection('confirmedPlacements').doc(id);
 if(typeof req.body.confirmed!=='boolean')deny();
 const {table,fieldIds,linkIds}=require('../services/recruitment');
 const row=await require('../services/teable/teableService').getRecord(table.applications,id,fieldIds);
 await require('../services/recruitment').validateLinks(row);
 if(!req.body.confirmed){await ref.delete();await log(req,'placement_withdrawn',id,placed(row),'',{previousStatus:'Placed',newStatus:'Not confirmed'});return {confirmed:false};}
 const [candidate]=linkIds(row.fields[appField.candidate]);
 if(!candidate||row.fields[appField.round2]!=='Selected')deny();
 await ref.set({candidate,by:req.user.uid,at:new Date().toISOString()});
 await log(req,'placement_confirmed',id,placed(row),'',{previousStatus:'Not confirmed',newStatus:'Placed'});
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
  const [docs,queue]=await Promise.all([
    db().collection('identityReviews').limit(250).get(),
    db().collection('candidateSyncQueue').limit(250).get(),
  ]);
  const people=new Map((await getAllDocs([...docs.docs,...queue.docs].map(d=>db().collection(config.profileCollection).doc(d.id))))
    .map(d=>[d.id,d.data()||{}]));
  const person=id=>({name:people.get(id)?.fullName||'',candidateId:people.get(id)?.candidateUniqueId||''});
  const describe=r=>r?Object.entries(r).map(([k,v])=>k+' → '+v).join(', '):'';
  return {items:[
    ...docs.docs.map(doc=>{const d=doc.data();return {uid:doc.id,...person(doc.id),email:d.email,reason:d.reason||'CORRECTION_REQUEST',
      details:[d.details,describe(d.requested)].filter(Boolean).join('\n'),requestedAt:d.requestedAt||d.updatedAt};}),
    ...queue.docs.map(doc=>({uid:doc.id,...person(doc.id),email:people.get(doc.id)?.email||'',reason:'MASTER_SYNC_PENDING',details:'Last error: '+doc.data().error,requestedAt:doc.data().updatedAt})),
  ]};
}));
module.exports=router;
