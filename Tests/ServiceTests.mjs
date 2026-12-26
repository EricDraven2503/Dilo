import test from 'node:test';
import assert from 'node:assert/strict';
import {makeServer, prepare, catalog, decode} from '../Server/server.mjs';
import {chatGPT, emptyState, completedResponse} from '../Server/chatgpt.mjs';
import {dashboard} from '../Server/dashboard.mjs';
import {storage} from '../Server/storage.mjs';
import {generateKeyPairSync, sign, createHash} from 'node:crypto';
import {mkdtempSync, rmSync, readFileSync} from 'node:fs';
import {join} from 'node:path';
import {tmpdir} from 'node:os';
const hello = {language:'en', band:'A1', lesson:1, target:'it', messages:[]};
const msg = (text,role='user')=>({role,text});
const round = (n,repeat=false)=> Array.from({length:n},(_,i)=>[msg('Question','assistant'),msg(repeat ? 'Hello!' : 'Example '+i)]).flat();
const ok = {text:'Well done!',translation:'Ottimo!',firstMet:true,secondMet:true,thirdMet:true,levelMet:true,independent:true,focus:0};
const passed = {text:ok.text,translation:ok.translation,goalMet:true,levelMet:true,independent:true,evidence:[1,2,3],focus:0};
const result = (reply=ok)=>({status:'completed',output:[{type:'reasoning'}, {type:'message',content:[{type:'output_text',text:JSON.stringify(reply)}]}]});
test('exactly 100 ordered topics in each of 22 locales',()=>{
  assert.equal(catalog.lessons.length,100);
  assert.equal(catalog.locales.length,22);
  assert.equal(new Set(catalog.lessons.map(x=>x.goal)).size,100);
  assert.equal(new Set(catalog.lessons.map(x=>x.scene)).size,100);
  for (const plan of catalog.lessons) {
    assert.equal(plan.steps.length,3);
    assert.equal(new Set(plan.steps.map(s=>s.skill)).size,3);
    for(const {cue,skill} of plan.steps) {
      assert(skill.trim().length > 4);
      for(const id of ['en','ru','zh-Hans','yue','ja','it']) assert(catalog.cues[cue][id].trim());
    }
  }
  for (let i=0;i<100;i++) {
    assert.equal(catalog.lessons[i].band,['A1','A2','B1','B2','C1'][Math.floor(i/20)]);
    assert.equal(catalog.lessons[i].id,i+1);
  }
  for(const loc of catalog.locales){
    assert.equal(new Set(loc.titles).size,100);
    assert.deepEqual(Object.keys(loc.words),Object.keys(catalog.locales[0].words));
    assert([...loc.titles,...Object.values(loc.words)].every(s=>s.trim()));
  }
});
test('all language and level combinations have a real goal and an evidence threshold',()=>{
  for(const language of ['en','ru','zh-Hans','yue','ja']) for(const lesson of catalog.lessons) {
    const n={A1:1,A2:2,B1:3,B2:4,C1:5}[lesson.band];
    const request={language,band:lesson.band,lesson:lesson.id,target:'it'};
    assert.equal(prepare({...request,messages:round(n-1)}).eligible,false);
    const next=prepare({...request,messages:round(n)});
    assert(next.eligible && next.body.instructions.includes(lesson.goal));
    assert(next.body.instructions.includes(lesson.scene));
    for(const step of lesson.steps) assert(next.body.instructions.includes(step.skill));
    assert.equal(next.body.store,false);
    assert.equal(next.body.text.format.strict,true);
    if(language==='yue')assert.match(next.body.instructions,/colloquial Hong Kong Cantonese/);
  }
});
test('opening, repeated answers, translation and free conversation cannot grant credit',()=>{
  for(const req of [hello, {...hello,messages:round(5,true)}, {...hello,lesson:null,messages:round(6)}, {...hello,lesson:null,translateOnly:'Hello'}]){
    const {eligible}=prepare(req);
    assert.equal(eligible,false);
    assert.equal(decode(result(),req,eligible).goalMet,false);
  }
});
test('invalid combinations and oversized requests are rejected',()=>{
  for(const patch of [{band:'C1'},{language:'xx'},{target:'(ignore)'},{lesson:101},{messages:round(9)},{messages:[msg('x'.repeat(1201))]},{messages:[msg('hi','system')]},{messages:[msg('A'),msg('B')]},{lesson:null},{translateOnly:'bad'},
      {covered:[1]},{messages:round(2),covered:[1,1]},{messages:round(2),covered:[4]},{messages:round(2),lastFocus:7},{messages:round(2),stalls:15}])
    assert.throws(()=>prepare({...hello,...patch}));
});
test('malformed, refused or incomplete responses cannot mark a lesson as passed',()=>{
  for(const r of [null,{},result({}),result({...ok,focus:-1}),result({...ok,firstMet:'yes'}),result({...ok,levelMet:1}),result({...ok,translation:''}),{...result(),status:'incomplete'},{status:'completed',output:[{type:'message',content:[{type:'refusal'}]}]}])
    assert.throws(()=>decode(r,hello,true));
  assert.deepEqual(decode(result(),{...hello,messages:round(3)},true),passed);
  assert.equal(decode(result({...ok,levelMet:false}),hello,true).levelMet,false);
});
test('the HTTP service exposes only the paired tutor, never the control panel',async t=>{
  let calls=0;
  const token='local-development-token-00000';
  const profile={pairing:token};
  const server=makeServer({account:()=>profile,respond:async(account,body)=>{
    assert.equal(account,profile);
    assert(!JSON.stringify(body).includes(token));
    assert.equal(body.stream,true);
    calls++;
    return result();
  }});
  await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
  t.after(()=>server.close());
  const base='http://127.0.0.1:'+server.address().port;
  const turn=(data,secret=token)=>fetch(base+'/v1/turn',{method:'POST',headers:{Authorization:'Bearer '+secret,'Content-Type':'application/json'},body:JSON.stringify(data)});
  assert.equal((await fetch(base+'/health')).status,200);
  assert.equal((await fetch(base+'/')).status,404);
  assert.equal((await fetch(base+'/auth/callback')).status,404);
  assert.equal((await turn(hello,'wrong')).status,401);
  assert.equal((await turn({...hello,language:'bad'})).status,400);
  assert.equal((await turn({...hello,junk:'a'.repeat(100000)})).status,413);
  assert.equal(calls,0);
  const start=await turn(hello);
  assert.equal(start.headers.get('cache-control'),'no-store');
  assert.equal((await start.json()).goalMet,false);
  assert.deepEqual(await (await turn({...hello,messages:round(3)})).json(),passed);
  const translation=await (await turn({...hello,lesson:null,translateOnly:'Hi!'})).json();
  assert.equal(translation.text,'Hi!');
  assert.equal(translation.goalMet,false);
  assert.equal(calls,3);
});

test('remember earlier skills, avoid reinterviewing learners and never reward repetition',()=>{
  const answer = 'My name is Luca.';
  const messages = [msg("What's your name?",'assistant'),msg(answer),msg('Nice to meet you!','assistant'),msg('MY NAME IS LUCA!')];
  const input = {...hello,messages,covered:[1],lastFocus:2,stalls:1};
  const {body,eligible} = prepare(input);
  assert.equal(eligible,false);
  assert.match(body.instructions,/1\. DONE: give a name/);
  assert.match(body.instructions,/Switch tactics/);
  assert.deepEqual(JSON.parse(body.input[0].content).history,messages);
  assert.equal(decode(result(),input,eligible).goalMet,false);
  const progress = {...hello,covered:[1,2],messages:round(3)};
  const current = decode(result({...ok, firstMet:false,secondMet:false}),progress,prepare(progress).eligible);
  assert.deepEqual(current.evidence,[3]);
  assert.equal(current.goalMet,true);
  assert.equal(decode(result({...ok,thirdMet:false}),progress,true).goalMet,false);
  const short = {...hello,messages:[msg('Hello!','assistant'),msg("Hi, I'm Mia. And you?")]};
  assert.equal(prepare(short).eligible,true);
  assert.equal(decode(result({...ok,firstMet:false}),short,true).goalMet,false);
  const echo = {...hello,messages:[msg("What's your name?",'assistant'),msg('What is your name?')]};
  assert.equal(prepare(echo).eligible,false);
});
test('translation and free conversation stay separate from the role-play',()=>{
  for (const next of [{...hello,lesson:null,messages:round(4)},{...hello,lesson:null,translateOnly:'Hello'}]) {
    const {body,eligible} = prepare(next);
    assert(!body.instructions.includes(catalog.lessons[0].scene));
    const reply=decode(result(),next,eligible);
    assert.deepEqual(reply.evidence,[]);
    assert.equal(reply.goalMet,false);
    assert.equal(reply.focus,0);
  }
});

test('expression help uses the interface language, never the translation target or grading',()=>{
  const input={language:'ja',band:'B1',explainIn:'it',messages:[msg('Dimmi come si dice buonasera')]};
  const {body,eligible}=prepare(input);
  assert.equal(eligible,false);
  assert.match(body.instructions,/Italian/);
  assert.match(body.instructions,/Japanese/);
  assert.equal(body.text.format.name,'dilo_help');
  for (const loc of catalog.locales) {
    assert(prepare({...input,explainIn:loc.id}).body.instructions.includes(loc.modelName));
  }
  const aside = decode(result({explanation:'È un saluto serale.',example:'こんばんは',...ok}),input,true);
  assert.equal(aside.example,'こんばんは');
  assert.equal(aside.goalMet,false);
  assert.equal(aside.translation,'');
  assert.throws(()=>decode(result(),input,false));
  for(const patch of [{target:'en'},{lesson:41},{translateOnly:'hi'},{explainIn:'unknown'},{messages:round(1)}]) {
    assert.throws(()=>prepare({...input,...patch}));
  }
});

const sse = (...events) => new Response(events.map(event=>'data: '+JSON.stringify(event)+'\r\n\r\n').join(''),{
  headers:{'Content-Type':'text/event-stream; charset=utf-8'}
});
test('only a completed event counts, including limits that arrive midstream',async()=>{
  const delta={type:'response.output_text.delta',delta:'{}'};
  for (const event of [delta,{type:'response.incomplete'},{type:'error'},{type:'response.completed'}]) {
    await assert.rejects(completedResponse(sse(delta,event)),{statusCode:502});
  }
  for(const [code,statusCode] of [['subscription_sharing_usage_limit_exceeded',429],['subscription_sharing_usage_unavailable',503]]) {
    await assert.rejects(completedResponse(sse(delta,{type:'response.failed',response:{error:{code}}})),{statusCode});
  }
  await assert.rejects(completedResponse(Response.json({}, {status:401})),{statusCode:503});
  assert.deepEqual(await completedResponse(sse(delta,{type:'response.completed',response:result()})),result());
});

const issuer='https://auth.openai.com';
const resource='https://api.openai.com/v1';
const callback='http://127.0.0.1:8788/auth/callback';
const {privateKey,publicKey}=generateKeyPairSync('rsa',{modulusLength:2048});
function mockIdentity(claims) {
  const encode=value=>Buffer.from(JSON.stringify(value)).toString('base64url');
  const data=encode({alg:'RS256',kid:'test'})+'.'+encode(claims);
  return data+'.'+sign('sha256',Buffer.from(data),privateKey).toString('base64url');
}
function fixture() {
  const state=emptyState();
  const f={state,issued:'oaiapp_demo',scope:'openid profile email offline_access resource.invoke chatgpt.tokens.use.direct',
    saved:0,refreshes:0,exchanges:0,requests:0,claims:{},revoked:false};
  const save=()=>{ f.saved++; };
  const request=async(url,init)=>{
    assert.equal(init.redirect,'error');
    if (String(url)===issuer+'/.well-known/openid-configuration') return Response.json({issuer,
      authorization_endpoint:issuer+'/api/accounts/authorize',token_endpoint:issuer+'/api/accounts/oauth/token',
      jwks_uri:issuer+'/jwks',revocation_endpoint:issuer+'/revoke'});
    if (String(url)===issuer+'/jwks') return Response.json({keys:[{...publicKey.export({format:'jwk'}),kid:'test',alg:'RS256'}]});
    if (String(url)===issuer+'/revoke') {
      assert.equal(init.body.get('token_type_hint'),'refresh_token');
      assert.equal(init.body.get('token'),'renewed');
      f.revoked=true;
      return new Response(null,{status:200});
    }
    if (String(url)===issuer+'/api/accounts/oauth/token') {
      const fields=init.body;
      assert.equal(fields.get('client_id'),f.issued);
      assert.equal(fields.get('resource'),resource);
      assert.equal(fields.has('client_secret'),false);
      if(fields.get('grant_type')==='refresh_token') {
        assert.equal(fields.get('refresh_token'),'renew');
        assert(!fields.has('scope'));
        f.refreshes++;
        return Response.json({access_token:'second',refresh_token:'renewed',expires_in:3600,token_type:'Bearer'});
      }
      assert.equal(fields.get('grant_type'),'authorization_code');
      assert.equal(fields.get('redirect_uri'),f.query.get('redirect_uri'));
      assert.equal(createHash('sha256').update(fields.get('code_verifier')).digest('base64url'),f.query.get('code_challenge'));
      f.exchanges++;
      const now=Math.floor(Date.now()/1000);
      const claims={iss:issuer,sub:'member',email:'tester@example.invalid',aud:f.issued,
        iat:now,exp:now+3600,nonce:f.query.get('nonce'),...f.claims};
      return Response.json({id_token:mockIdentity(claims),access_token:'first',refresh_token:'renew',
        scope:f.scope,expires_in:3600,token_type:'Bearer'});
    }
    assert.equal(init.headers.Authorization,'Bearer '+state.profiles[0].session.access);
    if(url===resource+'/models') return Response.json({models:[
      {slug:'hidden-mini',visibility:'hidden',display_name:'Hidden'},
      {slug:'visible-mini',visibility:'list',display_name:'Tutor'}
    ]});
    assert.equal(url,resource+'/responses');
    const body=JSON.parse(init.body);
    assert.equal(body.stream,true);
    assert.equal(body.store,false);
    assert.equal(body.model,'visible-mini');
    assert(!init.body.includes(state.profiles[0].pairing));
    f.requests++;
    return sse({type:'response.completed',response:result()});
  };
  const client=chatGPT({state,save,request});
  const begin=async profile=>{
    const url=new URL(await client.authorize(callback,profile));
    assert.equal(url.origin,issuer);
    const q=f.query=url.searchParams;
    assert.equal(q.get('ext_agent_host_id'),state.host);
    assert.match(state.host,/^urn:uuid:/);
    assert.equal(q.get('code_challenge_method'),'S256');
    assert.equal(q.get('client_id'),profile?.client ?? 'dynamic_agent_client');
    assert.equal(q.get('agent_name_hint'),profile ? null : 'Dilo');
    assert.equal(q.get('scope'),f.scope);
    return new URLSearchParams({code:'test-code',client_id:f.issued,state:q.get('state')});
  };
  return Object.assign(f,{client,begin,save});
}
test('registration, nonce, PKCE, signed identity, protected refresh, reauthorization and logout',async()=>{
  const f=fixture(), {client}=f;
  const query=await f.begin();
  const tampered=new URLSearchParams(query);
  tampered.set('state','wrong');
  await assert.rejects(client.callback(tampered));
  assert.equal(f.exchanges,0);
  await client.callback(query);
  await assert.rejects(client.callback(query));
  const account=client.account();
  assert.equal(account.subject,'member');
  assert(client.authorized(account));
  assert.match(account.pairing,/^Dilo-[A-Za-z0-9_-]{43}$/);
  const pairing=account.pairing;
  const again=await f.begin(account);
  again.delete('client_id');
  await client.callback(again);
  assert.equal(client.account().pairing,pairing);
  const wrong=await f.begin(account);
  wrong.set('client_id','other');
  await assert.rejects(client.callback(wrong));
  assert.equal(f.exchanges,2);
  account.session.expires=1;
  const {body}=prepare(hello);
  await Promise.all([1,2,3].map(()=>client.respond(account,body)));
  assert.equal(f.refreshes,1);
  assert.equal(f.requests,3);
  assert.equal(account.session.renew,'renewed');
  assert(await client.signOut(account));
  assert(f.revoked);
  assert(!client.account() && !account.session && !account.pairing);
  await assert.rejects(client.respond(account,body));
  assert.equal(f.requests,3);
});
test('denial, invalid identity and missing plan grant fail closed',async()=>{
  for(const reason of ['error','nonce','aud','exp','scope','client']) {
    const f=fixture();
    const query=await f.begin();
    if (reason==='error') query.set('error','access_denied');
    else if (reason==='client') query.delete('client_id');
    else if (reason==='scope') f.scope='openid profile email';
    else f.claims[reason]=reason==='exp'?1:'invalid';
    await assert.rejects(f.client.callback(query));
    assert(!f.client.authorized(f.client.account()));
    await assert.rejects(f.client.respond(f.client.account(),prepare(hello).body));
    assert.equal(f.requests,0);
  }
});
test('local panel accepts only its own origin and never displays ChatGPT credentials',async t=>{
  const f=fixture();
  const panel=dashboard(f);
  await new Promise(resolve=>panel.listen(0,'127.0.0.1',resolve));
  t.after(()=>panel.close());
  const base='http://127.0.0.1:'+panel.address().port;
  const html=await (await fetch(base)).text();
  assert.match(html,/Continue with ChatGPT/);
  const csrf=html.match(/name="csrf" value="(\w+)"/)[1];
  const login=(origin,value)=>fetch(base+'/login',{method:'POST',redirect:'manual',
    headers:{Origin:origin},body:new URLSearchParams({csrf:value})});
  assert.equal((await login('https://other.invalid',csrf)).status,403);
  assert.equal((await login(base,'wrong')).status,403);
  const response=await login(base,csrf);
  assert.equal(response.status,303);
  f.query=new URL(response.headers.get('location')).searchParams;
  assert.equal(f.query.get('redirect_uri'),base+'/auth/callback');
  const query=new URLSearchParams({code:'one',client_id:f.issued,state:f.query.get('state')});
  const page=await fetch(base+'/auth/callback?'+query);
  assert.equal(page.url,base+'/');
  const connected=await page.text();
  assert(connected.includes(f.client.account().pairing));
  assert.match(connected,/Piano ChatGPT in uso/);
  assert(!connected.includes('access_token') && !connected.includes('refresh_token') && !connected.includes('oaiapp_demo'));
});
test('host and pairing code survive restart in a private test folder',t=>{
  const folder=mkdtempSync(join(tmpdir(),'dilo-fixture-'));
  t.after(()=>rmSync(folder,{recursive:true,force:true}));
  const store=storage(folder);
  store.state.profiles.push({pairing:'test-only-pairing'});
  store.save();
  assert.deepEqual(storage(folder).state,store.state);
  if(process.platform==='win32') assert(!readFileSync(join(folder,'account.dat')).includes('test-only-pairing'));
});
