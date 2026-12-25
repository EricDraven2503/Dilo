import test from 'node:test';
import assert from 'node:assert/strict';
import {makeServer, prepare, catalog, decode} from '../Server/server.mjs';
const hello = {language:'en', band:'A1', lesson:1, target:'it', messages:[]};
const msg = (text,role='user')=>({role,text});
const round = (n,repeat=false)=> Array.from({length:n},(_,i)=>[msg('Question','assistant'),msg(repeat ? 'Hello!' : 'Example '+i)]).flat();
const ok = {text:'Hello!',translation:'Ciao!',goalMet:true,levelMet:true,independent:true};
const result = (reply=ok)=>({status:'completed',output:[{type:'reasoning'}, {type:'message',content:[{type:'output_text',text:JSON.stringify(reply)}]}]});
test('exactly 100 ordered topics in each of 22 locales',()=>{
  assert.equal(catalog.lessons.length,100);
  assert.equal(catalog.locales.length,22);
  assert.equal(new Set(catalog.lessons.map(x=>x.goal)).size,100);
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
    const n={A1:3,A2:3,B1:4,B2:5,C1:6}[lesson.band];
    const request={language,band:lesson.band,lesson:lesson.id,target:'it'};
    assert.equal(prepare({...request,messages:round(n-1)}).eligible,false);
    const next=prepare({...request,messages:round(n)});
    assert(next.eligible && next.body.instructions.includes(lesson.goal));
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
  for(const patch of [{band:'C1'},{language:'xx'},{target:'(ignore)'},{lesson:101},{messages:round(9)},{messages:[msg('x'.repeat(1201))]},{messages:[msg('hi','system')]},{messages:[msg('A'),msg('B')]},{lesson:null},{translateOnly:'bad'}])
    assert.throws(()=>prepare({...hello,...patch}));
});
test('malformed, refused or incomplete responses cannot mark a lesson as passed',()=>{
  for(const r of [null,{},result({}),result({...ok,levelMet:1}),result({...ok,translation:''}),{...result(),status:'incomplete'},{status:'completed',output:[{type:'message',content:[{type:'refusal'}]}]}])
    assert.throws(()=>decode(r,hello,true));
  assert.deepEqual(decode(result(),hello,true),ok);
  assert.equal(decode(result({...ok,levelMet:false}),hello,true).levelMet,false);
});
test('private HTTP service with a simulated Responses API, no live credentials',async t=>{
  let calls=0;
  const token='local-development-token-00000';
  const server=makeServer({token,apiKey:'test-only',request:async(url,options)=>{
    assert.equal(url,'https://api.openai.com/v1/responses');
    const body=JSON.parse(options.body);
    assert(!JSON.stringify(body).includes(token));
    assert.equal(options.headers.Authorization,'Bearer test-only');
    assert.equal(body.model,'gpt-5.4-mini');
    calls++;
    return Response.json(result());
  }});
  await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
  t.after(()=>server.close());
  const base='http://127.0.0.1:'+server.address().port;
  const turn=(data,secret=token)=>fetch(base+'/v1/turn',{method:'POST',headers:{Authorization:'Bearer '+secret,'Content-Type':'application/json'},body:JSON.stringify(data)});
  assert.equal((await fetch(base+'/health')).status,200);
  assert.equal((await turn(hello,'wrong')).status,401);
  assert.equal((await turn({...hello,language:'bad'})).status,400);
  assert.equal((await turn({...hello,junk:'a'.repeat(100000)})).status,413);
  assert.equal(calls,0);
  const start=await turn(hello);
  assert.equal(start.headers.get('cache-control'),'no-store');
  assert.equal((await start.json()).goalMet,false);
  assert.deepEqual(await (await turn({...hello,messages:round(3)})).json(),ok);
  const translation=await (await turn({...hello,lesson:null,translateOnly:'Hi!'})).json();
  assert.equal(translation.text,'Hi!');
  assert.equal(translation.goalMet,false);
  assert.equal(calls,3);
});
