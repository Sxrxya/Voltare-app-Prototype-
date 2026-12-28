// Only static route templates and known diagnostic values may reach process logs.
const grpc = ['OK','CANCELLED','UNKNOWN','INVALID_ARGUMENT','DEADLINE_EXCEEDED',
  'NOT_FOUND','ALREADY_EXISTS','PERMISSION_DENIED','RESOURCE_EXHAUSTED',
  'FAILED_PRECONDITION','ABORTED','OUT_OF_RANGE','UNIMPLEMENTED','INTERNAL',
  'UNAVAILABLE','DATA_LOSS','UNAUTHENTICATED'];
const names = new Set(['Error','TypeError','RangeError','SyntaxError','TimeoutError',
  'AbortError','FirebaseAuthError','FirebaseAppError','TeableError','ZodError']);
const allowed = new Set(['ECONNRESET','ECONNREFUSED','ETIMEDOUT','ENOTFOUND','EAI_AGAIN',
  'UND_ERR_CONNECT_TIMEOUT','ERR_INVALID_URL','ERR_INVALID_CHAR','ENOENT','EACCES',
  'auth/argument-error','auth/invalid-id-token','auth/id-token-expired','auth/id-token-revoked',
  'auth/user-disabled','auth/user-not-found','auth/insufficient-permission','auth/internal-error',
  'auth/invalid-credential','auth/project-not-found','app/invalid-credential','app/network-error',
  'app/network-timeout','auth/configuration-not-found',
  'FIREBASE_ADMIN_UNAVAILABLE','ACCOUNT_CONFLICT','WRITE_PENDING_REVIEW','WRITE_IN_PROGRESS',
  'CANDIDATE_MATCH_AMBIGUOUS','CANDIDATE_LINK_CONFLICT','ID_REVIEW','DETAILS_REQUIRED','TEABLE_TABLE_MISSING',
  'ORIGIN_DENIED','INVALID_RESPONSE','TIMEOUT','TOKEN_MISSING',...grpc]);
function diagnostic(err,req,stage='REQUEST'){
  const template=req.route?.path;
  const route=typeof template==='string'?'/api'+template:'/api';
  const name=names.has(err?.name)?err.name:'Error';
  const raw=err?.code??err?.publicCode;
  let code=Number.isInteger(raw)&&grpc[raw]?grpc[raw]:allowed.has(raw)?raw:'UNKNOWN';
  if(err?.name==='TeableError'){
    const status=err.status;
    const detail=Number.isInteger(status)&&status>=400&&status<=599?'HTTP_'+status:code;
    code=(err.write?'TEABLE_WRITE_':'TEABLE_READ_')+detail;
  }else{
    code=stage+'_'+code;
  }
  return {name,code,route};
}
function logFailure(err,req,stage){
  console.error(JSON.stringify(diagnostic(err,req,stage)));
}
module.exports={diagnostic,logFailure};
