const test=require('node:test');
const assert=require('node:assert/strict');
const vm=require('node:vm');
const fs=require('node:fs');
const path=require('node:path');
const {createCache}=require('../src/services/cache');

test('published blog reads are cached and successful publish/hide operations invalidate',async()=>{
  const cache=createCache();let reads=0,firestoreReads=0,fail=false;
  const records=[{id:'one',fields:{Label:'First',Body:'Article',Published:true,'Published At':'2026-01-01'}}];
  const query={orderBy(){return this;},limit(){return this;},async get(){firestoreReads++;return {docs:[]};}};
  const teable={
    fetchAllRecords:async()=>{reads++;return structuredClone(records);},
    createRecords:async(id,[fields])=>{if(fail)throw Error('write failed');const row={id:'two',fields};records.push(row);return [row];},
    updateRecord:async(id,key,patch)=>{if(fail)throw Error('write failed');Object.assign(records.find(r=>r.id===key).fields,patch);},
  };
  const module={exports:{}};
  vm.runInNewContext(fs.readFileSync(path.join(__dirname,'../src/services/blogs.js'),'utf8'),{
    module,exports:module.exports,process:{env:{}},Date,AbortSignal,
    fetch:async()=>({ok:true,text:async()=>'<rss></rss>'}),
    require:id=>{
      if(id==='./cache')return cache;
      if(id==='../config/env')return {config:{blogsCacheTtl:120}};
      if(id==='./teable/teableService')return teable;
      if(id==='./teable/teableHttp')return {teableRequest:async()=>['Label','Body','Published','Published At'].map(name=>({name}))};
      if(id==='../middleware/auth')return {getFirebaseAdmin:()=>({firestore:()=>({collection:()=>query})})};
      throw Error(id);
    }
  });
  const blogs=module.exports;
  await blogs.list();await blogs.list();assert.equal(reads,1);assert.equal(firestoreReads,1);
  await blogs.publish({title:'Second',body:'New'},{});
  assert.equal((await blogs.list()).items.length,2);assert.equal(reads,2);
  fail=true;await assert.rejects(()=>blogs.remove('one',{}));
  assert.equal((await blogs.list()).items.length,2);assert.equal(reads,2);
  fail=false;await blogs.remove('one',{});
  assert.equal((await blogs.list()).items.length,1);assert.equal(reads,3);
});
