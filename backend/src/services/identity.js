const {getFirebaseAdmin} = require('../middleware/auth');
const {queryRecords, getRecord, updateRecord} = require('./teable/teableService');
const {table, candidateField: f, fieldIds, exact, resolveCandidate, recordExists, sameOwner, completeId, verifiedEmail} = require('./recruitment');
const {missingDetails, compact} = require('./candidateDetails');
const {documentKey, workflowError} = require('./operationGuard');
const {config} = require('../config/env');

// `reason` is what the administrator reads in Identity reviews.
const conflict = (reason) => Object.assign(workflowError(409, 'ID_REVIEW', 'Your candidate ID needs admin review.'), {reason});
const detailsRequired = () => workflowError(409, 'DETAILS_REQUIRED', 'Complete your college details to get your candidate ID.');
const typeField = 'fldH3OH8JVWagOFTK8y';
const yearField = 'fldyIOYprlPWL0vcYJV';
const cycleField = 'fld1Zd9Vh3iLX0r4HRM';
const departmentField = 'fldlonW3XmI88nxZJlK';

// Teable builds the Unique ID itself; this copy only predicts it, so that an ID
// already in use is noticed before a record is written. Since late December 2026
// the fifth part is Department_Name; before that it was Specialization.
function formula({year, type, cycle, degree, department, roll}) {
  return [year,type,cycle||'NA',degree||'NA',department||'NA',String(roll).trim().toUpperCase().slice(-4)].join('-');
}
function degreeCode(value) {
  const normalized = String(value || '').trim().toUpperCase().replace(/[.\s]/g,'');
  return ({BTECH:'BTK',BACHELOROFTECHNOLOGY:'BTK',BE:'BEN',BACHELOROFENGINEERING:'BEN',
    BCOM:'BCM',BA:'BAR',BSC:'BSC',BBA:'BBA',BCA:'BCA'})[normalized] || normalized;
}
// The parts are joined with hyphens, so none may contain one.
const part = value => String(value || '').replace(/\s*-+\s*/g,' ').trim().replace(/\s+/g,' ').slice(0,80);
const rollOf = value => /[A-Za-z0-9]{4}$/.test(String(value).trim()) ? String(value).trim() : compact(value);

/** The ID a person's own answers lead to, as on the website form; null until every answer is there. */
function independentDefaults(profile, date = new Date()) {
  if (missingDetails(profile).length) return null;
  const ist = new Date(date.getTime() + 330 * 60000);
  return {year:String(ist.getUTCFullYear()), type:'IND', cycle:ist.getUTCMonth()<5?'B2':'B1',
    degree:part(profile.degree), department:part(profile.department), roll:rollOf(profile.registrationNumber)};
}
async function matches(id) {
  return (await queryRecords(table.candidates,{...fieldIds,filter:exact(f.uniqueId,id),take:100,forceRefresh:true})).records;
}
const emailOf = row => String(row.fields[f.email]||'').trim().toLowerCase();
const takenByOther = async (id, email) => (await matches(id)).some(row=>emailOf(row)!==email);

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

/**
 * Reserves the ID for this account, or returns null when another account has it.
 * With `used`, a free number replaces the last four characters: two people can
 * share year, degree, department and the end of their registration number.
 */
async function reserve(db, uid, wanted, used) {
  const assignment = db.collection('candidateIdAssignments').doc(uid);
  const counter = db.collection('candidateSequenceYears').doc(wanted.year);
  return db.runTransaction(async tx => {
    const inputs = {...wanted};
    if (used) {
      let next = (await tx.get(counter)).data()?.next ?? 9999;
      while (next>=0 && used.has(next)) next--;
      if (next<0) throw conflict('ID_SHARED');
      inputs.roll = String(next).padStart(4,'0');
    }
    const id = formula(inputs);
    const reservation = db.collection('candidateIdReservations').doc(documentKey(id));
    const owner = (await tx.get(reservation)).data();
    if (owner && owner.uid!==uid) return null;
    if (used) tx.set(counter,{next:Number(inputs.roll)-1});
    tx.set(reservation,{uid, firebase_uid:uid});
    tx.set(assignment,{uid, firebase_uid:uid, inputs, id, source:used?'sequence':'details'});
    return inputs;
  });
}

const rowFields = inputs => ({[yearField]:inputs.year,[typeField]:inputs.type,
  ...(inputs.cycle?{[cycleField]:inputs.cycle}:{}),
  ...(inputs.degree&&inputs.degree!=='NA'?{[f.degree]:inputs.degree}:{}),
  ...(inputs.department&&inputs.department!=='NA'?{[departmentField]:inputs.department}:{}),
  [f.roll]:inputs.roll});

/** Writes ID parts to the person's own record, unless the result belongs to someone else. */
async function rewrite(db, user, email, candidate, inputs) {
  if (await takenByOther(formula(inputs),email) || !(await reserve(db,user.uid,inputs))) return null;
  await updateRecord(table.candidates,candidate.id,rowFields(inputs),{...fieldIds,typecast:false,actor:user});
  return {...await getRecord(table.candidates,candidate.id,fieldIds),aliases:candidate.aliases};
}

async function issue(user, approved, db, ref) {
  const email = verifiedEmail(user);
  const profile = (await ref.get()).data();
  if (profile?.role!=='candidate') throw conflict('ID_REVIEW');
  let candidate = await resolveCandidate(user);
  if (!candidate) {
    const wanted = approved || profile.approvedIdentity || independentDefaults(profile);
    if (!wanted) throw detailsRequired();
    let inputs = await takenByOther(formula(wanted),email) ? null : await reserve(db,user.uid,wanted);
    if (!inputs && wanted.type!=='IND') throw conflict('ID_SHARED');
    inputs ||= await reserve(db,user.uid,wanted,await usedSequences(wanted.year));
    if (!inputs || await takenByOther(formula(inputs),email)) throw conflict('ID_SHARED');
    const phone = String(profile.phone||'').replace(/\D/g,'').replace(/^(91(?=\d{10}$)|0(?=\d{10}$))/,'');
    const created = await resolveCandidate(user,{createFields:{...rowFields(inputs),
      [f.name]:profile.fullName||user.fullName||'Candidate',
      ...(profile.collegeName?{[f.college]:profile.collegeName}:{}),
      ...(/^[6-9]\d{9}$/.test(phone)?{[f.phone]:Number(phone)}:{}),
    }});
    // A website registration can complete while the reservation is in progress.
    candidate = {...await getRecord(table.candidates,created.id,fieldIds),aliases:created.aliases};
  } else if (approved) {
    candidate = await rewrite(db,user,email,candidate,approved);
    if (!candidate) throw conflict('ID_SHARED');
  } else {
    // Accounts from before sign-up asked for a registration number hold a made-up one.
    const prior = (await db.collection('candidateIdAssignments').doc(user.uid).get()).data();
    const details = prior && !prior.source && prior.inputs?.type==='IND' && candidate.fields[f.roll]===prior.inputs.roll
      ? independentDefaults(profile) : null;
    if (details) {
      const {year,cycle} = prior.inputs;
      candidate = await rewrite(db,user,email,candidate,{...details,year,cycle}) || candidate;
    }
  }
  const id = candidate.fields[f.uniqueId];
  if (!completeId(id)) throw conflict('ID_INCOMPLETE');
  if (!sameOwner(await matches(id),candidate)) throw conflict('ID_SHARED');
  const replaced = profile.candidateRecord && profile.candidateRecord!==candidate.id &&
    !(await recordExists(profile.candidateRecord)) ? profile.candidateRecord : null;
  const reservation = db.collection('candidateIdReservations').doc(documentKey(id));
  const request = db.collection('vciRequests').doc(user.uid);
  const previousIds = await db.runTransaction(async tx=>{
    const current = (await tx.get(ref)).data();
    const owner = (await tx.get(reservation)).data();
    const vci = (await tx.get(request)).data();
    if (current?.role!=='candidate'||(owner && owner.uid!==user.uid)||
        (current.candidateRecord && ![candidate.id,replaced].includes(current.candidateRecord))) throw conflict('CANDIDATE_LINK_CONFLICT');
    if (!owner) tx.set(reservation,{uid:user.uid,firebase_uid:user.uid});
    // Recruitment corrects records in Teable, which changes the ID. It is still
    // the same record and person, and older IDs keep finding their reports.
    const history = [...new Set([...(current.candidateIdHistory||[]),current.candidateUniqueId])].filter(old=>old&&old!==id);
    if (current.candidateUniqueId!==id || current.candidateRecord!==candidate.id || current.identityReview || approved) {
      tx.update(ref,{candidateUniqueId:id,candidateRecord:candidate.id,identityReview:false,candidateIdHistory:history});
      if (current.identityReview || approved || !current.candidateUniqueId) tx.delete(db.collection('identityReviews').doc(user.uid));
    }
    if (vci?.candidateId && vci.candidateId!==id && !['Completed','Rejected'].includes(vci.status)) tx.update(request,{candidateId:id});
    return history;
  });
  return {...candidate,previousIds};
}

async function assignIdentity(user, approved) {
  verifiedEmail(user);
  const db = getFirebaseAdmin().firestore();
  const ref = db.collection(config.profileCollection).doc(user.uid);
  try {
    return await issue(user,approved,db,ref);
  } catch (error) {
    if (!['ID_REVIEW','CANDIDATE_MATCH_AMBIGUOUS','CANDIDATE_LINK_CONFLICT','CANDIDATE_EMAIL_CHANGED','WRITE_PENDING_REVIEW'].includes(error.publicCode)) throw error;
    const reason = error.reason || error.publicCode;
    // Without a profile there is nothing to flag; never create one from here.
    if (!(await ref.get()).exists) throw conflict(reason);
    const batch = db.batch();
    batch.update(ref,{identityReview:true});
    batch.set(db.collection('identityReviews').doc(user.uid),{
      email:user.email,reason,updatedAt:new Date().toISOString()
    },{merge:true});
    await batch.commit();
    throw conflict(reason);
  }
}
// An application links to the Master Candidate by record ID, so a verified owner
// may apply while the Unique ID itself still needs review: some website records
// have an incomplete ID, and some complete IDs are shared by two people.
// Ownership conflicts still stop here, and the review stays queued.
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
