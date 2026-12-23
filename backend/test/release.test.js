const test=require('node:test');
const assert=require('node:assert/strict');
const {candidateField:f,canonicalCandidate,sameOwner}=require('../src/services/recruitment');
const {scorecard}=require('../src/services/scorecard');
const {readFeed}=require('../src/services/blogs');
const {mapWixItemToJobRecord}=require('../src/services/jobMapper');
test('same verified email keeps the pinned identity and refuses unrelated IDs',()=>{
 const row=(id,email)=>({id,fields:{[f.email]:email,[f.uniqueId]:'2026-T-B1-BE-NA-1234'}});
 const a=row('a','TEST@example.com'),b=row('b','test@example.com'),other=row('c','else@example.com');
 assert.equal(canonicalCandidate([b,a],'test@example.com').id,'a');
 assert.equal(canonicalCandidate([a,b],'test@example.com','b').aliases[0].id,'a');
 assert.ok(sameOwner([a,b],a));
 assert.ok(!sameOwner([a,other],a));
 assert.throws(()=>canonicalCandidate([a,other],'test@example.com'));
});
test('official matrix allocation and incomplete inputs',()=>{
 const marks={Professionalism:5,Communication:10,Reasoning:10,Aptitude:10,Leadership:5,Skills:5,Academic:10,Projects:5,Experience:5,'Role Fit':10,'Assessment Score (Max 40)':32};
 assert.equal(scorecard(marks).final,77);
 assert.equal(scorecard({...marks,Professionalism:null}).final,null);
});
test('Wix section labels arrive intact without a duplicate introduction',()=>{
 const record=mapWixItemToJobRecord({full_jd_display:'<p><strong>About The Role:</strong></p><p>Build.</p><p><strong>What we offer</strong></p><p>Training.</p>'});
 assert.equal(record.summary,'');
 assert.deepEqual(record.sections.map(s=>s.heading),['About The Role','What we offer']);
});
test('only public Voltare articles are linked',()=>{
 const feed='<item><title><![CDATA[Career]]></title><link>https://voltare.substack.com/p/test</link></item>';
 assert.equal(readFeed(feed+feed.replace('voltare','unrelated')).length,1);
});
test('approved Firebase origins can reach the auth gate, other sites are denied',async()=>{
 const {config}=require('../src/config/env');
 const previous=config.allowedOrigins;
 config.allowedOrigins=['https://voltare-app.web.app','https://voltare-app.firebaseapp.com'];
 const server=require('../src/server').createApp().listen(0,'127.0.0.1');
 await new Promise(resolve=>server.once('listening',resolve));
 try{
   const base='http://127.0.0.1:'+server.address().port;
   for(const origin of config.allowedOrigins){
     const res=await fetch(base+'/api/admin/session',{headers:{Origin:origin}});
     assert.equal(res.status,401);
     assert.equal(res.headers.get('access-control-allow-origin'),origin);
   }
   assert.equal((await fetch(base+'/health',{headers:{Origin:'https://untrusted.example'}})).status,403);
 }finally{config.allowedOrigins=previous;server.close();}
});
