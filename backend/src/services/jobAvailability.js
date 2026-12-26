const {queryAllJobs}=require('./wixClient');
const {mapWixItemToJobRecord}=require('./jobMapper');
const {loadRoles,mapPrimary,roleField,table,fieldIds}=require('./recruitment');
const {createRecords,updateRecord}=require('./teable/teableService');
const {workflowError,documentKey,guardedCreate}=require('./operationGuard');
const {getFirebaseAdmin}=require('../middleware/auth');

async function listings(refresh=false) {
  const [jobs,roles,eligible]=await Promise.all([
    queryAllJobs({forceRefresh:refresh}),loadRoles({openOnly:false,refresh}),loadRoles({refresh})
  ]);
  const available=new Set(eligible.map(role=>role.id));
  return jobs.map(job=>{
    const mapping=mapPrimary(job._id,jobs,roles);
    return {...mapWixItemToJobRecord(job),canApply:mapping.status==='matched'&&available.has(mapping.roleId)};
  });
}

async function syncRole(job,open,actor,create=false) {
  const jobId=String(job.jobId||'').trim();
  if(!jobId)throw workflowError(409,'MISSING_JOB_ID','Provide a Job ID.');
  const find=async()=>{
    const roles=(await loadRoles({openOnly:false,refresh:true})).filter(r=>r.jobId===jobId);
    if(roles.length>1)throw workflowError(409,'AMBIGUOUS_JOB','Resolve duplicate job IDs first.');
    return roles[0]||null;
  };
  const options={...fieldIds,typecast:false,actor};
  const role=await find();
  const status=open?'Open':'Closed';
  if (!role) {
    if(!create)throw workflowError(409,'MISSING_ROLE','Map the role before changing its status.');
    return guardedCreate(getFirebaseAdmin().firestore(),documentKey('role',jobId),{
      findExisting:find,create:async()=> (await createRecords(table.roles,[{
        [roleField.title]:job.jobTitle,[roleField.jobId]:jobId,[roleField.status]:status,
        fldd0bLkNifK2VswD1a:job.location
      }],options))[0]
    });
  }
  if(create && role.status!=='Open')throw workflowError(409,'CLOSED_ROLE','Review the closed role before publishing.');
  if(role.status!==status)await updateRecord(table.roles,role.id,{[roleField.status]:status},options);
  return role;
}
module.exports={listings,syncRole};
