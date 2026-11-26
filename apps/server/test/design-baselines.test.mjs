import 'reflect-metadata';
import assert from 'node:assert/strict';
import test from 'node:test';
import { mkdtemp,writeFile,rm } from 'node:fs/promises';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { PNG } from 'pngjs';
import { NestFactory } from '@nestjs/core';
import { AppModule } from '../dist/src/app.module.js';
import { configureApp } from '../dist/src/config/configure-app.js';
import { PlatformService } from '../dist/src/modules/platform/platform.service.js';
import { PlatformRepository,canonical,sha256 } from '../dist/src/modules/platform/platform.repository.js';
import { DesignBaselineService } from '../dist/src/modules/workflow/design-baseline.service.js';
import { runtimePaths } from '../scripts/server-runtime.mjs';

test('verified image candidates are isolated by project, replayable and serially versioned over HTTP',async t=>{
  const dir=await mkdtemp(join(tmpdir(),'qa-design-approval-'));
  const roles={editor:'qa_editor',manager:'qa_manager',viewer:'viewer',outside:'qa_manager'};
  const users=Object.keys(roles).map(id=>({id,token:id+'-design-approval-test-bearer-credential',active:true}));
  const identities={users,projects:[{id:'p',name:'Test'},{id:'q',name:'Other'}],memberships:users.map(({id})=>({userId:id,projectId:id==='outside'?'q':'p',role:roles[id]}))};
  const app=await NestFactory.create(AppModule,{logger:false});
  t.after(async()=>{await app.close();await rm(dir,{recursive:true,force:true});});
  configureApp(app,()=>{});
  await app.get(PlatformService).start({mode:'test',dataDir:dir,identities,...runtimePaths(process.env)});
  app.get(DesignBaselineService).start();
  const db=app.get(PlatformRepository);
  await app.listen(0,'127.0.0.1');
  const url=(await app.getUrl())+'/api/v1/projects/p/design-baselines/login';
  async function call(user,suffix='',body,key){
    const res=await fetch(url+suffix,{method:body?'POST':'GET',headers:{authorization:'Bearer '+users.find(u=>u.id===user).token,'content-type':'application/json',...(key?{'idempotency-key':key}:{})},body:body?JSON.stringify(body):undefined});
    return [res.status,await res.json()];
  }
  const profile={viewport:{width:2,height:2}},reference={id:'ref',images:[{id:'region'}]},hash=o=>'sha256:'+sha256(canonical(o));
  const image=new PNG({width:2,height:2});image.data.fill(255);const png=PNG.sync.write(image);
  for(const id of ['a','b']){
    const blueprint={target:{profile},references:[reference],flow:{nodes:[{id:'check',action:'assertImage',params:{reference:'ref',image:'region'}}]}};
    db.exec('INSERT INTO runs(id,project_id,owner_id,engine_run_id,attempt,snapshot_hash,engine_version,blueprint_json,flow_hash,node_ids,last_sequence,terminal,outcome,result_json,evidence_status,created_at) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      id,'p','editor',id,1,'fixture','fixture',canonical(blueprint),'fixture','["check"]',2,1,'failed',canonical({visitedNodes:['check'],outcome:'failed'}),'pending',new Date().toISOString());
    const report=Buffer.from(canonical({schemaVersion:'qa.checkReport/v1',kind:'image',verdict:'failed',reason:'IMAGE_DIFFERENCE',nodeId:'check',profileHash:hash(profile),referenceHash:hash(reference),artifactRefs:[{role:'actual',path:'image.png'}]}));
    for(const [name,mime,data] of [['image.png','image/png',png],['report.json','application/json',report]]){
      const artifact=id+(name.startsWith('image')?'img':'report');
      await writeFile(join(dir,'artifacts',artifact),data);
      db.exec('INSERT INTO artifacts VALUES(?,?,?,?,?,?,?)',artifact,id,name,sha256(data),data.length,mime,1);
    }
  }
  const submit=id=>call('editor','/candidates',{runId:id,reportArtifactId:id+'report'});
  const [a,b]=await Promise.all([submit('a'),submit('b')]);assert.equal(a[0],201);assert.equal(b[0],201);
  assert.equal((await submit('a'))[1].id,a[1].id);
  const payload={expectedRevision:0,reason:'Reviewed new design'};
  const approval=v=>'/candidates/'+v.id+'/approval';
  assert.equal((await call('viewer',approval(a[1]),payload,'viewer'))[0],403);
  assert.equal((await call('outside'))[0],403);
  const results=await Promise.all([a,b].map(([,v])=>call('manager',approval(v),payload,v.id)));
  assert.deepEqual(results.map(v=>v[0]).sort(),[201,409]);
  const winner=results.find(v=>v[0]===201)[1];
  assert.deepEqual((await call('manager',approval(winner),payload,winner.id))[1],winner);
  assert.equal((await call('manager',approval(winner),{...payload,reason:'different'},winner.id))[0],409);
  const loser=[a[1],b[1]].find(v=>v.id!==winner.id);
  assert.equal((await call('manager',approval(loser),{...payload,expectedRevision:1},'second'))[0],201);
  const history=(await call('viewer'))[1];
  assert.deepEqual(history.versions.map(v=>v.revision),[2,1]);assert.equal(history.pending.length,0);
  assert.equal(history.versions[1].imageSha256,sha256(png));assert.equal(db.get('SELECT outcome FROM runs WHERE id=?',winner.runId).outcome,'failed');
  await writeFile(join(dir,'artifacts','aimg'),Buffer.from('corrupt'));
  assert.equal((await submit('a'))[0],409);
});
