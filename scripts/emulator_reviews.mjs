// firebase emulators:exec --project demo-elver --only auth,firestore "node scripts/emulator_reviews.mjs"
import assert from 'node:assert/strict';
const project = 'demo-elver';
const auth = process.env.FIREBASE_AUTH_EMULATOR_HOST;
const db = process.env.FIRESTORE_EMULATOR_HOST;
for (const host of [auth,db]) assert.match(host, /^(localhost|127\.0\.0\.1):\d+$/);
assert.equal(process.env.GCLOUD_PROJECT,project);
const root = 'projects/'+project+'/databases/(default)/documents';
async function user(){
  const res = await fetch('http://'+auth+'/identitytoolkit.googleapis.com/v1/accounts:signUp?key=demo',{
    method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({returnSecureToken:true})
  });
  assert.equal(res.status,200);
  return res.json();
}
const [owner,applicant,other] = await Promise.all([user(),user(),user()]);
const id = 'listing_'+applicant.localId;
async function write(path,data,actor,expected=200){
  const fields = Object.fromEntries(Object.entries(data).map(([k,v])=>[k,
    typeof v==='string'?{stringValue:v}:typeof v==='boolean'?{booleanValue:v}:{integerValue:String(v)}]));
  const write={update:{name:root+'/'+path,fields}};
  if(actor && !path.includes("/savedSearches/")) write.updateTransforms=[{fieldPath:'createdAt',setToServerValue:'REQUEST_TIME'}];
  const response=await fetch('http://'+db+'/v1/'+root+':commit',{
    method:'POST',headers:{Authorization:'Bearer '+(actor?.idToken??'owner'),'Content-Type':'application/json'},
    body:JSON.stringify({writes:[write]})
  });
  assert.equal(response.status,expected,path+' '+await response.text());
}
let seq=0;
const notify=(actor,to,stars,status,listingId='listing')=>write(
  'users/'+to.localId+'/notifications/review'+(++seq),
  {type:'help_completed',actorId:actor.localId,actorName:'Demo',listingId,
    applicationId:id,listingTitle:'Bike',stars,read:false},actor,status);
const seed=status=>write('applications/'+id,{status,ownerId:owner.localId,applicantId:applicant.localId,requestId:'listing'});
await seed('active');
await notify(owner,applicant,0,403);
await seed('completed');
await notify(owner,applicant,0,200);
await notify(applicant,owner,0,200);
await notify(owner,other,0,403);
await notify(other,applicant,0,403);
await notify(owner,applicant,0,403,'another');
await notify(owner,applicant,4,403);
await write('ratings/'+id+'_'+owner.localId,{stars:4,fromUid:owner.localId,toUid:applicant.localId});
await notify(owner,applicant,4,200);
await notify(owner,applicant,5,403);
await write('users/'+applicant.localId+'/blocks/'+owner.localId,{blocked:true});
await notify(owner,applicant,0,403);
console.log('10 completion notification checks passed');

async function history(actor,field,uid,expected){
  const res=await fetch('http://'+db+'/v1/'+root+':runQuery',{
    method:'POST',headers:{Authorization:'Bearer '+actor.idToken,'Content-Type':'application/json'},
    body:JSON.stringify({structuredQuery:{from:[{collectionId:'ratings'}],limit:200,
      where:{fieldFilter:{field:{fieldPath:field},op:'EQUAL',value:{stringValue:uid}}}}})
  });
  assert.equal(res.status,expected);
  if(expected===200) assert.equal((await res.json()).filter(row=>row.document).length,1);
}
await history(owner,'fromUid',owner.localId,200);
await history(applicant,'toUid',applicant.localId,200);
await history(other,'fromUid',owner.localId,403);
await history(other,'toUid',applicant.localId,403);
console.log('4 review history query checks passed');

const savedPath = 'users/'+owner.localId+'/savedSearches/topic';
const date = new Date().toISOString();
const basic = {query:'',category:'all',kind:'all',createdAt:date,lastCheckedAt:date};
const local = {...basic,topic:'bike',city:'Eindhoven',country:'NL'};
await write(savedPath,basic,owner);
await write(savedPath,local,owner);
await write(savedPath,local,other,403);
await write(savedPath,{...local,topic:'invalid'},owner,403);
await write(savedPath,{...local,city:''},owner,403);
await write(savedPath,{...basic,city:'Eindhoven'},owner,403);
await write(savedPath,{...local,country:'invalid'},owner,403);
await write('requests/bike',{ownerId:other.localId,status:'open'});
const alert={type:'saved_search_match',actorId:owner.localId,actorName:'',listingId:'bike',
  applicationId:'',listingTitle:'Bike',stars:0,read:false};
await write('users/'+owner.localId+'/notifications/ss_listing_bike',alert,owner);
await write('users/'+applicant.localId+'/notifications/ss_listing_bike',alert,owner,403);
await write(savedPath,{...local,lastCheckedId:'listing_5'},owner);
await write(savedPath,{...local,lastCheckedId:''},owner);
await write(savedPath,{...local,lastCheckedId:'x'.repeat(201)},owner,403);
await write(savedPath,{...local,lastCheckedId:123},owner,403);
console.log('13 saved search checks passed');
