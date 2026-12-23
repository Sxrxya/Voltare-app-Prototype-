const test=require('node:test');
const assert=require('node:assert/strict');
const {diagnostic}=require('../src/services/requestErrors');
const req={route:{path:'/profile/bootstrap'},originalUrl:'/api/profile/bootstrap?private=value'};
test('diagnostics retain provider and status but reject arbitrary names, codes and request data',()=>{
 const privateError={name:'private',code:'private',message:'private',stack:'private'};
 assert.deepEqual(diagnostic(privateError,req),{name:'Error',code:'REQUEST_UNKNOWN',route:'/api/profile/bootstrap'});
 assert.equal(diagnostic({code:7},req,'FIRESTORE_PROFILE').code,'FIRESTORE_PROFILE_PERMISSION_DENIED');
 assert.equal(diagnostic({code:'auth/insufficient-permission'},req,'FIREBASE_VERIFY').code,'FIREBASE_VERIFY_auth/insufficient-permission');
});
test('Teable HTTP failures discard the URL and response body, preserving rejection status',async t=>{
 const {config}=require('../src/config/env');
 const {teableRequest}=require('../src/services/teable/teableHttp');
 const old=config.teableWriteApiToken;
 config.teableWriteApiToken='test-only';
 t.after(()=>{config.teableWriteApiToken=old;});
 t.mock.method(global,'fetch',async()=>new Response('private response',{status:403}));
 await assert.rejects(teableRequest('/private',{method:'POST',retries:0}),error=>{
   assert.equal(error.status,403);
   assert.equal(error.message.includes('private'),false);
   assert.equal(diagnostic(error,req).code,'TEABLE_WRITE_HTTP_403');
   return true;
 });
});
test('Firebase service failures stay distinct from invalid tokens and log only safe fields',async t=>{
  const admin=require('firebase-admin');
  const {config}=require('../src/config/env');
  const {requireFirebaseAuth}=require('../src/middleware/auth');
  const old=config.firebaseProjectId;
  config.firebaseProjectId='unit-test';
  const app=admin.initializeApp({projectId:'unit-test'});
  t.after(async()=>{config.firebaseProjectId=old;await app.delete();});
  const log=t.mock.method(console,'error',()=>{});
  let failure;
  t.mock.method(app.auth(),'verifyIdToken',async (_,checkRevoked)=>{
    assert.equal(checkRevoked,true);
    throw Object.assign(new Error('private'),{code:failure});
  });
  for(const [code,status] of [['auth/insufficient-permission',503],['auth/invalid-id-token',401]]){
    failure=code;
    const res={status(n){this.statusCode=n;return this;},json(body){this.body=body;}};
    await requireFirebaseAuth({...req,headers:{authorization:'Bearer private'}},res,assert.fail);
    assert.equal(res.statusCode,status);
    assert.deepEqual(log.mock.calls.at(-1).arguments,[JSON.stringify({
      name:'Error',code:'FIREBASE_VERIFY_'+code,route:'/api/profile/bootstrap'
    })]);
  }
});
