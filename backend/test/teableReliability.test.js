const test=require('node:test');
const assert=require('node:assert/strict');
process.env.TEABLE_API_TOKEN ||= 'teable_test';
process.env.TEABLE_BASE_URL ||= 'https://teable.invalid';
const {teableRequest}=require('../src/services/teable/teableHttp');
const ok=body=>new Response(JSON.stringify(body),{status:200,headers:{'content-type':'application/json'}});
const limited=()=>new Response('',{status:429,headers:{'retry-after':'0'}});

test('reads retry 429 responses and then succeed',async(t)=>{
  let calls=0;
  t.mock.method(global,'fetch',async()=>(++calls<3?limited():ok({ok:true})));
  assert.deepEqual(await teableRequest('/x',{retries:0}),{ok:true});
  assert.equal(calls,3);
});
test('a timed-out POST is never retried (it may already be applied)',async(t)=>{
  let calls=0;
  t.mock.method(global,'fetch',async()=>{calls++;throw Object.assign(new Error('t'),{name:'TimeoutError'});});
  await assert.rejects(teableRequest('/x',{method:'POST',body:{},retries:2}),{code:'TIMEOUT'});
  assert.equal(calls,1);
});
test('concurrent requests are bounded and every slot is released',async(t)=>{
  let active=0,peak=0;
  t.mock.method(global,'fetch',async()=>{active++;peak=Math.max(peak,active);await new Promise(r=>setTimeout(r,5));active--;return ok({});});
  await Promise.all(Array.from({length:20},()=>teableRequest('/x')));
  assert.ok(peak<=4,'peak '+peak);
  await Promise.all(Array.from({length:8},()=>teableRequest('/x')));
});
test('fetchAllRecords never asks Teable for more than 100 rows per page',async(t)=>{
  const {fetchAllRecords}=require('../src/services/teable/teableService');
  const takes=[];
  t.mock.method(global,'fetch',async(url)=>{const take=Number(new URL(url).searchParams.get('take'));takes.push(take);
    return ok({records:takes.length<3?Array.from({length:take},(_,i)=>({id:'r'+takes.length+'_'+i,fields:{}})):[]});});
  const rows=await fetchAllRecords('tblX',{pageSize:200,forceRefresh:true});
  assert.equal(rows.length,200);
  assert.ok(takes.every(n=>n===100));
});
