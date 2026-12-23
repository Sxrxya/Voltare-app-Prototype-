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
