const {fetchAllRecords,createRecords,updateRecord}=require('./teable/teableService');
const {teableRequest}=require('./teable/teableHttp');
const {getFirebaseAdmin}=require('../middleware/auth');
const viewId=process.env.TEABLE_BLOGS_VIEW_ID||'viw3a5UAbOysWb4gMeB';
const feed='https://voltare.substack.com/feed';
const POST_URL=/^https:\/\/voltare\.substack\.com\/p\/[a-z0-9_-]+$/i;
const MAX_POSTS=20, FRESH_MS=600000, RETRY_MS=30000, MIN_REFRESH_MS=60000;
let cached=[],fetchedAt=0,failed=false,nextTry=0,discovered,checkAt=0;

const decode=text=>text.replace(/&#(x?)([0-9a-f]+);/gi,(whole,hex,code)=>{
  const n=parseInt(code,hex?16:10);
  return n>0&&n<=0x10ffff?String.fromCodePoint(n):whole;
}).replace(/&apos;/g,"'").replace(/&quot;/g,'"').replace(/&lt;/g,'<').replace(/&gt;/g,'>').replace(/&nbsp;/g,' ').replace(/&amp;/g,'&');

function readFeed(xml){
 const result=[];
 for(const [,item] of xml.matchAll(/<item>([\s\S]*?)<\/item>/gi)){
   const field=name=>{
     const raw=item.split('<'+name+'>')[1]?.split('</'+name+'>')[0]||'';
     return decode(raw.replace(/<!\[CDATA\[|\]\]>/g,'').replace(/<[^>]*>/g,' ')).replace(/\s+/g,' ').trim();
   };
   const url=field('link'),title=field('title');
   if(!title||!POST_URL.test(url))continue;
   const image=decode(item.match(/<enclosure\b[^>]*?\burl="([^"]+)"[^>]*\btype="image\//i)?.[1]||'');
   const time=Date.parse(field('pubDate'));
   // Substack puts "By: Name" in the description when a post has no subtitle.
   const description=field('description');
   const byline=description.match(/^By:?\s+(.{2,80})$/i)?.[1];
   result.push({title,url,body:byline?'':description.slice(0,240),external:true,
     coverUrl:/^https:\/\/substackcdn\.com\//.test(image)?image:null,
     publishedAt:Number.isNaN(time)?null:new Date(time).toISOString(),author:byline||field('dc:creator')||null});
   if(result.length>=MAX_POSTS)break;
 }
 return result;
}
/** Keeps serving the last good copy when Substack cannot be reached. */
async function articles({refresh=false}={}){
 const now=Date.now();
 if(now>=nextTry||(refresh&&!failed&&now-fetchedAt>=MIN_REFRESH_MS)){
   try{
     const r=await fetch(feed,{signal:AbortSignal.timeout(6000),headers:{Accept:'application/rss+xml'}});
     const xml=r.ok?await r.text():'';
     if(!/<rss[\s>]/i.test(xml))throw new Error('Feed unavailable');
     cached=readFeed(xml);
     fetchedAt=now;failed=false;nextTry=now+FRESH_MS;
   }catch{failed=true;nextTry=now+RETRY_MS;}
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
async function list({refresh=false}={}){
 return require('./cache').read('blogs',[process.env.TEABLE_TABLE_BLOGS||'tblaMUYwqZsneaXslMn',viewId,'v2'],require('../config/env').config.blogsCacheTtl,
  ()=>listSource({refresh}),{
  // Pulling to refresh may skip the shared copy, but never more than once a minute.
  refresh:refresh&&Date.now()-fetchedAt>=MIN_REFRESH_MS,
  valid:value=>value&&Array.isArray(value.items)&&typeof value.source==='string'
 });
}
async function savedPosts(){
 const id=await table();
 const [legacy,records]=await Promise.all([
   posts().orderBy('createdAt','desc').limit(50).get(),
   id?fetchAllRecords(id,{viewId,pageSize:100,forceRefresh:true}):[]
 ]);
 const local=records.filter(x=>x.fields.Published===true&&x.fields.Label)
 .map(x=>({id:x.id,title:x.fields.Label,body:x.fields.Body||'',publishedAt:x.fields['Published At']||x.createdTime||null,
   url:POST_URL.test(x.fields.URL||'')?x.fields.URL:null}));
 const previous=legacy.docs.map(d=>({id:'legacy_'+d.id,title:d.data().title,body:d.data().body,publishedAt:d.data().createdAt||null}));
 return {items:[...local,...previous],source:id?'Teable':'Firestore'};
}
/**
 * Substack posts plus everything published from the app before, newest first.
 * An older app article that is also on Substack is shown once, with the
 * picture and date from Substack. Either source can fail without hiding the other.
 */
async function listSource({refresh=false}={}){
 const [external,saved]=await Promise.all([articles({refresh}),savedPosts().catch(error=>error)]);
 const savedFailed=saved instanceof Error||!saved?.items;
 if(savedFailed&&(failed&&!external.length))throw saved;
 const local=savedFailed?[]:saved.items;
 const feedByUrl=new Map(external.map(e=>[e.url,e]));
 const linked=new Set(local.map(l=>l.url).filter(Boolean));
 const items=[...local.map(l=>{
   const post=feedByUrl.get(l.url);
   return post?{...l,coverUrl:post.coverUrl,author:post.author,publishedAt:post.publishedAt||l.publishedAt}:l;
 }),...external.filter(e=>!linked.has(e.url))]
   .sort((a,b)=>String(b.publishedAt||'').localeCompare(String(a.publishedAt||'')));
 return {items,source:savedFailed?'Substack':saved.source,
   substack:{available:!failed,updatedAt:fetchedAt?new Date(fetchedAt).toISOString():null}};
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
