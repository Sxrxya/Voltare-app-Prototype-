const test=require('node:test');
const assert=require('node:assert/strict');
const vm=require('node:vm');
const fs=require('node:fs');
const path=require('node:path');
const {createCache}=require('../src/services/cache');
const {config}=require('../src/config/env');

function remoteStore(){
  const data=new Map();
  let online=true;
  return {data,setOnline:v=>online=v,
    async get(key){return online?{ok:true,value:data.get(key)||null}:{ok:false};},
    async set(key,value){if(online)data.set(key,value);return {ok:online};},
    async invalidate(key){if(online)data.set(key,String(Math.random()));return online;}
  };
}
test('cache hit, expiry, parameter isolation and caller mutations',async()=>{
  let now=0,calls=0;
  const cache=createCache({now:()=>now});
  const source=async()=>({items:[++calls]});
  const first=await cache.read('jobs',{page:1,search:'a'},2,source);
  first.items.push('mutation');
  assert.deepEqual(await cache.read('jobs',{page:1,search:'a'},2,source),{items:[1]});
  await cache.read('jobs',{page:2,search:'a'},2,source);
  await cache.read('jobs',{page:1,search:'b'},2,source);
  await cache.read('jobs',{page:1,search:'a',status:'Open'},2,source);
  assert.equal(calls,4);
  now=2001;
  await cache.read('jobs',{page:1,search:'a'},2,source);
  assert.equal(calls,5);
});
test('20 simultaneous misses require one source request; refresh bypasses cache',async()=>{
  const cache=createCache();let calls=0;
  const source=async()=>{calls++;await new Promise(r=>setTimeout(r,10));return ['confirmed'];};
  await Promise.all(Array.from({length:20},()=>cache.read('jobs',[],60,source)));
  assert.equal(calls,1);
  await cache.read('jobs',[],60,source,{refresh:true});
  assert.equal(calls,2);
});
test('failed or invalid sources never become cached successes',async()=>{
  const cache=createCache();let calls=0;
  for(let n=0;n<2;n++)await assert.rejects(()=>cache.read('jobs',[],60,async()=>{calls++;throw Error('upstream');}));
  assert.equal(calls,2);
  await assert.rejects(()=>cache.read('jobs',[],60,async()=>null,{valid:Array.isArray}));
});
test('shared hit, malformed JSON, failed reads/writes, fallback and group invalidation',async()=>{
  const remote=remoteStore();let calls=0;
  const source=async()=>[++calls];
  const one=createCache({remote}),two=createCache({remote});
  await one.read('jobs',[],60,source);
  assert.deepEqual(await two.read('jobs',[],60,source),[1]);
  const key=[...remote.data.keys()].find(k=>k.includes(':jobs:initial:'));
  remote.data.set(key,'invalid JSON');
  assert.deepEqual(await two.read('jobs',[],60,source),[2]);
  remote.setOnline(false);
  await one.invalidate('jobs');
  assert.deepEqual(await one.read('jobs',[],60,source),[3]);
  assert.deepEqual(await one.read('jobs',[],60,source),[3]);
  remote.setOnline(true);
  await two.read('blogs',[],60,source);
  await one.invalidate('jobs');
  assert.deepEqual(await two.read('jobs',[],60,source),[5]);
  assert.deepEqual(await two.read('blogs',[],60,source),[4]);
  remote.set=async()=>({ok:false});
  assert.deepEqual(await two.read('roles',[],60,source),[6]);
});
test('invalidation during an in-flight fill cannot repopulate the active generation',async()=>{
  const remote=remoteStore(),one=createCache({remote}),two=createCache({remote});
  let finish,started;
  const start=new Promise(r=>started=r);
  const old=one.read('jobs',[],60,()=>{started();return new Promise(r=>finish=r);});
  await start;
  await two.invalidate('jobs');
  finish(['old']);await old;
  assert.deepEqual(await two.read('jobs',[],60,async()=>['new']),['new']);
  assert.deepEqual(await one.read('jobs',[],60,async()=>['unexpected']),['new']);
});

function wixHarness(){
  const cache=createCache();let calls=0,fail=false;
  const rows=[{_id:'job1',job_title:'Original'}];
  const module={exports:{}};
  const request=async(url,options)=>{
    calls++;
    const method=options?.method;
    if(fail)return {ok:false,status:503};
    if(method==='PUT')rows[0]={...rows[0],...JSON.parse(options.body).dataItem.data};
    if(method==='DELETE')rows.splice(0,1);
    if(method==='POST'&&!url.endsWith('/query'))rows.push({_id:'job2',...JSON.parse(options.body).dataItem.data});
    return {ok:true,json:async()=>url.endsWith('/query')?{dataItems:rows.map(data=>({data})),pagingMetadata:{hasNext:false}}:
      {dataItem:{data:method==='POST'?rows.at(-1):rows[0]}}};
  };
  vm.runInNewContext(fs.readFileSync(path.join(__dirname,'../src/services/wixClient.js'),'utf8'),{
    module,exports:module.exports,require:id=>id==='./cache'?cache:{config},fetch:request,AbortSignal,URL,URLSearchParams,
  });
  return {...module.exports,calls:()=>calls,fail:v=>fail=v};
}
test('Wix listing/detail hits, successful writes invalidate and failed writes retain cache',async()=>{
  const wix=wixHarness();
  await wix.queryAllJobs();await wix.queryAllJobs();assert.equal(wix.calls(),1);
  await wix.getJobItemById('job1');await wix.getJobItemById('job1');assert.equal(wix.calls(),2);
  await wix.updateJobItem('job1',{job_title:'Changed'});
  assert.equal((await wix.queryAllJobs())[0].job_title,'Changed');
  assert.equal((await wix.getJobItemById('job1')).job_title,'Changed');
  const before=wix.calls();wix.fail(true);
  await assert.rejects(()=>wix.updateJobItem('job1',{}));
  await wix.queryAllJobs();assert.equal(wix.calls(),before+1);
  wix.fail(false);await wix.insertJobItem({job_title:'New'});
  assert.equal((await wix.queryAllJobs()).length,2);
  await wix.deleteJobItem('job1');assert.equal((await wix.queryAllJobs()).length,1);
});
