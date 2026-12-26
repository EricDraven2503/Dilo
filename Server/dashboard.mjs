import { createServer } from 'node:http';
import { randomBytes } from 'node:crypto';
import { chatGPT } from './chatgpt.mjs';
import { storage } from './storage.mjs';

const escape = value => String(value).replaceAll('&','&amp;').replaceAll('<','&lt;')
  .replaceAll('>','&gt;').replaceAll('"','&quot;').replaceAll("'",'&#39;');
const loopback = '127.0.0.1';

function layout(content) {
  return `<!doctype html><html lang="it"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
  <title>Dilo · Tutor personale</title><style>
  :root{color-scheme:dark;font:17px/1.52 system-ui;background:#121212;color:white}
  body{margin:8vh auto;padding:0 1.4rem;max-width:34rem}h1{font-size:2.5rem;letter-spacing:-.06em;margin:.25em 0}
  h2{font-size:1.1rem;margin:.2em 0}p,li,small{color:#ccc}section{background:#202020;border-radius:22px;padding:1.5rem;margin:1rem 0}
  a{color:white;text-underline-offset:4px}button,select{cursor:pointer;border:0;border-radius:28px;background:#fff;color:#121212;
  padding:.75rem 1.35rem;font:600 .95rem system-ui;margin:.25rem 0;max-width:100%}select,.alt{background:#363636;color:white}
  form{margin:.55rem 0}code{overflow-wrap:anywhere;background:#333;display:block;padding:.8rem;border-radius:10px;user-select:all}
  details{margin:1rem 0}summary{cursor:pointer}dialog{max-width:25rem;border:1px solid #555;border-radius:22px;padding:1.65rem}
  dialog::backdrop{background:#000c}small{letter-spacing:.1em}strong{overflow-wrap:anywhere}</style>
  <main><small>DILO  /  TUTOR PERSONALE</small><h1>ChatGPT</h1>${content}
  <p><a href="https://chatgpt.com/settings/usage" target="_blank" rel="noreferrer">Gestisci l’utilizzo su ChatGPT</a></p>
  </main></html>`;
}

// Keep account management on a separate, loopback-only port. No iPhone token
// or upstream credential is ever accepted as a dashboard login.
export function dashboard({state, save, client}) {
  const csrf = randomBytes(32).toString('hex');
  let busy = false;
  const form = (action,label,fields='',style='') =>
    `<form method="post" action="/${action}"><input type="hidden" name="csrf" value="${csrf}">${fields}<button class="${style}">${label}</button></form>`;
  const label = p => escape((p.email || 'Account') + ' · ' + (state.profiles.indexOf(p)+1));
  const notice = {
    refused:'Accesso annullato, scaduto o non autorizzato. Controlla che il tuo piano consenta a Dilo di usare ChatGPT e riprova.',
    error:'Operazione non riuscita. Controlla la connessione e riprova.',
    revoked:'Disconnessione completata. Per ricollegare l’iPhone servirà un nuovo codice Dilo.',
    local:'Sessione rimossa dal computer. Revoca online non confermata. Scollega Dilo nelle impostazioni di ChatGPT.',
    quota:'Limite del piano raggiunto. Controlla l’utilizzo in ChatGPT e riprova più tardi.'
  };
  async function home(message) {
    const profile = client.account();
    let content = Object.hasOwn(notice, message) ? '<p role="alert">' + notice[message] + '</p>' : '';
    if (client.authorized(profile)) {
      let chooser = '';
      try {
        const list = await client.models(profile);
        const selected = list.find(i => i.slug === profile.model) ?? list.find(i => i.slug.includes('mini')) ?? list[0];
        const options = list.map(item =>
          `<option value="${escape(item.slug)}"${item === selected ? ' selected' : ''}>${escape(item.display_name)}</option>`).join('');
        chooser = form('model','Applica',`<label>Modello <select name="model">${options}</select></label> `,'alt');
      } catch (e) {
        chooser = `<p>${e.statusCode === 429 ? notice.quota : 'Modelli non disponibili. Verifica il piano o ripeti l’accesso.'}</p>`;
      }
      content += `<section><h2>Piano ChatGPT in uso</h2><strong>${label(profile)}</strong>${chooser}
        <p>In Dilo apri Impostazioni → Tutor IA e attiva il server privato. Inserisci l’indirizzo HTTPS del servizio sulla porta locale 8787 e il codice qui sotto.</p>
        <details><summary>Mostra codice Dilo</summary><code>${escape(profile.pairing)}</code>
        <p>Il codice dà accesso al tutor e consuma la quota del tuo piano. Conservalo solo sul tuo iPhone.</p></details>
        ${form('logout','Disconnetti','','alt')}</section>`;
      if (!profile.welcomed) {
        content += `<dialog open><h2>ChatGPT è collegato</h2><p>Le richieste idonee di Dilo usano il tuo piano o saldo crediti ChatGPT. Puoi controllare i consumi nelle impostazioni di ChatGPT.</p>${form('welcome','Ho capito')}</dialog>`;
      }
    }
    content += `<section><h2>${state.profiles.length ? 'Account sul computer' : 'Collega il tuo account'}</h2>
      <p>Usa la quota del tuo piano ChatGPT Plus o Pro idoneo per conversare e tradurre. Per continuare autorizza l’uso del piano. Dilo non richiede una chiave a pagamento.</p>`;
    for (const [i,p] of state.profiles.entries()) {
      const select = `<input type="hidden" name="index" value="${i}">`;
      content += form('login','Continua con ' + label(p),select,'alt');
      if (p !== profile && p.session) content += form('logout','Disconnetti ' + label(p),select,'alt');
    }
    return content + (state.profiles.length ? '<p>Aggiungi un altro account</p>' : '') +
      form('login','Continue with ChatGPT') + '</section>';
  }
  const web = createServer({requestTimeout:15000,headersTimeout:10000},async (req,res) => {
    const host = loopback + ':' + web.address().port;
    const base = 'http://' + host;
    res.setHeader('Cache-Control','no-store');
    res.setHeader('Content-Security-Policy',"default-src 'none'; style-src 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'");
    res.setHeader('Referrer-Policy','same-origin');
    res.setHeader('X-Content-Type-Options','nosniff');
    const finish = (status, text = '') => { res.writeHead(status,{'Content-Type':'text/html; charset=utf-8'}); res.end(text); };
    const redirect = path => { res.writeHead(303,{Location:path}); res.end(); };
    if (req.headers.host !== host || !req.url.startsWith('/') || req.url.startsWith('//')) return finish(403);
    const {pathname, searchParams} = new URL(req.url,base);
    if (busy) return finish(409,layout('<p>Operazione in corso. <a href="/">Riprova</a></p>'));
    busy = true;
    try {
      if (req.method === 'GET' && pathname === '/') return finish(200,layout(await home(searchParams.get('message'))));
      if (req.method === 'GET' && pathname === '/auth/callback') {
        try { await client.callback(searchParams); return redirect('/'); }
        catch { return redirect('/?message=refused'); }
      }
      if (req.method !== 'POST' || req.headers.origin !== base ||
          !req.headers['content-type']?.startsWith('application/x-www-form-urlencoded')) return finish(403);
      let raw = '';
      for await (const data of req) {
        raw += data;
        if (raw.length > 2048) return finish(413);
      }
      const fields = new URLSearchParams(raw);
      if (fields.get('csrf') !== csrf) return finish(403);
      const selected = fields.has('index') ? state.profiles[Number(fields.get('index'))] : undefined;
      const profile = client.account();
      if (fields.has('index') && !selected) return finish(400);
      if (pathname === '/login') return redirect(await client.authorize(base+'/auth/callback',selected));
      if (pathname === '/logout') {
        const confirmed = await client.signOut(selected ?? profile);
        return redirect('/?message='+(confirmed ? 'revoked' : 'local'));
      }
      if (!client.authorized(profile)) return finish(403);
      if (pathname === '/model') {
        const slug = fields.get('model');
        if (!(await client.models(profile)).some(m => m.slug === slug)) return finish(400);
        profile.model = slug;
      } else if (pathname === '/welcome') profile.welcomed = true;
      else return finish(404);
      save();
      redirect('/');
    } catch { redirect('/?message=error'); }
    finally { busy = false; }
  });
  return web;
}

export async function start(makeServer) {
  // Bind before loading the account to prevent another instance racing token rotation.
  const host = process.env.DILO_CONTAINER === '1' ? '0.0.0.0' : loopback;
  let client;
  const service = makeServer({account:() => client?.account(),respond:(...args) => client.respond(...args)});
  await new Promise((ok,fail) => service.once('error',fail).listen(8787,host,ok));
  try {
    const store = storage();
    client = chatGPT(store);
    const panel = dashboard({...store,client});
    await new Promise((ok,fail) => panel.once('error',fail).listen(8788,host,ok));
    console.log('Dilo · Apri sul computer http://127.0.0.1:8788/ · Per il tutor iPhone usa HTTPS sulla porta locale 8787.');
  } catch (error) { service.close(); throw error; }
}
