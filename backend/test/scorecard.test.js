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
test('new IND identities keep the degree as typed and leave specialization blank',()=>{
 const {independentDefaults,formula,degreeCode}=require('../src/services/identity');
 const d=independentDefaults({degree:'  B.Tech '},new Date('2026-08-01T00:00:00Z'));
 assert.deepEqual([d.type,d.cycle,d.degree,d.specialization],['IND','B1','B.Tech','']);
 assert.equal(formula({...d,roll:'0042'}),'2026-IND-B1-B.Tech-NA-0042');
 assert.equal(degreeCode('B.tech'),degreeCode('B.Tech'));
});
