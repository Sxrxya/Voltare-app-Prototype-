const test=require('node:test');
const assert=require('node:assert/strict');
const {planMasterSync,DEPARTMENT}=require('../src/services/candidateSync');
const {candidateField:f}=require('../src/services/recruitment');
const master={[f.name]:'Asha R',[f.college]:'Old College',[DEPARTMENT]:'CSE',[f.phone]:9876543210,[f.degree]:'B.Tech',[f.roll]:'21CS001'};

test('only permitted, non-empty, changed fields are written to the master record',()=>{
  const {patch,corrections}=planMasterSync(master,{collegeName:' New  College ',department:'',phone:'+91 98765 43210',skills:'x'});
  assert.deepEqual(patch,{[f.college]:'New College'});
  assert.deepEqual(corrections,{});
});
test('null and blank inputs never clear master values',()=>{
  assert.deepEqual(planMasterSync(master,{collegeName:null,department:null,phone:'',fullName:''}),{patch:{},corrections:{}});
});
test('name and degree changes go to admin review; identity fields are never patched',()=>{
  const {patch,corrections}=planMasterSync(master,{fullName:'Asha Rani',degree:'B.E',registrationNumber:'99'});
  assert.deepEqual(patch,{});
  assert.deepEqual(corrections,{fullName:'Asha Rani',degree:'B.E'});
  assert.deepEqual(planMasterSync(master,{department:'IT'}),{patch:{},corrections:{department:'IT'}},'department is part of the ID');
  assert.deepEqual(planMasterSync(master,{department:'cse'}).corrections,{});
  assert.ok(!(f.roll in patch)&&!(f.degree in patch)&&!(f.email in patch)&&!(f.uniqueId in patch));
});
test('equivalent degree spellings and blank master names are handled safely',()=>{
  assert.deepEqual(planMasterSync(master,{degree:'b.tech'}).corrections,{});
  assert.deepEqual(planMasterSync({...master,[f.name]:''},{fullName:'Asha R'}).patch,{[f.name]:'Asha R'});
});
test('phone numbers are stored in the existing 10-digit form',()=>{
  assert.deepEqual(planMasterSync(master,{phone:'+91 90000 00002'}).patch,{[f.phone]:9000000002});
  assert.deepEqual(planMasterSync(master,{phone:'09000000002'}).patch,{[f.phone]:9000000002});
  assert.deepEqual(planMasterSync(master,{phone:'12345'}).patch,{});
  assert.deepEqual(planMasterSync(master,{fullName:'asha r'}).corrections,{});
});
