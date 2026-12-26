const {randomUUID} = require('node:crypto');
const {createClient} = require('redis');
const {config} = require('../config/env');

function createRedis({url=config.redisUrl,clientFactory=createClient,timeout=config.redisCommandTimeoutMs,log=console.info}={}) {
  let client, flushing, stopping=false, failedAt=0, retryAt=0;
  const pending = new Map();
  const event = name => log(JSON.stringify({event:'redis_'+name}));
  async function command(fn) {
    if (!client?.isReady || stopping) return {ok:false};
    let timer;
    const active=client, deadline=new Error('Cache command deadline.');
    try {
      const value=await Promise.race([
        fn(active.withCommandOptions({abortSignal:AbortSignal.timeout(timeout)})),
        new Promise((_,reject)=>{timer=setTimeout(()=>reject(deadline),timeout);})
      ]);
      return {ok:true,value};
    } catch(error) {
      if(error===deadline){
        retryAt=Date.now()+5000;
        if(client===active)client=undefined;
        if(active.isOpen)active.destroy();
      }
      if(Date.now()-failedAt>30000){event('command_failed');failedAt=Date.now();}
      return {ok:false};
    } finally {clearTimeout(timer);}
  }
  function start() {
    if(!url||client||stopping||Date.now()<retryAt)return;
    try {
      client=clientFactory({url,disableOfflineQueue:true,socket:{connectTimeout:config.redisConnectTimeoutMs,
        reconnectStrategy:attempt=>stopping?false:Math.min(250*2**Math.min(attempt,5),10000)+Math.floor(Math.random()*100)}});
      client.on('error',()=>{if(Date.now()-failedAt>30000){event('unavailable');failedAt=Date.now();}});
      client.on('ready',()=>{event('ready');});
      client.on('reconnecting',()=>{if(Date.now()-failedAt>30000){event('reconnecting');failedAt=Date.now();}});
      client.connect().catch(()=>event('connect_failed'));
    } catch { retryAt=Date.now()+30000;event('configuration_failed'); }
  }
  async function flushPending() {
    while(pending.size){
      const [key,value]=pending.entries().next().value;
      const result=await command(c=>c.set(key,value));
      if(!result.ok)return false;
      if(pending.get(key)===value)pending.delete(key);
    }
    return true;
  }
  function flush(){
    if(!flushing)flushing=flushPending().finally(()=>{flushing=null;});
    return flushing;
  }
  async function get(key) {
    start();
    if(!await flush())return {ok:false};
    return command(c=>c.get(key));
  }
  async function generation(key){
    const current=await get(key);
    if(!current.ok||current.value)return current;
    const created=await command(c=>c.set(key,randomUUID(),{NX:true}));
    if(!created.ok)return {ok:false};
    const initialized=await get(key);
    return initialized.ok&&initialized.value?initialized:{ok:false};
  }
  async function set(key,value,ttl){return command(c=>c.set(key,value,{EX:ttl}));}
  async function invalidate(key){pending.set(key,randomUUID());start();return flush();}
  async function close(){
    stopping=true;
    if(!client?.isOpen)return;
    try{await Promise.race([client.close(),new Promise(resolve=>setTimeout(resolve,timeout).unref())]);}
    finally{if(client.isOpen)client.destroy();}
  }
  return {start,get,set,generation,invalidate,close};
}
module.exports = {...createRedis(),createRedis};
