const test = require('node:test');
const assert = require('node:assert/strict');
const {createApp}=require('../src/server');
const {releaseFor}=require('../src/services/scorecard');

test('private release, roster and CMS endpoints reject anonymous callers',async()=>{
 const server=createApp().listen(0,'127.0.0.1');
 await new Promise(resolve=>server.once('listening',resolve));
 try{
  for(const [method,path] of [
   ['GET','college/dashboard'],['GET','college/students'],['GET','candidate-id'],
   ['PUT','admin/identity/test'],['PUT','admin/students/test/college'],
   ['POST','admin/blogs'],['GET','admin/reviews'],['POST','vci/review'],
   ['DELETE','admin/jobs/test'],['PUT','admin/placements/test']
  ]){
   const response=await fetch('http://127.0.0.1:'+server.address().port+'/api/'+path,{method});
   assert.equal(response.status,401,path);
  }
 }finally{server.close();}
});
test('older VCI dates prefer evaluation, then creation, never invent a date',async()=>{
 let saved;
 const ref={get:async()=>({data:()=>saved}),create:async data=>{saved=data;}};
 const db={collection:()=>({doc:()=>ref})};
 const report={id:'test',fields:{}};
 assert.equal(await releaseFor(db,'a',report),null);
 report.createdTime='2026-09-01T00:00:00.000Z';
 assert.equal((await releaseFor(db,'a',report)).vciReleasedAt,report.createdTime);
 saved=null;
 report.fields['Evaluation Date']='2026-08-01';
 assert.equal((await releaseFor(db,'a',report)).vciReleasedAt,'2026-08-01T00:00:00.000Z');
 assert.equal(await releaseFor(db,'a',{...report,id:'other'}),null);
});
