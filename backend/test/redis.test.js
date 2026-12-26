const test=require('node:test');
const assert=require('node:assert/strict');
const {EventEmitter}=require('node:events');
const {createRedis}=require('../src/services/redis');

function harness(){
  let factoryCalls=0;
  const data=new Map(),events=[];
  const client=new EventEmitter();
  client.isReady=false;client.isOpen=false;
  client.withCommandOptions=()=>client;
  client.connect=async()=>{client.isOpen=true;client.isReady=true;client.emit('ready');};
  client.get=async key=>data.get(key)||null;
  client.set=async(key,value)=>{data.set(key,value);return 'OK';};
  client.close=async()=>{client.isOpen=false;client.isReady=false;};
  client.destroy=()=>{client.isOpen=false;};
  const remote=createRedis({url:'redis://secret.invalid',log:e=>events.push(e),clientFactory:()=>{factoryCalls++;return client;}});
  return {client,data,events,remote,factories:()=>factoryCalls};
}
test('optional Redis, connection reuse, error redaction, recovery and graceful cleanup',async()=>{
  let called=false;
  const off=createRedis({url:'',clientFactory:()=>{called=true;}});
  assert.equal((await off.get('key')).ok,false);assert.equal(called,false);
  const h=harness();
  assert.equal((await h.remote.get('key')).ok,true);
  await h.remote.set('key','value',30);
  assert.equal((await h.remote.get('key')).value,'value');assert.equal(h.factories(),1);
  h.client.emit('error',Error('redis://password@server'));
  h.client.isReady=false;
  await h.remote.invalidate('version');
  assert.equal((await h.remote.get('key')).ok,false);
  h.client.isReady=true;h.client.emit('ready');
  await h.remote.get('key');assert.ok(h.data.has('version'));
  assert.equal(h.events.join('').includes('password'),false);
  h.client.get=async()=>{throw Error('secret');};
  assert.equal((await h.remote.get('key')).ok,false);
  await h.remote.close();assert.equal(h.client.isOpen,false);
});
test('Redis reconnect policy is bounded and offline commands are disabled',async()=>{
  let options;
  const h=harness();
  const remote=createRedis({url:'redis://example',clientFactory:o=>{options=o;return h.client;},log:()=>{}});
  remote.start();
  assert.equal(options.disableOfflineQueue,true);
  assert.ok(options.socket.reconnectStrategy(100)<=10100);
  await remote.close();
  assert.equal(options.socket.reconnectStrategy(1),false);
});
