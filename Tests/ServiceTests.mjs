import test from 'node:test';
import assert from 'node:assert/strict';
import {makeServer, prepare, catalog, decode} from '../Server/server.mjs';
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
  assert.deepEqual(JSON.parse(body.input).history,messages);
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
