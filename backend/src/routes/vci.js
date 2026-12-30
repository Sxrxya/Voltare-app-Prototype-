const router = require('express').Router();
const {z} = require('zod');
const {requireFirebaseAuth,requireAdmin,requireBrowserOrigin,getFirebaseAdmin} = require('../middleware/auth');
const {findAccountByFirebaseUid,updateAccount,ensureTeableAccount} = require('../services/teableClient');
const {assignIdentity} = require('../services/identity');
const {getCandidateReport,getCandidateApplications,publicResult,table,candidateField,appField,exact,linkIds,toRole,fieldIds} = require('../services/recruitment');
const {createRecords,queryRecords,getRecord} = require('../services/teable/teableService');
const {behavior,profile,scorecard,reviewDate,releaseFor} = require('../services/scorecard');
const {syncRelease,isLive,isTeable,checkTeable,listReports,STATUSES} = require('../services/vciRelease');
const {workflowError,guardedCreate,documentKey} = require('../services/operationGuard');
const {publishNotification} = require('../services/recruitmentNotifications');
const {writeActivity} = require('../services/adminStore');
const {config} = require('../config/env');
const admin = [requireFirebaseAuth,requireAdmin,requireBrowserOrigin];
const db = () => getFirebaseAdmin().firestore();
const requests = () => db().collection('vciRequests');
const releases = () => db().collection('vciReleases');
const uid = z.string().regex(/^[a-zA-Z0-9_-]{1,128}$/);
const notes = z.string().trim().max(1500).default('');
const scoreFields = [...behavior,...profile];
const input = z.object({
  scores:z.object(Object.fromEntries(scoreFields.map(name=>[name,z.number().min(0).max(10)]))).strict(),
  assessment:z.number().min(0).max(40), warnings:notes,
  feedback:z.object({remarks:notes,strengths:notes,improvements:notes}),
  requestedAt:z.string().datetime()
}).strict();
const log = (req,action,id,row,newStatus) => writeActivity(getFirebaseAdmin(),{adminUserId:req.user.uid,actorName:req.user.fullName||req.user.email,actorRole:req.user.adminLevel,
  actorEmail:req.user.email,action,targetId:id,targetName:row?.name||row?.email||row?.candidateId||'',previousStatus:visibleStatus(row?.status),newStatus,
  facts:{'Candidate ID':row?.candidateId,Email:row?.email,Assessment:row?.type,Requested:row?.requestedAt?.slice(0,10)},result:'success'});
const run = fn => async (req,res,next) => {
  try {
    res.set('Cache-Control','private, no-store');
    res.json(await fn(req));
  } catch(error) {
    if (error instanceof z.ZodError) return res.status(400).json({error:'INVALID_VCI'});
    next(error);
  }
};
// Work in progress may be incomplete; only Save and release needs every score.
const draftInput = z.object({
  scores:z.object(Object.fromEntries(scoreFields.map(name=>[name,z.number().min(0).max(10).nullish()]))).strict(),
  assessment:z.number().min(0).max(40).nullish(), warnings:notes,
  feedback:z.object({remarks:notes,strengths:notes,improvements:notes}),
  requestedAt:z.string().datetime()
}).strict();
const stale = () => workflowError(409,'VCI_CHANGED','Refresh the request and try again.');
// 'Publishing' is the short internal step between Save and Completed.
const visibleStatus = status => status==='Publishing'?'Approved':status;
const pending = status => ['Pending','Approved','Scheduled','Publishing'].includes(status);

async function context(user) {
  if (user.role!=='candidate'||!user.emailVerified) throw workflowError(403,'EMAIL_VERIFICATION_REQUIRED','Verify your email first.');
  const candidate = await assignIdentity(user);
  const {current:held,blocked} = await syncRelease(user,candidate);
  const [account,request] = await Promise.all([findAccountByFirebaseUid(user.uid),requests().doc(user.uid).get()]);
  const candidateId=candidate.fields[candidateField.uniqueId];
  const withdrawn = !!held?.withdrawnAt;
  const current = withdrawn ? undefined : held;
  const flagged = (account?.fields.has_completed_vci===true || isTeable(current)) && !withdrawn && !blocked;
  const report = flagged ? await getCandidateReport(candidate,'name',current?.reportId) : null;
  const live = report ? await releaseFor(db(),user.uid,report) : null;
  const active = request.data();
  const legacy = current?.requestedAt && !active;
  return {candidate,candidateId,report,account,live,request:active,neverReleased:!report&&!current,requested:pending(active?.status)||!!legacy,
    reviewAfter:live?.vciReleasedAt ? reviewDate(live.vciReleasedAt) : null};
}
// Page 1 and 2 context for the candidate's own report. Recruiter names and
// internal remarks are deliberately left out of candidate responses.
async function reportContext(candidate) {
  const f=candidate.fields;
  const details={name:f[candidateField.name]||'',college:f[candidateField.college]||'',
    department:f.fldlonW3XmI88nxZJlK||'',degree:f[candidateField.degree]||''};
  try {
    const [latest]=(await getCandidateApplications(candidate)).sort((a,b)=>String(b.createdTime||'').localeCompare(String(a.createdTime||'')));
    if (!latest) return details;
    const a=latest.fields;
    const rounds={screening:publicResult(a[appField.decision])||null,round1:a[appField.round1]||null,round2:a[appField.round2]||null};
    const [roleId]=linkIds(a[appField.role]);
    const role=roleId?toRole(await getRecord(table.roles,roleId,fieldIds)):null;
    return {...details,position:role?.title||'',
      rounds:{...rounds,attended:!!(rounds.round1||rounds.round2||['Round 1','Round 2'].includes(a[appField.stage]))}};
  } catch(error) {
    require('../services/requestErrors').logFailure(error,{},'VCI_CONTEXT');
    return details;
  }
}
router.get('/vci',requireFirebaseAuth,run(async req=>{
  let found;
  try { found=await context(req.user); }
  catch(error) {
    // Reports are keyed by Unique ID, so nothing can be shown until there is one.
    // Each state tells the candidate what happens next.
    const status={ID_REVIEW:'id_review',DETAILS_REQUIRED:'details_required',EMAIL_VERIFICATION_REQUIRED:'verify_email'}[error.publicCode];
    if (!status||req.user.role!=='candidate') throw error;
    return {status,requested:false,...(error.reason?{reason:error.reason}:{})};
  }
  const {candidate,report,candidateId,requested,request,reviewAfter,live,account,neverReleased} = found;
  const state={candidateId,candidateName:candidate.fields[candidateField.name]||'',requested,requestStatus:visibleStatus(request?.status),requestedAt:request?.requestedAt,reviewAfter};
  if (!report) return {...state,status:account?.fields.has_completed_vci&&!neverReleased?'unavailable':'pending'};
  const details=await reportContext(candidate);
  const [feedback,history]=await Promise.all([
    db().collection('candidateFeedback').doc(req.user.uid).get(),
    releases().doc(req.user.uid).collection('history').orderBy('vciReleasedAt','desc').limit(50).get()
  ]);
  return {...state,status:'available',report:scorecard(report.fields),releasedAt:live?.vciReleasedAt,
    reportId:report.id,details,
    feedback:feedback.data()?.reportId===report.id?feedback.data().content:null,
    history:history.docs.map(doc=>doc.data()).filter(row=>[candidateId,...candidate.previousIds].includes(row.candidateId)&&row.report&&!row.withdrawnAt)
      .map(({reportId,report,vciReleasedAt,feedback})=>({reportId,report,vciReleasedAt,feedback}))};
}));
router.post('/vci/review',requireFirebaseAuth,run(async req=>{
  const {candidate,candidateId,account,requested,live,reviewAfter,neverReleased} = await context(req.user);
  if (requested) return {requested:true};
  const now=new Date().toISOString();
  if (reviewAfter&&now<reviewAfter) throw workflowError(409,'VCI_TOO_EARLY','You can request a reassessment from '+reviewAfter.slice(0,10)+'.');
  if (account?.fields.has_completed_vci && !reviewAfter && !neverReleased) throw stale();
  const ref=requests().doc(req.user.uid);
  await db().runTransaction(async tx=>{
    const prior=(await tx.get(ref)).data();
    const held=(await tx.get(releases().doc(req.user.uid))).data();
    const release=held?.withdrawnAt?undefined:held;
    if (pending(prior?.status)) return;
    if (release?.reportId!==live?.reportId || (release && now<reviewDate(release.vciReleasedAt))) throw stale();
    if (prior) tx.set(ref.collection('history').doc(documentKey(prior.requestedAt)),prior);
    tx.set(ref,{candidateId,requestedAt:now,status:'Pending',type:live?'Reassessment':'Initial',email:req.user.email,
      name:candidate.fields[candidateField.name]||req.user.fullName||''});
  });
  return {requested:true};
}));

router.get('/admin/reviews',...admin,run(async()=>{
  const [active,legacy]=await Promise.all([
    requests().where('status','in',['Pending','Approved','Scheduled','Publishing']).limit(250).get(),
    releases().orderBy('requestedAt','asc').limit(250).get()
  ]);
  const items=new Map(active.docs.map(doc=>[doc.id,{uid:doc.id,...doc.data()}]));
  for(const doc of legacy.docs) {
    if (!doc.data().requestedAt||items.has(doc.id)||(await requests().doc(doc.id).get()).exists) continue;
    const p=(await db().collection(config.profileCollection).doc(doc.id).get()).data();
    items.set(doc.id,{uid:doc.id,candidateId:p?.candidateUniqueId,email:p?.email,
      type:'Reassessment',status:'Pending',requestedAt:doc.data().requestedAt});
  }
  // Recently closed requests stay visible, newest first, below the open queue.
  const closed=(await requests().orderBy('requestedAt','desc').limit(100).get()).docs
    .map(doc=>({uid:doc.id,...doc.data()})).filter(row=>['Completed','Rejected'].includes(row.status));
  const open=[...items.values()].sort((a,b)=>a.requestedAt.localeCompare(b.requestedAt));
  const unnamed=[...open,...closed].filter(row=>!row.name);
  if (unnamed.length) {
    const profiles=await db().getAll(...unnamed.map(row=>db().collection(config.profileCollection).doc(row.uid)));
    unnamed.forEach((row,i)=>{row.name=profiles[i].data()?.fullName||'';});
  }
  const shown=({hash,reviewer,draft,...row})=>row;
  return {items:open.map(({hash,reviewer,...row})=>row),closed:closed.map(shown),scoreFields};
}));
async function currentRequest(tx,id,requestedAt) {
  const request=(await tx.get(requests().doc(id))).data();
  if (request) {
    if (request.requestedAt!==requestedAt||!pending(request.status)) throw stale();
    return request;
  }
  const old=(await tx.get(releases().doc(id))).data();
  if (!old?.requestedAt || old.requestedAt!==requestedAt) throw stale();
  const p=(await tx.get(db().collection(config.profileCollection).doc(id))).data();
  if (!p?.candidateUniqueId) throw stale();
  return {requestedAt,candidateId:p.candidateUniqueId,email:p.email,type:'Reassessment',status:'Pending'};
}
const statusText={Approved:'Your VCI assessment request was approved.',
  Scheduled:'Your VCI assessment has been scheduled. Recruitment will contact you with the details.',
  Rejected:'Your VCI assessment request was not approved. You can send a new request from the VCI tab.'};
router.patch('/admin/reviews/:uid',...admin,run(async req=>{
  const id=uid.parse(req.params.uid);
  const {status,requestedAt}=z.object({status:z.enum(['Approved','Scheduled','Rejected']),requestedAt:z.string().datetime()}).parse(req.body);
  const row=await db().runTransaction(async tx=>{
    const row=await currentRequest(tx,id,requestedAt);
    if (row.status==='Publishing') throw stale();
    tx.set(requests().doc(id),{...row,status,reviewer:req.user.uid});
    return row;
  });
  await log(req,'vci_request_'+status.toLowerCase(),id,row,status);
  await publishNotification({uid:id,eventId:requestedAt+status,title:'VCI assessment',body:statusText[status],type:'VCI_STATUS'});
  return {status};
}));

router.put('/admin/reviews/:uid/draft',...admin,run(async req=>{
  const id=uid.parse(req.params.uid);
  const {requestedAt,...draft}=draftInput.parse(req.body);
  await db().runTransaction(async tx=>{
    const row=await currentRequest(tx,id,requestedAt);
    if (row.status==='Publishing') throw stale();
    tx.set(requests().doc(id),{...row,draft,reviewer:req.user.uid});
  });
  return {saved:true};
}));

// Verified against 2,196 live VCI rows: Report Status is 'Generated' (the
// Firestore request lifecycle uses 'Completed' separately); Overall Score is the
// sum of the ten competencies (1815/1816 rows); Final Score is assessment/40 +
// 0.6 x Overall (2188/2189). Interview Total and Screening Total are blank on
// every row and their calculation is unconfirmed, so they are never written.
function reportFields(candidateId,data) {
  const row={'Unique ID':candidateId,...data.scores,'Assessment Score (Max 40)':data.assessment,
    ...(data.warnings?{'Data Warnings':data.warnings}:{}),'Report Status':'Generated'};
  const result=scorecard(row);
  if (result.matrix==null || result.final==null) throw workflowError(400,'INVALID_VCI','All ten scores and the assessment are required.');
  return {...row,'Final Score':result.final,'Overall Score':result.matrix};
}
router.post('/admin/reviews/:uid/complete',...admin,run(async req=>{
  const id=uid.parse(req.params.uid);
  const data=input.parse(req.body);
  const actor=await getFirebaseAdmin().auth().getUser(id);
  if (actor.disabled||!actor.emailVerified) throw stale();
  const user={uid:id,email:actor.email,emailVerified:true,role:'candidate'};
  const {candidateId,account:found,live,report}=await context(user);
  const account=found||await ensureTeableAccount(user);
  const fields=reportFields(candidateId,data);
  const hash=documentKey(fields,data.feedback);
  const request=requests().doc(id);
  const release=releases().doc(id);
  const operation=documentKey('vci',id,data.requestedAt);
  const marker=db().collection('voltarePendingCreates').doc(operation);
  const opened=await db().runTransaction(async tx=>{
    const row=await currentRequest(tx,id,data.requestedAt);
    if (row.candidateId!==candidateId) throw stale();
    // Scores may change only while no report row can exist for this request.
    if (row.hash&&row.hash!==hash&&(await tx.get(marker)).exists) {
      throw workflowError(409,'VCI_CHANGED','This assessment is already being saved. Reopen the request to finish releasing the saved scores.');
    }
    const {requestedAt:_,...draft}=data;
    tx.set(request,{...row,status:'Publishing',hash,draft,reviewer:req.user.uid});
    return row;
  });
  const saved=await guardedCreate(db(),operation,{
    findExisting:async()=>{
      const {recordId,startedAt}=(await marker.get()).data()||{};
      if (recordId) return {id:recordId};
      // The response to an earlier create was lost: adopt its row, if it exists.
      const {records}=await queryRecords(table.vci,{filter:exact('fldUhMjn5z6Qv7M1sLW',candidateId),take:100,forceRefresh:true});
      return records.find(row=>Date.parse(row.createdTime)>=Date.parse(startedAt)-60000&&
        Object.entries(fields).every(([key,value])=>row.fields[key]===value))||null;
    },
    staleAfterMs:2*60*1000,
    create:async()=> (await createRecords(table.vci,[fields],{typecast:false,actor:req.user}))[0]
  });
  const now=new Date().toISOString();
  const feedback=db().collection('candidateFeedback').doc(id);
  await db().runTransaction(async tx=>{
    const row=(await tx.get(request)).data();
    const previous=(await tx.get(release)).data();
    const oldFeedback=(await tx.get(feedback)).data();
    if (row?.hash!==hash||row.status!=='Publishing') throw stale();
    if (previous?.reportId!==saved.id) {
      if (isLive(previous) && previous.reportId!==live?.reportId) throw stale();
      if (report&&live) tx.set(release.collection('history').doc(report.id),{
        ...live,reportId:report.id,candidateId,report:scorecard(report.fields),feedback:oldFeedback?.reportId===report.id?oldFeedback.content:null
      });
      tx.set(release,{reportId:saved.id,candidateId,vciReleasedAt:now,reviewer:req.user.uid,
        ...(previous?.withdrawals?.length?{withdrawals:previous.withdrawals}:{})});
      tx.set(feedback,{reportId:saved.id,content:data.feedback,approvedBy:req.user.uid,updatedAt:now});
    }
  });
  if (!account.fields.has_completed_vci) await updateAccount(account.id,{has_completed_vci:true});
  // Deduplicated by report ID, so a retried release still notifies exactly once.
  await publishNotification({uid:id,eventId:saved.id,title:'VCI report available',body:'Your new assessment is ready.',type:'VCI_AVAILABLE'});
  await request.update({status:'Completed',reportId:saved.id,completedAt:now});
  await log(req,'vci_released',id,opened,'Completed');
  return {completed:true};
}));

// Every report in Teable, with why its candidate does or does not see it. The
// scores and the release box are changed in Teable, never here.
const listQuery=z.object({status:z.enum(STATUSES).default('pending'),query:z.string().trim().max(120).default(''),
  reason:z.string().regex(/^[A-Z_]{0,30}$/).default(''),suggested:z.enum(['true','false']).default('false'),
  offset:z.coerce.number().int().min(0).default(0),refresh:z.enum(['true','false']).default('false')});
const shownReport=({row,...item})=>item;
router.get('/admin/vci/reports',...admin,run(async req=>{
  const {status,query,reason,suggested,offset,refresh}=listQuery.parse(req.query);
  const {items,checkedAt}=await listReports({fresh:refresh==='true'});
  const count=(rows,key)=>rows.reduce((all,row)=>({...all,[row[key]]:(all[row[key]]||0)+1}),{});
  const inStatus=items.filter(row=>row.status===status);
  const words=query.toLowerCase();
  const found=inStatus.filter(row=>(!reason||row.reason===reason)&&(suggested!=='true'||row.suggestionCount)&&
    (!words||[row.name,row.uniqueId,row.email,row.candidateEmail].some(value=>value.toLowerCase().includes(words))))
    .sort((a,b)=>Number(b.ticked)-Number(a.ticked)||String(b.createdAt||'').localeCompare(String(a.createdAt||'')));
  return {items:found.slice(offset,offset+25).map(shownReport),total:found.length,nextOffset:offset+25<found.length?offset+25:null,
    counts:{...Object.fromEntries(STATUSES.map(key=>[key,0])),...count(items,'status')},reasons:count(inStatus,'reason'),
    suggested:inStatus.filter(row=>row.suggestionCount).length,ticked:items.filter(row=>row.ticked).length,checkedAt};
}));
router.get('/admin/vci/reports/:id',...admin,run(async req=>{
  const id=z.string().regex(/^rec[a-zA-Z0-9]{10,30}$/).parse(req.params.id);
  const item=(await listReports()).items.find(row=>row.id===id);
  if (!item) throw workflowError(404,'VCI_NOT_FOUND','This report is no longer in Teable.');
  const {byName}=require('../services/vciMatch');
  return {...shownReport(item),report:scorecard(byName(item.row)),warnings:String(item.row.fields.fldnyNkBjdhV3x5hjax||'')};
}));
// Looks at Teable now instead of at the next regular check.
router.post('/admin/vci/reports/check',...admin,run(()=>checkTeable({emails:true})));

module.exports=router;
module.exports.reportFields=reportFields;
