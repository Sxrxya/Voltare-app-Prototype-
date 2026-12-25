const {getFirebaseAdmin} = require('../middleware/auth');
const {queryRecords, getRecord} = require('./teable/teableService');
const {table, candidateField: f, fieldIds, exact, resolveCandidate, sameOwner, verifiedEmail} = require('./recruitment');
const {documentKey, workflowError} = require('./operationGuard');
const {config} = require('../config/env');

const conflict = () => workflowError(409, 'ID_REVIEW', 'Your candidate ID needs admin review.');
const typeField = 'fldH3OH8JVWagOFTK8y';
const yearField = 'fldyIOYprlPWL0vcYJV';

function formula({year, type, cycle, degree, specialization, roll}) {
  return [year,type,cycle||'NA',degree||'NA',specialization||'NA',roll.trim().toUpperCase().slice(-4)].join('-');
}
function degreeCode(value) {
  const normalized = String(value || '').trim().toUpperCase().replace(/[.\s]/g,'');
  return ({BTECH:'BTK',BACHELOROFTECHNOLOGY:'BTK',BE:'BEN',BACHELOROFENGINEERING:'BEN',
    BCOM:'BCM',BA:'BAR',BSC:'BSC',BBA:'BBA',BCA:'BCA'})[normalized] || normalized;
}
// All 347 existing IND rows store Degree_Abbreviation as the candidate typed it
// and leave Specialization blank (the formula renders NA). degreeCode() is only
// used to compare equivalent spellings, never written to Teable.
function independentDefaults(profile, date = new Date()) {
  const ist = new Date(date.getTime() + 330 * 60000);
  const degree = String(profile.degree || '').trim().replace(/\s+/g, ' ').slice(0, 100);
  return {year:String(ist.getUTCFullYear()), type:'IND', cycle:ist.getUTCMonth()<5?'B2':'B1',
    degree, specialization:''};
}
async function matches(id) {
  return (await queryRecords(table.candidates,{...fieldIds,filter:exact(f.uniqueId,id),take:100,forceRefresh:true})).records;
}

// Read existing sequences once per allocation attempt, including older Fillout rows.
async function usedSequences(year) {
  const used = new Set();
  for (let skip=0; ; skip+=100) {
    const filter = {conjunction:'and',filterSet:[...exact(typeField,'IND').filterSet,...exact(yearField,year).filterSet]};
    const {records} = await queryRecords(table.candidates,{...fieldIds,filter,take:100,skip,forceRefresh:true});
    for (const row of records) {
      const suffix = String(row.fields[f.uniqueId]||'').match(/-(\d{4})$/);
      if (suffix) used.add(Number(suffix[1]));
    }
    if (records.length<100) return used;
  }
}

async function reserve(db, uid, defaults, used) {
  const assignment = db.collection('candidateIdAssignments').doc(uid);
  const counter = db.collection('candidateSequenceYears').doc(defaults.year);
  return db.runTransaction(async tx => {
    const previous = (await tx.get(assignment)).data();
    if (previous) return previous.inputs;
    const inputs = {...defaults};
    if (inputs.type==='IND') {
      let next = (await tx.get(counter)).data()?.next ?? 9999;
      while (next>=0 && used.has(next)) next--;
      if (next<0) throw conflict();
      inputs.roll = String(next).padStart(4,'0');
    }
    const id = formula(inputs);
    const reservation = db.collection('candidateIdReservations').doc(documentKey(id));
    const owner = (await tx.get(reservation)).data();
    if (owner && owner.uid!==uid) throw conflict();
    if (inputs.type==='IND') tx.set(counter,{next:Number(inputs.roll)-1});
    tx.set(reservation,{uid, firebase_uid:uid});
    tx.create(assignment,{uid, firebase_uid:uid, inputs, id});
    return inputs;
  });
}

async function issue(user, approved, db, ref) {
  const email = verifiedEmail(user);
  const profile = (await ref.get()).data();
  if (profile?.role!=='candidate') throw conflict();
  let candidate = await resolveCandidate(user);
  let id = candidate?.fields[f.uniqueId];
  if (!candidate) {
    if (profile.candidateUniqueId || profile.candidateRecord) throw conflict();
    const prior = (await db.collection('candidateIdAssignments').doc(user.uid).get()).data();
    const source = prior?.inputs || approved || profile.approvedIdentity || independentDefaults(profile);
    const used = !prior && source.type==='IND' ? await usedSequences(source.year) : new Set();
    const inputs = await reserve(db,user.uid,source,used);
    id = formula(inputs);
    const existing = await matches(id);
    if (existing.some(row=>String(row.fields[f.email]||'').trim().toLowerCase()!==email)) throw conflict();
    candidate = await resolveCandidate(user,{createFields:{
      [yearField]:inputs.year,[typeField]:inputs.type,
      ...(inputs.cycle?{fld1Zd9Vh3iLX0r4HRM:inputs.cycle}:{}),
      ...(inputs.specialization&&inputs.specialization!=='NA'?{fldmvuj1L5P3zT4KWkX:inputs.specialization}:{}),
      ...(inputs.degree&&inputs.degree!=='NA'?{[f.degree]:inputs.degree}:{}),
      [f.name]:profile.fullName||user.fullName||'Candidate',[f.roll]:inputs.roll,
      ...(profile.collegeName?{[f.college]:profile.collegeName}:{}),
    }});
    const fresh = await getRecord(table.candidates,candidate.id,fieldIds);
    candidate = {...fresh,aliases:candidate.aliases};
    // A website registration can complete while the reservation is in progress.
    id = candidate.fields[f.uniqueId];
  }
  if (!id || id.endsWith('-') || id.startsWith('-') || id.includes('--')) throw conflict();
  if (!sameOwner(await matches(id),candidate)) throw conflict();
  const reservation = db.collection('candidateIdReservations').doc(documentKey(id));
  await db.runTransaction(async tx=>{
    const current = (await tx.get(ref)).data();
    const owner = (await tx.get(reservation)).data();
    if (current?.role!=='candidate'||(current.candidateUniqueId && current.candidateUniqueId!==id)||
        (current.candidateRecord && current.candidateRecord!==candidate.id)||(owner && owner.uid!==user.uid)) throw conflict();
    if (!owner) tx.set(reservation,{uid:user.uid,firebase_uid:user.uid});
    if (!current.candidateUniqueId || !current.candidateRecord || current.identityReview) {
      tx.update(ref,{candidateUniqueId:id,candidateRecord:candidate.id,identityReview:false});
      tx.delete(db.collection('identityReviews').doc(user.uid));
    }
  });
  return candidate;
}

async function assignIdentity(user, approved) {
  verifiedEmail(user);
  const db = getFirebaseAdmin().firestore();
  const ref = db.collection(config.profileCollection).doc(user.uid);
  try {
    return await issue(user,approved,db,ref);
  } catch (error) {
    if (!['ID_REVIEW','CANDIDATE_MATCH_AMBIGUOUS','CANDIDATE_LINK_CONFLICT','CANDIDATE_EMAIL_CHANGED','WRITE_PENDING_REVIEW'].includes(error.publicCode)) throw error;
    // Without a profile there is nothing to flag; never create one from here.
    if (!(await ref.get()).exists) throw conflict();
    const batch = db.batch();
    batch.update(ref,{identityReview:true});
    batch.set(db.collection('identityReviews').doc(user.uid),{
      email:user.email,reason:error.publicCode,updatedAt:new Date().toISOString()
    },{merge:true});
    await batch.commit();
    throw conflict();
  }
}
// An application links to the Master Candidate by record ID, so a verified owner
// may apply while the Unique ID itself still needs review: about a third of the
// website records have an incomplete ID, and some complete IDs are shared by two
// people. Ownership conflicts still stop here, and the review stays queued.
async function resolveApplicant(user) {
  try {
    return await assignIdentity(user);
  } catch (error) {
    if (error.publicCode !== 'ID_REVIEW') throw error;
    const candidate = await resolveCandidate(user);
    if (!candidate) throw error;
    const profile = (await getFirebaseAdmin().firestore().collection(config.profileCollection).doc(user.uid).get()).data();
    if (profile?.role !== 'candidate' || (profile.candidateRecord && profile.candidateRecord !== candidate.id)) throw error;
    return candidate;
  }
}
module.exports={assignIdentity,resolveApplicant,formula,degreeCode,independentDefaults,reserve};
