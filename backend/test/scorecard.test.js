const test=require('node:test');
const assert=require('node:assert/strict');
const {scorecard,reviewDate}=require('../src/services/scorecard');
test('reference assessment keeps the three scales distinct',()=>{
 const r=scorecard({Leadership:5,Professionalism:5.5,Aptitude:6.5,Reasoning:6.67,Communication:6.5,Skills:8.75,'Role Fit':6.17,Academic:8.5,Experience:6,Projects:5.5,'Final Score':75.73,'Assessment Score (Max 40)':36.68,'Overall Score':65.09});
 assert.deepEqual([r.core,r.test,r.aggregate,r.composite,r.final],[30.17,45.85,76.02,69.84,75.73]);
});
test('missing scores are not zero',()=>{assert.equal(scorecard({Leadership:0}).aggregate,null);});
test('three calendar months clamp to leap day',()=>assert.equal(reviewDate('2023-11-30T10:00:00Z'),'2024-02-29T10:00:00.000Z'));
test('candidate formula uses a normalized four-character suffix and optional defaults',()=>{
 const {formula}=require('../src/services/identity');
 assert.equal(formula({year:'2026',type:'TEST',degree:'B.Tech',roll:' 123t103 '}),'2026-TEST-NA-B.Tech-NA-T103');
 assert.equal(formula({year:'2026',type:'TEST',cycle:'B1',degree:'BE',department:'CSE',roll:'21CS0042'}),'2026-TEST-B1-BE-CSE-0042');
});
test('admin VCI rows store Overall Score as the ten-competency sum, separate from Final Score',()=>{
 const {reportFields}=require('../src/routes/vci');
 const scores={Leadership:5,Professionalism:5.5,Aptitude:6.5,Reasoning:6.67,Communication:6.5,Skills:8.75,'Role Fit':6.17,Academic:8.5,Experience:6,Projects:5.5};
 const row=reportFields('2026-IND-B1-BTK-NA-9999',{scores,assessment:36.68,warnings:''});
 assert.equal(row['Overall Score'],65.09);
 assert.equal(row['Final Score'],75.73);
 assert.equal(row['Unique ID'],'2026-IND-B1-BTK-NA-9999');
 assert.equal(row['Report Status'],'Generated');
 assert.ok(!('Interview Total' in row) && !('Screening Total' in row) && !('Data Warnings' in row));
});
test('an ID is built from the sign-up answers, exactly as Teable builds it',()=>{
 const {independentDefaults,formula,degreeCode}=require('../src/services/identity');
 const answers={fullName:'Asha R',phone:'9876543210',collegeName:'KL University',degree:'  B.Tech ',department:'CSE - AI',graduationYear:2027,registrationNumber:'2100-03-0042'};
 const d=independentDefaults(answers,new Date('2026-08-01T00:00:00Z'));
 assert.deepEqual(d,{year:'2026',type:'IND',cycle:'B1',degree:'B.Tech',department:'CSE AI',roll:'2100-03-0042'});
 assert.equal(formula(d),'2026-IND-B1-B.Tech-CSE AI-0042');
 assert.equal(formula(independentDefaults({...answers,registrationNumber:'21/CS/7'},new Date('2026-03-01T00:00:00Z'))),'2026-IND-B2-B.Tech-CSE AI-1CS7','no separator can reach the ID');
 for(const key of Object.keys(answers))assert.equal(independentDefaults({...answers,[key]:''}),null,key+' is required');
 assert.equal(degreeCode('B.tech'),degreeCode('B.Tech'));
});
test('sign-up answers are checked and explained',()=>{
 const {detailsSchema,missingDetails,detailsState}=require('../src/services/candidateDetails');
 const good={fullName:'Asha R',phone:'+91 98765 43210',collegeName:'KL University',degree:'B.Tech',department:'CSE',graduationYear:2027,registrationNumber:'2100030042'};
 assert.ok(detailsSchema.safeParse(good).success);
 for(const [key,value,text] of [['registrationNumber','NIL','registration'],['registrationNumber','ABCD','registration'],['phone','12345','phone'],['department',' ','department'],['graduationYear',undefined,'graduation']]){
  const r=detailsSchema.safeParse({...good,[key]:value}); assert.ok(!r.success,key); assert.match(r.error.issues[0].message,new RegExp(text));
 }
 assert.ok(!detailsSchema.safeParse({...good,role:'superAdmin'}).success);
 assert.deepEqual(missingDetails({...good,registrationNumber:''}),['registrationNumber']);
 assert.equal(detailsState({fullName:'Old account'}).detailsRequired,true); assert.equal(detailsState(good).detailsRequired,false);
});
test('the activity log names what changed and leaves the rest out',()=>{
 const {changesBetween}=require('../src/services/adminStore');
 assert.deepEqual(changesBetween({title:'Job title',place:'Location',text:'Description'},{title:'QA',place:'Chennai',text:'a'},{title:'QA Lead',place:'Chennai',text:'b'.repeat(900)}).map(c=>[c.label,c.from,c.to.length]),
  [['Job title','QA',7],['Description','a',300]]);
});
