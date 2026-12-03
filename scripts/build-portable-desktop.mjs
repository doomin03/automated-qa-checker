import assert from 'node:assert/strict';
import {readFile,writeFile,mkdir,open} from 'node:fs/promises';
import {spawn} from 'node:child_process';
import {join,resolve,dirname} from 'node:path';
import {fileURLToPath} from 'node:url';
import {createHash} from 'node:crypto';
const root=resolve(dirname(fileURLToPath(import.meta.url)),'..');
const pin=JSON.parse(await readFile(join(root,'apps/app/engine-runtime-pin.json')));
const latest=JSON.parse(await readFile(join(root,'.local/portable-runtime',pin.engineVersion,pin.sha256,'latest.json')));
const expected=await readFile(join(latest.destination,'portable-runtime.json'));
assert.deepEqual(await readFile(join(root,'apps/app/assets/desktop-portable-runtime.json')),expected);
const installation=join(root,'apps/app/assets/desktop-installation.json');
const backup=join(root,'.local/desktop-engine',pin.engineVersion,pin.sha256,'installation.json');
const saved=JSON.parse(await readFile(backup));assert.equal(saved.sha256,pin.sha256);assert(saved.cliPath&&saved.nodePath);
const original = await readFile(installation);
const portableReceipt = JSON.stringify({portable:true,engineVersion:pin.engineVersion,sha256:pin.sha256},null,2)+'\n';
const dir=join(root,'artifacts/portable-runtime');await mkdir(dir,{recursive:true});
const stamp=new Date().toISOString().replaceAll(':','-').replaceAll('.','-');
const log=join(dir,`build-${stamp}.log`);
const args=['scripts/flutter.mjs','build','windows','--release','--dart-define=QA_PORTABLE=true'];
if (process.argv.includes('--no-pub')) args.push('--no-pub');
const started=new Date().toISOString();
async function run(command,stdio) {
  const child=spawn(process.execPath,command,{cwd:root,stdio,windowsHide:true});
  return await new Promise((resolve,reject)=>{child.on('error',reject);child.on('close',resolve);});
}
const handle=await open(log,'wx');
try {
  await writeFile(installation,portableReceipt);
  const code=await run(args,['ignore',handle.fd,handle.fd]);
  const receipt={started,finished:new Date().toISOString(),command:[process.execPath,...args],exitCode:code,log,portableRequired:true,sanitizedInstallationSha256:createHash('sha256').update(portableReceipt).digest('hex')};
  await writeFile(join(dir,`build-${stamp}.json`),JSON.stringify(receipt,null,2)+'\n');
  console.log(JSON.stringify(receipt));
  process.exitCode=code===0 ? (await run(['scripts/record-portable-release.mjs'],'inherit') ?? 1) : (code ?? 1);
} finally {
  try { await writeFile(installation,original); } finally { await handle.close(); }
}
