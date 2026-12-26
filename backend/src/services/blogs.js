const {fetchAllRecords,createRecords,updateRecord}=require('./teable/teableService');
const {teableRequest}=require('./teable/teableHttp');
const {getFirebaseAdmin}=require('../middleware/auth');
const viewId=process.env.TEABLE_BLOGS_VIEW_ID||'viw3a5UAbOysWb4gMeB';
const feed='https://voltare.substack.com/feed';
let cached=[],expires=0,discovered,checkAt=0;

function readFeed(xml){
 const result=[];
 for(const [,item] of xml.matchAll(/<item>([\s\S]*?)<\/item>/gi)){
   const field=name=>{
     const raw=item.split('<'+name+'>')[1]?.split('</'+name+'>')[0]||'';
     return raw.replace(/<!\[CDATA\[|\]\]>/g,'').replace(/<[^>]*>/g,' ').replace(/&amp;/g,'&').replace(/&#39;|&apos;/g,"'").replace(/&quot;/g,'"').replace(/\s+/g,' ').trim();
   };
   const url=field('link'),title=field('title');
   if(title&&/^https:\/\/voltare\.substack\.com\/p\/[a-z0-9_-]+$/i.test(url))
     result.push({title,url,body:field('description').slice(0,240),external:true});
   if(result.length>=12)break;
 }
 return result;
}
async function articles(){
 if(Date.now()>=expires){
   try{
     const r=await fetch(feed,{signal:AbortSignal.timeout(4500)});
     if(!r.ok)throw new Error('Feed unavailable');
     cached=readFeed(await r.text());
     expires=Date.now()+600000;
   }catch{expires=Date.now()+30000;}
 }
 return cached;
}
async function table(){
 if(Date.now()>=checkAt){
   const id=process.env.TEABLE_TABLE_BLOGS||'tblaMUYwqZsneaXslMn';
   const fields=await teableRequest('/table/'+encodeURIComponent(id)+'/field');
   discovered=['Label','Body','Published','Published At'].every(name=>fields.some(f=>f.name===name))?id:null;
   checkAt=Date.now()+60000;
 }
 return discovered;
}
const posts=()=>getFirebaseAdmin().firestore().collection('careerBlogs');
async function list(){
 return require('./cache').read('blogs',[process.env.TEABLE_TABLE_BLOGS||'tblaMUYwqZsneaXslMn',viewId],require('../config/env').config.blogsCacheTtl,listSource,{
  valid:value=>value&&Array.isArray(value.items)&&typeof value.source==='string'
 });
}
async function listSource(){
 const id=await table();
 const [legacy,external,records]=await Promise.all([
   posts().orderBy('createdAt','desc').limit(50).get(),articles(),
   id?fetchAllRecords(id,{viewId,pageSize:100,forceRefresh:true}):[]
 ]);
 const local=records.filter(x=>x.fields.Published===true&&x.fields.Label)
 .sort((a,b)=>String(b.fields['Published At']).localeCompare(String(a.fields['Published At'])))
 .map(x=>({id:x.id,title:x.fields.Label,body:x.fields.Body||'',
   url:/^https:\/\/voltare\.substack\.com\/p\/[a-z0-9_-]+$/i.test(x.fields.URL||'')?x.fields.URL:null}));
 const previous=legacy.docs.map(d=>({id:'legacy_'+d.id,title:d.data().title,body:d.data().body}));
 return {items:[...local,...previous,...external.filter(e=>!local.some(l=>l.url===e.url))],source:id?'Teable':'Firestore'};
}
async function publish(post,actor){
 const id=await table();
 const now=new Date().toISOString();
 if(!id){
   const saved=await posts().add({...post,createdAt:now});
   await require('./cache').invalidate('blogs');
   return {id:saved.id};
 }
 const [record]=await createRecords(id,[{Label:post.title,Body:post.body,Published:true,'Published At':now}],{actor,typecast:false});
 await require('./cache').invalidate('blogs');
 return {id:record.id};
}
async function remove(recordId,actor){
 const id=await table();
 if(recordId.startsWith('legacy_'))await posts().doc(recordId.slice(7)).delete();
 else if(id)await updateRecord(id,recordId,{Published:false},{actor,typecast:false});
 else throw new Error('Blog table unavailable');
 await require('./cache').invalidate('blogs');
 return {removed:true};
}
module.exports={list,publish,remove,readFeed,articles};
