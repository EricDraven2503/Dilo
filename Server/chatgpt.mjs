import { createHash, randomBytes, randomUUID } from 'node:crypto';
import { createRemoteJWKSet, customFetch, jwtVerify } from 'jose';
import { Readable } from 'node:stream';
import { createInterface } from 'node:readline';
import { setTimeout as wait } from 'node:timers/promises';

const issuer = 'https://auth.openai.com';
const resource = 'https://api.openai.com/v1';
const registration = 'dynamic_agent_client';
const direct = 'chatgpt.tokens.use.direct';
const random = () => randomBytes(32).toString('base64url');
const fail = (statusCode = 503) => { throw Object.assign(new Error('ChatGPT unavailable'), {statusCode}); };
const granted = scope => typeof scope === 'string' && scope.split(/\s+/).includes(direct);
export const emptyState = () => ({host:'urn:uuid:' + randomUUID(), profiles:[], active:null});

function errorStatus(code, status) {
  if (code === 'subscription_sharing_usage_unavailable') return 503;
  if (code === 'subscription_sharing_usage_limit_exceeded' || status === 429) return 429;
  return status === 401 || status === 403 ? 503 : 502;
}

// Never accept an unfinished stream, even if a complete-looking JSON delta arrived.
export async function completedResponse(response) {
  if (!response.ok) {
    const body = await response.json().catch(() => null);
    fail(errorStatus(body?.error?.code, response.status));
  }
  if (!response.body || !response.headers.get('content-type')?.startsWith('text/event-stream')) fail(502);
  const source = Readable.fromWeb(response.body);
  const lines = createInterface({input:source, crlfDelay:Infinity});
  let data = [], size = 0;
  try {
    for await (const line of lines) {
      size += line.length;
      if (size > 2_000_000) fail(502);
      if (line.startsWith('data:')) data.push(line.slice(5).trimStart());
      if (line !== '' || !data.length) continue;
      const raw = data.join('\n');
      data = [];
      if (raw === '[DONE]') break;
      const event = JSON.parse(raw);
      if (event.type === 'response.completed' && event.response?.status === 'completed') return event.response;
      if (['response.failed','response.incomplete','error'].includes(event.type)) {
        fail(errorStatus(event.response?.error?.code ?? event.error?.code ?? event.code));
      }
    }
    fail(502);
  } finally {
    lines.close();
    source.destroy();
  }
}

export function chatGPT({state, save, request = fetch}) {
  let pending, discovery, keys;
  const refreshes = new Map();
  const catalog = new Map();
  const active = () => state.profiles.find(p => p.client === state.active);
  const authorized = profile => !!profile?.session && granted(profile.session.scope);
  const remote = (url, init = {}) => request(url, {
    signal:AbortSignal.timeout(12000), ...init, redirect:'error'
  });

  async function configuration() {
    if (discovery) return discovery;
    const response = await remote(issuer + '/.well-known/openid-configuration');
    if (!response.ok) fail();
    const config = await response.json();
    if (config.issuer !== issuer) fail();
    for (const key of ['jwks_uri','revocation_endpoint','token_endpoint','authorization_endpoint']) {
      if (key === 'revocation_endpoint' && !config[key]) continue;
      const url = new URL(config[key]);
      if (url.origin !== issuer || url.username || url.password) fail();
    }
    keys = createRemoteJWKSet(new URL(config.jwks_uri), {[customFetch]:remote});
    discovery = config;
    return config;
  }

  async function authorize(redirect, profile) {
    const config = await configuration();
    const verifier = random(), nonce = random(), stateKey = random();
    pending = {redirect, profile, verifier, nonce, stateKey, until:Date.now() + 600000};
    const url = new URL(config.authorization_endpoint);
    url.search = new URLSearchParams({
      client_id: profile?.client ?? registration,
      ...(profile ? {} : {agent_name_hint:'Dilo'}),
      ext_agent_host_id:state.host, response_type:'code', redirect_uri:redirect,
      scope:'openid profile email offline_access resource.invoke ' + direct, resource,
      state:stateKey, nonce, code_challenge_method:'S256',
      code_challenge:createHash('sha256').update(verifier).digest('base64url')
    });
    return url.href;
  }

  async function exchange(profile, grant, nonce) {
    const config = await configuration();
    const res = await remote(config.token_endpoint, {method:'POST',
      body:new URLSearchParams({...grant, client_id:profile.client, resource})});
    const result = await res.json();
    if (!res.ok) {
      if (result.error === 'invalid_grant' && !nonce) { delete profile.session; save(); }
      fail();
    }
    let identity;
    if (result.id_token) {
      const {payload} = await jwtVerify(result.id_token, keys, {
        issuer, audience:profile.client, algorithms:['RS256'], clockTolerance:5,
        requiredClaims:['iss','aud','sub','iat','exp']
      });
      if (!payload.sub || typeof payload.sub !== 'string' || (nonce && payload.nonce !== nonce) ||
          (profile.subject && payload.sub !== profile.subject) ||
          ((payload.azp !== undefined || (Array.isArray(payload.aud) && payload.aud.length > 1)) &&
            payload.azp !== profile.client)) fail();
      identity = payload;
    } else if (nonce) fail();
    const previous = nonce ? undefined : profile.session;
    const scope = result.scope ?? previous?.scope;
    if (typeof scope !== 'string') fail();
    const renew = result.refresh_token || previous?.renew;
    let session;
    if (granted(scope)) {
      if (!result.access_token || result.token_type?.toLowerCase() !== 'bearer' ||
          !Number.isFinite(result.expires_in) || result.expires_in <= 0 || !renew) fail();
      session = {scope, access:result.access_token, renew, expires:Date.now()+1000*result.expires_in};
    }
    if (identity) {
      profile.subject = identity.sub;
      if (typeof identity.email === 'string') profile.email = identity.email;
    }
    // A successful identity check alone must never enable inference.
    profile.session = session;
    catalog.delete(profile);
    if (nonce) {
      if (session) profile.pairing ??= 'Dilo-' + random();
      state.active = profile.client;
    }
    save();
    if (!session) fail();
  }

  async function callback(params) {
    const attempt = pending;
    if (!attempt || params.getAll('state').length !== 1 || params.get('state') !== attempt.stateKey) fail();
    pending = undefined;
    if (attempt.until < Date.now() || params.has('error') || params.getAll('code').length !== 1 ||
        !params.get('code') || params.getAll('client_id').length > 1) fail();
    const id = params.get('client_id') ?? attempt.profile?.client;
    if (!id || id === registration || !/^[\w.-]{1,256}$/.test(id) ||
        (attempt.profile && id !== attempt.profile.client)) fail();
    let profile = attempt.profile;
    if (!profile) {
      if (state.profiles.some(p => p.client === id)) fail();
      // Keep the issued client ID even if a single-use code expires during exchange.
      profile = {client:id};
      state.profiles.push(profile);
      save();
    }
    if (refreshes.has(profile)) await refreshes.get(profile).catch(() => {});
    await exchange(profile, {grant_type:'authorization_code', code:params.get('code'),
      redirect_uri:attempt.redirect, code_verifier:attempt.verifier}, attempt.nonce);
  }

  async function access(profile) {
    if (!authorized(profile) || profile !== active() || profile.signingOut) fail();
    if (profile.session.expires <= Date.now()+60000) {
      if (!refreshes.has(profile)) {
        const refresh = exchange(profile, {grant_type:'refresh_token', refresh_token:profile.session.renew})
          .finally(() => refreshes.delete(profile));
        refreshes.set(profile, refresh);
      }
      await refreshes.get(profile);
    }
    if (!authorized(profile) || profile !== active() || profile.signingOut) fail();
    return profile.session.access;
  }

  async function api(profile, path, signal, body) {
    const token = await access(profile);
    const response = await remote(resource + path, {
      signal, method: body ? 'POST' : 'GET',
      headers:{Authorization:'Bearer ' + token, ...(body ? {'Content-Type':'application/json'} : {})},
      ...(body ? {body:JSON.stringify(body)} : {})
    });
    if (response.status === 401 && profile.session?.access === token) {
      profile.session.expires = 0;
      catalog.delete(profile);
      save();
    }
    return response;
  }

  async function models(profile, signal = AbortSignal.timeout(12000)) {
    const cached = catalog.get(profile);
    if (cached && cached.expires > Date.now()) return cached.items;
    const result = await api(profile, '/models', signal);
    if (!result.ok) fail(errorStatus(null,result.status));
    const items = (await result.json()).models?.filter(m => m.visibility === 'list' &&
      typeof m.slug === 'string' && !!m.slug && typeof m.display_name === 'string');
    if (!items?.length) fail();
    catalog.set(profile,{items, expires:Date.now()+3600000});
    return items;
  }

  async function respond(profile, body, signal) {
    const choices = await models(profile, signal);
    const model = choices.find(m => m.slug === profile.model) ??
      choices.find(m => m.slug.includes('mini')) ?? choices[0];
    const result = await api(profile, '/responses', signal, {...body,model:model.slug,store:false,stream:true});
    return completedResponse(result);
  }

  async function signOut(profile) {
    pending = undefined;
    if (!profile) return false;
    Object.defineProperty(profile,'signingOut',{value:true, configurable:true});
    let confirmed = false;
    try {
      await refreshes.get(profile)?.catch(() => {});
      if (!profile.session?.renew) return true;
      for (let attempt = 0; attempt < 2; attempt++) {
        if (attempt) await wait(600);
        try {
          const config = await configuration();
          if (!config.revocation_endpoint) break;
          const response = await remote(config.revocation_endpoint, {method:'POST',body:new URLSearchParams({
            client_id:profile.client, token:profile.session.renew, token_type_hint:'refresh_token'
          })});
          confirmed = response.status === 200;
          if (response.status < 500) break;
        } catch { /* Retry transient errors, then clear even if the provider stays offline. */ }
      }
      return confirmed;
    } finally {
      delete profile.signingOut;
      delete profile.session;
      delete profile.pairing;
      catalog.delete(profile);
      if (profile === active()) state.active = null;
      save();
    }
  }
  return {account:active, authorized, authorize, callback, respond, signOut, models};
}
