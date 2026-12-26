// Exercises the installed node-redis client over a real TCP connection to a
// local RESP fixture. No production endpoint or credential is used.
const test=require('node:test');
const assert=require('node:assert/strict');
const net=require('node:net');
const {createRedis}=require('../src/services/redis');
const {createCache}=require('../src/services/cache');

test('installed Redis client connects, expires entries, invalidates and times out safely',async t=>{
  let now=0,ready;
  const readyEvent=new Promise(resolve=>ready=resolve);
  const data=new Map(),sockets=new Set();
  const server=net.createServer(socket=>{
    sockets.add(socket);socket.on('close',()=>sockets.delete(socket));
    let input=Buffer.alloc(0);
    socket.on('data',chunk=>{
      input=Buffer.concat([input,chunk]);
      while(input.length){
        const end=input.indexOf('\r\n');if(end<0)return;
        const count=Number(input.subarray(1,end).toString());
        let pos=end+2;const args=[];
        for(let i=0;i<count;i++){
          const line=input.indexOf('\r\n',pos);if(line<0)return;
          const length=Number(input.subarray(pos+1,line).toString());
          if(input.length<line+2+length+2)return;
          args.push(input.subarray(line+2,line+2+length).toString());
          pos=line+2+length+2;
        }
        input=input.subarray(pos);
        const [name,key,value,...rest]=args;
        if(name==='GET'){
          if(key==='stall')continue;
          const entry=data.get(key),v=entry&&entry.expiry>now?entry.value:null;
          socket.write(v==null?'$-1\r\n':`$${Buffer.byteLength(v)}\r\n${v}\r\n`);
        }else if(name==='SET'){
          data.set(key,{value,expiry:rest[0]==='EX'?now+Number(rest[1])*1000:Infinity});socket.write('+OK\r\n');
        }else{socket.write('+OK\r\n');}
      }
    });
  });
  await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
  const remote=createRedis({url:`redis://127.0.0.1:${server.address().port}`,timeout:100,
    log:line=>{if(line.includes('redis_ready'))ready();}});
  t.after(async()=>{await remote.close();for(const socket of sockets)socket.destroy();await new Promise(resolve=>server.close(resolve));});
  remote.start();
  await Promise.race([readyEvent,new Promise((_,reject)=>setTimeout(()=>reject(Error('Redis fixture did not connect')),3000).unref())]);
  await remote.set('expiring','value',1);
  assert.equal((await remote.get('expiring')).value,'value');
  now=1001;assert.equal((await remote.get('expiring')).value,null);
  let calls=0;
  const one=createCache({remote}),two=createCache({remote}),source=async()=>[++calls];
  await one.read('jobs',[],60,source);
  assert.deepEqual(await two.read('jobs',[],60,source),[1]);
  await one.invalidate('jobs');
  assert.deepEqual(await two.read('jobs',[],60,source),[2]);
  const generationKey=[...data.keys()].find(key=>key.endsWith(':jobs:generation'));
  data.delete(generationKey);
  assert.deepEqual(await two.read('jobs',[],60,source),[3]);
  assert.equal((await remote.get('stall')).ok,false);
});
