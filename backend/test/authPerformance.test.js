const test=require('node:test');
const assert=require('node:assert/strict');
const vm=require('node:vm');
const fs=require('node:fs');
const path=require('node:path');

test('admin auth verifies once per request, shares profile, and checks fresh on next request',async()=>{
  let verifies=0,profiles=0,sessions=0,disabled=false;
  const profile={exists:true,data:()=>({role:'candidate',status:'active'})};
  const admin={apps:[{}],auth:()=>({verifyIdToken:async(token,revocation)=>{
    verifies++;assert.equal(revocation,true);
    if(disabled)throw Object.assign(Error('disabled'),{code:'auth/user-disabled'});
    return {uid:'u1',email:'admin@test.invalid',email_verified:true,auth_time:100,firebase:{sign_in_second_factor:'totp'}};
  }}),firestore:()=>({collection:()=>({doc:()=>({get:async()=>{profiles++;return profile;}})})})};
  const config={firebaseProjectId:'test',adminEmails:['admin@test.invalid'],adminUids:[],recruiterEmails:[],profileCollection:'profiles',requireMfaForPrivileged:true};
  const module={exports:{}};
  vm.runInNewContext(fs.readFileSync(path.join(__dirname,'../src/middleware/auth.js'),'utf8'),{
    module,exports:module.exports,process:{env:{}},require:id=>{
      if(id==='firebase-admin')return admin;
      if(id.endsWith('/env'))return {config};
      if(id.endsWith('/rbac'))return {hasPermission:()=>true};
      if(id.endsWith('/sessionService'))return {verifySession:async()=>{sessions++;return {valid:true};}};
      if(id.endsWith('/auditService'))return {recordSecurityEvent:async()=>{}};
      if(id.endsWith('/collegeStatus'))return {collegeStatus:()=>'approved'};
      if(id.endsWith('/adminAccess'))return {resolveAccess:()=>({level:'super_admin',active:true,state:'active',modules:[]}),isPrimaryEmail:()=>false,can:()=>true,refusal:()=>null};
      if(id.endsWith('/requestErrors'))return {logFailure:()=>{}};
      throw Error(id);
    }
  });
  const api=module.exports;
  const req=()=>({headers:{authorization:'Bearer fake'},path:'/admin/session'});
  const res={status(code){this.code=code;return this;},json(value){this.body=value;return this;}};
  const first=req();let next=0;
  await api.requireFirebaseAuth(first,res,()=>next++);
  await api.requireAdmin(first,res,()=>next++);
  await api.requireFirebaseAuth(first,res,()=>next++);
  assert.equal(next,3);assert.equal(verifies,1);assert.equal(profiles,1);assert.equal(sessions,1);
  assert.equal(api.requestProfile(first),profile);
  disabled=true;
  await api.requireFirebaseAuth(req(),res,()=>assert.fail('Disabled user must fail'));
  assert.equal(verifies,2);assert.equal(res.code,403);
});
