import { chmodSync, existsSync, mkdirSync, readFileSync, renameSync, writeFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import { emptyState } from './chatgpt.mjs';

// Windows DPAPI is tied to the current Windows user. Secrets go through stdin only.
function protect(data, operation) {
  if (process.platform !== 'win32') return data;
  const shell = join(process.env.SystemRoot, 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe');
  const command = [
    "$ErrorActionPreference='Stop'",
    'Add-Type -AssemblyName System.Security',
    '$bytes=[Convert]::FromBase64String([Console]::In.ReadToEnd())',
    '$result=[Security.Cryptography.ProtectedData]::' + operation +
      '($bytes, $null, [Security.Cryptography.DataProtectionScope]::CurrentUser)',
    '[Console]::Out.Write([Convert]::ToBase64String($result))'
  ].join(';');
  const proc = spawnSync(shell, ['-NoProfile','-NonInteractive','-Command',command], {
    input:data.toString('base64'), encoding:'utf8', timeout:15000, windowsHide:true
  });
  if (proc.status !== 0 || !proc.stdout) throw new Error('Archivio protetto di Windows non disponibile.');
  return Buffer.from(proc.stdout,'base64');
}

export function storage(folder = process.platform === 'win32'
  ? join(process.env.LOCALAPPDATA, 'Dilo') : join(homedir(), '.dilo')) {
  mkdirSync(folder, {recursive:true, mode:0o700});
  if (process.platform !== 'win32') chmodSync(folder, 0o700);
  const file = join(folder,'account.dat');
  const exists = existsSync(file);
  const state = exists ? JSON.parse(protect(readFileSync(file),'Unprotect').toString('utf8')) : emptyState();
  if (!state.host || !Array.isArray(state.profiles)) throw new Error('Archivio Dilo non valido.');
  function save() {
    const tmp = join(folder,randomUUID() + '.tmp');
    writeFileSync(tmp,protect(Buffer.from(JSON.stringify(state)),'Protect'),{flag:'wx', mode:0o600, flush:true});
    renameSync(tmp,file);
  }
  if (!exists) save();
  return {state,save};
}
