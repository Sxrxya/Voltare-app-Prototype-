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
test('feed posts carry the picture, date and author the app shows',()=>{
 const item=(extra)=>`<item><title><![CDATA[Skills &amp; You &#8212; 1]]></title><link>https://voltare.substack.com/p/skills</link>${extra}</item>`;
 const [post]=readFeed(item('<description><![CDATA[By: Asha R]]></description><pubDate>Sat, 31 Oct 2026 03:30:57 GMT</pubDate><enclosure url="https://substackcdn.com/a.png?x=1&amp;y=2" length="0" type="image/png"/>'));
 assert.deepEqual(post,{title:'Skills & You — 1',url:'https://voltare.substack.com/p/skills',body:'',external:true,
   coverUrl:'https://substackcdn.com/a.png?x=1&y=2',publishedAt:'2026-10-31T03:30:57.000Z',author:'Asha R'});
 const [bare]=readFeed(item('<description>A subtitle</description><enclosure url="https://tracker.example/a.png" type="image/png"/>'));
 assert.equal(bare.coverUrl,null,'only Substack pictures');assert.equal(bare.publishedAt,null);assert.equal(bare.body,'A subtitle');
});
test('candidates see job titles, and repeated titles are told apart by Job ID, never by client',()=>{
 const {candidateRoles,applicationResponse}=require('../src/services/recruitment');
 const role=(id,title,jobId)=>({id,title,jobId,company:'Secret Client '+id,status:'Open'});
 const shown=candidateRoles([role('r1','Analyst','J1'),role('r2','HR Intern','J2'),role('r3','analyst',''),role('r4','ANALYST','J4')]);
 assert.deepEqual(shown.map(r=>r.label),['Analyst (Job ID J1)','HR Intern','analyst (Opening 2)','ANALYST (Job ID J4)']);
 assert.deepEqual(shown.map(r=>r.id),['r1','r2','r3','r4']);
 assert.ok(!/Secret/.test(JSON.stringify(shown)));
 assert.ok(shown.every(r=>r.company===''),'released apps read company as text');
 const row={id:'a',fields:{}};
 assert.equal(applicationResponse(row,role('r1','Analyst','J1'),null,'uid').companyNameSnapshot,'');
 assert.equal(applicationResponse(row,role('r1','Analyst','J1')).companyNameSnapshot,'Secret Client r1','administrators still see it');
});
test('exported accounts cannot run formulas and keep commas, quotes and lines',()=>{
 const {usersCsv}=require('../src/services/userExport');
 const csv=usersCsv([{fullName:'=HYPERLINK("http://x")',email:'a@example.com',phone:'+91 900',collegeName:'A, "B"\nC',emailVerified:true,providers:['password','google.com']}]);
 assert.ok(csv.startsWith('\uFEFFName,Email,Role,'));
 assert.ok(csv.includes(`"'=HYPERLINK(""http://x"")",a@example.com`));
 assert.ok(csv.includes("'+91 900"));assert.ok(csv.includes('"A, ""B""\nC"'));assert.ok(csv.includes('password google.com'));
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

test('a public job never names a client, whatever the website record holds',()=>{
 const job=mapWixItemToJobRecord({title:'Analyst',company:'Acme Ltd',companyName:'Acme Ltd',client:'Acme Ltd',full_jd_display:'<p>Build.</p>'});
 assert.ok(!JSON.stringify(job).includes('Acme'));
});

test('retention: the end date, the terms and an explicit yes are all needed',()=>{
 const {config}=require('../src/config/env');
 const {addMonths,retentionDecision,settled}=require('../src/services/recruitmentErasure');
 assert.equal(addMonths('2027-02-28T10:00:00.000Z',12),'2028-02-28T10:00:00.000Z');
 assert.equal(addMonths('2028-02-29T10:00:00.000Z',12),'2029-02-28T10:00:00.000Z');
 const now='2027-01-01T00:00:00.000Z',yes={retain:true,months:12,policyVersion:'draft'};
 assert.equal(config.retentionApproved,false);
 assert.equal(retentionDecision(yes,true,now).decision,'not_offered');
 config.retentionApproved=true;
 try{
  assert.equal(retentionDecision(yes,true,now).expiresAt,'2028-01-01T00:00:00.000Z');
  assert.equal(retentionDecision(yes,false,now).decision,'not_offered');
  assert.equal(retentionDecision(undefined,true,now).decision,'declined');
  assert.throws(()=>retentionDecision({...yes,policyVersion:'other'},true,now),{publicCode:'RETENTION_TERMS_CHANGED'});
 }finally{config.retentionApproved=false;}
 const row={candidateRecords:['a'],eraseAt:'2028-01-01T00:00:00.000Z',candidateId:'X'};
 assert.equal(settled(row,now).status,'retained');
 assert.equal(settled({...row,trash:[{id:'t'}]},now).status,'follow_up');
 assert.equal(settled(row,'2028-01-02T00:00:00.000Z').status,'follow_up');
 assert.deepEqual(settled({...row,candidateRecords:[]},now),{status:'done',dueAt:null,candidateId:'',candidateRecords:[],previousIds:[]});
});
