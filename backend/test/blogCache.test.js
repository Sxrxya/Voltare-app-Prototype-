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

test('Substack and earlier articles are merged by date, and either source can fail alone',async()=>{
  let xml='',teableDown=false,down=false,now=1e12,reads=0;
  const item=(slug,day)=>`<item><title>${slug}</title><link>https://voltare.substack.com/p/${slug}</link><pubDate>2026-10-${day}T00:00:00Z</pubDate><enclosure url="https://substackcdn.com/${slug}.png" type="image/png"/></item>`;
  xml='<rss>'+item('new','20')+item('both','05')+'</rss>';
  const query={orderBy(){return this;},limit(){return this;},get:async()=>({docs:[{id:'old',data:()=>({title:'Legacy',body:'Text',createdAt:'2026-01-01'})}]})};
  const module={exports:{}};
  class Clock extends Date{static now(){return now;}}
  vm.runInNewContext(fs.readFileSync(path.join(__dirname,'../src/services/blogs.js'),'utf8'),{
    module,exports:module.exports,process:{env:{}},Date:Clock,AbortSignal,Error,
    fetch:async()=>{reads++;if(down)throw Error('offline');return {ok:true,text:async()=>xml};},
    require:id=>({'./cache':{read:(g,p,t,source)=>source()},'../config/env':{config:{blogsCacheTtl:120}},
      './teable/teableService':{fetchAllRecords:async()=>{if(teableDown)throw Error('teable');return [
        {id:'t1',fields:{Label:'Both',Body:'Saved',Published:true,'Published At':'2026-10-06',URL:'https://voltare.substack.com/p/both'}},
        {id:'t2',fields:{Label:'App only',Body:'Saved',Published:true,'Published At':'2026-10-10'}}];}},
      './teable/teableHttp':{teableRequest:async()=>['Label','Body','Published','Published At'].map(name=>({name}))},
      '../middleware/auth':{getFirebaseAdmin:()=>({firestore:()=>({collection:()=>query})})}})[id]
  });
  const {list}=module.exports;
  const all=await list();
  assert.deepEqual([...all.items.map(i=>i.title)],['new','App only','Both','Legacy']);
  assert.equal(all.items[2].coverUrl,'https://substackcdn.com/both.png');assert.equal(all.substack.available,true);
  teableDown=true;
  assert.deepEqual([...(await list()).items.map(i=>i.title)],['new','both'],'Teable being down does not hide Substack');
  teableDown=false;down=true;now+=700000;
  const stale=await list();
  assert.equal(stale.items.length,4,'the last good copy is kept');assert.equal(stale.substack.available,false);
  down=false;const before=reads;await list({refresh:true});assert.equal(reads,before,'a failed feed is not hammered');
  now+=31000;assert.equal((await list()).substack.available,true);
  const again=reads;now+=5000;await list({refresh:true});assert.equal(reads,again,'refresh is limited to once a minute');
  now+=60000;await list({refresh:true});assert.equal(reads,again+1);
});
