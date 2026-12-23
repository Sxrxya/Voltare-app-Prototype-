const {getFirebaseAdmin}=require('../middleware/auth');
const {queryRecords,getRecord}=require('./teable/teableService');
const {table,candidateField:f,fieldIds,exact,resolveCandidate}=require('./recruitment');
const {documentKey,workflowError}=require('./operationGuard');
const {config}=require('../config/env');
const conflict=()=>workflowError(409,'ID_REVIEW','Candidate ID needs administrative review.');
function formula({year,type,cycle,degree,specialization,roll}){
  return [year,type,cycle||'NA',degree||'NA',specialization||'NA',roll.trim().toUpperCase().slice(-4)].join('-');
}
async function matches(id){
 return (await queryRecords(table.candidates,{...fieldIds,filter:exact(f.uniqueId,id),take:2,forceRefresh:true})).records;
}
async function assignIdentity(user,approved){
 const db=getFirebaseAdmin().firestore();
 const ref=db.collection(config.profileCollection).doc(user.uid);
 const profile=(await ref.get()).data();
 if(!user.emailVerified||profile?.role!=='candidate')throw conflict();
 let candidate=await resolveCandidate(user);
 let id=candidate?.fields[f.uniqueId];
 if(!candidate){
   const inputs=approved||profile.approvedIdentity;
   if(!inputs)return null;
   id=formula(inputs);
   if((await matches(id)).length)throw conflict();
   const reservation=db.collection('candidateIdReservations').doc(documentKey(id));
   await db.runTransaction(async tx=>{
     const existing=(await tx.get(reservation)).data();
     if(existing&&existing.uid!==user.uid)throw conflict();
     tx.set(reservation,{uid:user.uid});
   });
   candidate=await resolveCandidate(user,{createFields:{
     fldyIOYprlPWL0vcYJV:inputs.year,fldH3OH8JVWagOFTK8y:inputs.type,
     ...(inputs.cycle?{fld1Zd9Vh3iLX0r4HRM:inputs.cycle}:{}),
     fldmvuj1L5P3zT4KWkX:inputs.specialization||'',
     [f.name]:profile.fullName||user.name||'Candidate',[f.roll]:inputs.roll,[f.degree]:inputs.degree,
   }});
   candidate=await getRecord(table.candidates,candidate.id,fieldIds);
 }
 if(!id||id.endsWith('-')||id.startsWith('-')||id.includes('--')||candidate.fields[f.uniqueId]!==id)throw conflict();
 const rows=await matches(id);
 if(rows.length!==1||rows[0].id!==candidate.id)throw conflict();
 await db.runTransaction(async tx=>{
   const current=(await tx.get(ref)).data();
   if(current?.role!=='candidate'||(current.candidateUniqueId&&current.candidateUniqueId!==id))throw conflict();
   tx.update(ref,{candidateUniqueId:id,candidateRecord:candidate.id});
 });
 return candidate;
}
module.exports={assignIdentity,formula};
