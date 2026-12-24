const router = require('express').Router();
const {z} = require('zod');
const {requireFirebaseAuth,requireAdmin,requireBrowserOrigin,getFirebaseAdmin} = require('../middleware/auth');
const {findAccountByFirebaseUid,updateAccount} = require('../services/teableClient');
const {assignIdentity} = require('../services/identity');
const {getCandidateReport,table,candidateField} = require('../services/recruitment');
const {createRecords} = require('../services/teable/teableService');
const {behavior,profile,scorecard,reviewDate,releaseFor} = require('../services/scorecard');
const {workflowError,guardedCreate,documentKey} = require('../services/operationGuard');
const {publishNotification} = require('../services/recruitmentNotifications');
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
const run = fn => async (req,res,next) => {
  try {
    res.set('Cache-Control','private, no-store');
    res.json(await fn(req));
  } catch(error) {
    if (error instanceof z.ZodError) return res.status(400).json({error:'INVALID_VCI'});
    next(error);
  }
};
const stale = () => workflowError(409,'VCI_CHANGED','Refresh the request and try again.');
const pending = status => ['Pending','Approved','Scheduled','Publishing'].includes(status);

async function context(user) {
  if (user.role!=='candidate'||!user.emailVerified) throw workflowError(403,'EMAIL_VERIFICATION_REQUIRED','Verify your email first.');
  const [candidate,account,release,request] = await Promise.all([
    assignIdentity(user),findAccountByFirebaseUid(user.uid),releases().doc(user.uid).get(),requests().doc(user.uid).get()
  ]);
  const candidateId=candidate.fields[candidateField.uniqueId];
  const current=release.data();
  const report = account?.fields.has_completed_vci===true
    ? await getCandidateReport(candidate,'name',current?.reportId) : null;
  const live = report ? await releaseFor(db(),user.uid,report) : null;
  const active = request.data();
  const legacy = current?.requestedAt && !active;
  return {candidateId,report,account,live,request:active,requested:pending(active?.status)||!!legacy,
    reviewAfter:live?.vciReleasedAt ? reviewDate(live.vciReleasedAt) : null};
}
router.get('/vci',requireFirebaseAuth,run(async req=>{
  const {report,candidateId,requested,request,reviewAfter,live,account} = await context(req.user);
  const state={candidateId,requested,requestStatus:request?.status,reviewAfter};
  if (!report) return {...state,status:account?.fields.has_completed_vci?'unavailable':'pending'};
  const [feedback,history]=await Promise.all([
    db().collection('candidateFeedback').doc(req.user.uid).get(),
    releases().doc(req.user.uid).collection('history').orderBy('vciReleasedAt','desc').limit(50).get()
  ]);
  return {...state,status:'available',report:scorecard(report.fields),releasedAt:live?.vciReleasedAt,
    feedback:feedback.data()?.reportId===report.id?feedback.data().content:null,
    history:history.docs.map(doc=>doc.data()).filter(row=>row.candidateId===candidateId&&row.report)
      .map(({report,vciReleasedAt,feedback})=>({report,vciReleasedAt,feedback}))};
}));
router.post('/vci/review',requireFirebaseAuth,run(async req=>{
  const {candidateId,account,requested,live,reviewAfter} = await context(req.user);
  if (requested) return {requested:true};
  const now=new Date().toISOString();
  if (account?.fields.has_completed_vci && (!reviewAfter||now<reviewAfter)) throw stale();
  const ref=requests().doc(req.user.uid);
  await db().runTransaction(async tx=>{
    const prior=(await tx.get(ref)).data();
    const release=(await tx.get(releases().doc(req.user.uid))).data();
    if (pending(prior?.status)) return;
    if (release?.reportId!==live?.reportId || (release && now<reviewDate(release.vciReleasedAt))) throw stale();
    if (prior) tx.set(ref.collection('history').doc(documentKey(prior.requestedAt)),prior);
    tx.set(ref,{candidateId,requestedAt:now,status:'Pending',type:live?'Reassessment':'Initial',email:req.user.email});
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
  return {items:[...items.values()].sort((a,b)=>a.requestedAt.localeCompare(b.requestedAt)),scoreFields};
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
router.patch('/admin/reviews/:uid',...admin,run(async req=>{
  const id=uid.parse(req.params.uid);
  const {status,requestedAt}=z.object({status:z.enum(['Approved','Scheduled','Rejected']),requestedAt:z.string().datetime()}).parse(req.body);
  await db().runTransaction(async tx=>{
    const row=await currentRequest(tx,id,requestedAt);
    if (row.status==='Publishing') throw stale();
    tx.set(requests().doc(id),{...row,status,reviewer:req.user.uid});
  });
  await publishNotification({uid:id,eventId:requestedAt+status,title:'VCI assessment',body:'Request status: '+status,type:'VCI_STATUS'});
  return {status};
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
  const {candidateId,account,live,report}=await context(user);
  if (!account) throw stale();
  const fields=reportFields(candidateId,data);
  const hash=documentKey(fields,data.feedback);
  const request=requests().doc(id);
  const release=releases().doc(id);
  const operation=documentKey('vci',id,data.requestedAt);
  await db().runTransaction(async tx=>{
    const row=await currentRequest(tx,id,data.requestedAt);
    if (row.candidateId!==candidateId || (row.hash&&row.hash!==hash)) throw stale();
    tx.set(request,{...row,status:'Publishing',hash,reviewer:req.user.uid});
  });
  const marker=db().collection('voltarePendingCreates').doc(operation);
  const saved=await guardedCreate(db(),operation,{
    findExisting:async()=>{
      const recordId=(await marker.get()).data()?.recordId;
      return recordId?{id:recordId}:null;
    },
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
      if (previous?.reportId!==live?.reportId) throw stale();
      if (report&&live) tx.set(release.collection('history').doc(report.id),{
        ...live,candidateId,report:scorecard(report.fields),feedback:oldFeedback?.reportId===report.id?oldFeedback.content:null
      });
      tx.set(release,{reportId:saved.id,candidateId,vciReleasedAt:now,reviewer:req.user.uid});
      tx.set(feedback,{reportId:saved.id,content:data.feedback,approvedBy:req.user.uid,updatedAt:now});
    }
  });
  if (!account.fields.has_completed_vci) await updateAccount(account.id,{has_completed_vci:true});
  await request.update({status:'Completed',reportId:saved.id,completedAt:now});
  await publishNotification({uid:id,eventId:saved.id,title:'VCI report available',body:'Your new assessment is ready.',type:'VCI_AVAILABLE'});
  return {completed:true};
}));
module.exports=router;
module.exports.reportFields=reportFields;
