import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {promisify} from 'node:util';
import {createServer} from 'node:http';
import {createHash} from 'node:crypto';
import {mkdtemp,readFile,writeFile} from 'node:fs/promises';
import {dirname,join,resolve} from 'node:path';
import {tmpdir} from 'node:os';
import {pathToFileURL} from 'node:url';

const execute=promisify(execFile);
const [cli,output]=process.argv.slice(2);
assert(cli&&output,'Pass an installed engine CLI and the output receipt path');
const root=resolve(dirname(cli),'../..');
const {executeBlueprint}=await import(pathToFileURL(join(root,'packages/core/index.mjs')).href);
const {PlaywrightAdapter}=await import(pathToFileURL(join(root,'runners/playwright/adapter.mjs')).href);
const {version:engineVersion}=JSON.parse(await readFile(join(root,'package.json')));
const dir=await mkdtemp(join(tmpdir(),'qa-workflow-images-'));
let changed=false;
const server=createServer((req,res)=>{res.setHeader('content-type','text/html');res.end('<input data-testid="entry"><span style="display:block;width:20px;height:20px;background:'+ (changed?'red':'blue') +'"></span>');});
await new Promise(r=>server.listen(0,'127.0.0.1',r));
try{
  const origin='http://127.0.0.1:'+server.address().port;
  await execute(process.execPath,['tests/create-design-fixture.mjs',origin,dir]);
  const profile=JSON.parse(await readFile(join(dir,'profile.json')));
  const b={schemaVersion:'qa.blueprint/v1',id:'review',target:{schemaVersion:'qa.target/v1',id:'web',platform:'web',environment:'test',launchTargets:{start:origin},allowedOrigins:[origin],profile},
    selectors:{schemaVersion:'qa.selectors/v1',id:'selectors',selectors:{entry:{web:{strategy:'testId',value:'entry'}}}},
    references:[{schemaVersion:'qa.designReference/v1',id:'ref',profile,images:[{id:'baseline',path:'baseline.png',region:'viewport',sha256:createHash('sha256').update(await readFile(join(dir,'baseline.png'))).digest('hex'),threshold:{maxDiffRatio:0,channelTolerance:0}}],measurementRules:[]}],
    flow:{schemaVersion:'qa.flow/v1',id:'flow',entryNode:'start',nodes:[{id:'start',type:'start'},{id:'open',type:'action',action:'launch',params:{target:'start'}},{id:'image',type:'assertion',action:'assertImage',params:{reference:'ref',image:'baseline'}},{id:'end',type:'end'}],edges:[{from:'start',to:'open'},{from:'open',to:'image'},{from:'image',to:'end'}]}};
  const receipt={engineVersion};
  for(const [key,outcome] of [['pass','passed'],['fail','failed']]){
    changed=key==='fail';
    const run=await executeBlueprint(b,{adapter:new PlaywrightAdapter(),referenceRoot:dir,reportDir:dir});
    assert.equal(run.result.outcome,outcome);
    receipt[key]=run.reportDir;
  }
  await writeFile(output,JSON.stringify(receipt));
}finally{await new Promise(r=>server.close(r));}
