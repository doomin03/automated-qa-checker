import { BadRequestException, ConflictException, Injectable, NotFoundException } from '@nestjs/common';
import { randomUUID } from 'node:crypto';
import { PNG } from 'pngjs';
import { PlatformRepository, canonical, sha256, type Row } from '../platform/platform.repository.js';
import { PlatformService } from '../platform/platform.service.js';
import { BaselineApprovalInput, BaselineCandidateInput, type DesignCandidateResponse, type DesignVersionResponse, type DesignBaselineHistory } from './design-baseline.dto.js';

@Injectable()
export class DesignBaselineService {
  constructor(private readonly db: PlatformRepository, private readonly platform: PlatformService) {}
  start(): void {
    this.db.transaction(()=>{
      if(this.db.get('SELECT version FROM migrations WHERE version=11'))return;
      this.db.exec(`CREATE TABLE design_candidates(
        id TEXT PRIMARY KEY, project_id TEXT NOT NULL REFERENCES projects(id), baseline_key TEXT NOT NULL,
        run_id TEXT NOT NULL REFERENCES runs(id), report_id TEXT NOT NULL REFERENCES artifacts(id),
        data TEXT NOT NULL, UNIQUE(project_id,baseline_key,run_id,report_id))`);
      this.db.exec(`CREATE TABLE design_versions(
        candidate_id TEXT NOT NULL UNIQUE REFERENCES design_candidates(id), project_id TEXT NOT NULL REFERENCES projects(id),
        baseline_key TEXT NOT NULL,revision INTEGER NOT NULL,reviewer TEXT NOT NULL,created_at TEXT NOT NULL,reason TEXT NOT NULL,
        PRIMARY KEY(project_id,baseline_key,revision))`);
      for(const table of ['design_candidates','design_versions']) for(const event of ['UPDATE','DELETE']){
        this.db.exec(`CREATE TRIGGER immutable_${table}_${event} BEFORE ${event} ON ${table} BEGIN SELECT RAISE(ABORT,'Immutable design baseline'); END`);
      }
      this.db.exec('INSERT INTO migrations VALUES(11)');
    });
  }

  private key(value:string): string {
    if(!/^[a-zA-Z0-9][a-zA-Z0-9._-]{0,127}$/.test(value)) throw new BadRequestException('Invalid design baseline key');
    return value;
  }

  private async evidence(user:string,project:string,input:BaselineCandidateInput) {
    const run=await this.platform.getRun(user,project,input.runId);
    if(!run.terminal || run.evidenceStatus!=='verified')throw new ConflictException('Complete verified evidence is required');
    const reportFile=await this.platform.download(user,project,input.runId,input.reportArtifactId);
    if(reportFile.mimeType!=='application/json') throw new BadRequestException('Select an image check report');
    const report=JSON.parse(Buffer.from(reportFile.base64,'base64').toString('utf8'));
    if(report.kind!=='image' || !['passed','failed'].includes(report.verdict) || !['MATCH','IMAGE_DIFFERENCE'].includes(report.reason))
      throw new ConflictException('This report cannot produce a design baseline');
    const blueprint=JSON.parse(run.blueprintJson);
    const node=blueprint.flow.nodes.find((n:{id:string})=>n.id===report.nodeId);
    const reference=blueprint.references?.find((r:{id:string})=>r.id===node?.params?.reference);
    if(node?.action!=='assertImage' || !reference || !blueprint.target.profile || blueprint.target.profile.sensitive===true || !reference.images.some((i:{id:string})=>i.id===node.params.image) ||
       report.profileHash!=='sha256:'+sha256(canonical(blueprint.target.profile)) || report.referenceHash!=='sha256:'+sha256(canonical(reference)))
      throw new ConflictException('Report does not match the original execution snapshot');
    const actual=report.artifactRefs.filter((r:{role:string})=>r.role==='actual');
    const file=actual.length===1 && run.artifacts.find((a:{name:string})=>a.name===actual[0].path);
    if(!file || file.mimeType!=='image/png')throw new ConflictException('Actual image evidence is missing');
    const image=await this.platform.download(user,project,input.runId,file.artifactId);
    const bytes=Buffer.from(image.base64,'base64');
    if(bytes.length<33 || bytes.readUInt32BE(16)*bytes.readUInt32BE(20)>16777216)throw new ConflictException('Invalid image dimensions');
    try{PNG.sync.read(bytes,{checkCRC:true});}catch{throw new ConflictException('Image evidence is damaged');}
    return {runId:input.runId,nodeId:String(report.nodeId),reportArtifactId:input.reportArtifactId,reportSha256:reportFile.sha256 as string,
      imageArtifactId:file.artifactId as string,imageSha256:image.sha256 as string,profileHash:report.profileHash as string,referenceHash:report.referenceHash as string};
  }

  async submit(user:string,project:string,key:string,input:BaselineCandidateInput): Promise<DesignCandidateResponse> {
    this.platform.authorize(user,project,'qa_editor');this.key(key);
    const evidence=await this.evidence(user,project,input);
    return this.db.transaction(()=>{
      this.platform.authorize(user,project,'qa_editor');
      const prior=this.db.get('SELECT data FROM design_candidates WHERE project_id=? AND baseline_key=? AND run_id=? AND report_id=?',project,key,input.runId,input.reportArtifactId);
      if(prior)return JSON.parse(prior.data);
      const value={id:randomUUID(),baselineKey:key,...evidence,submittedBy:user,submittedAt:new Date().toISOString()};
      this.db.exec('INSERT INTO design_candidates VALUES(?,?,?,?,?,?)',value.id,project,key,input.runId,input.reportArtifactId,canonical(value));
      this.db.audit(project,user,'design.candidate',value.id);
      return value;
    });
  }

  async approve(user:string,project:string,key:string,id:string,input:BaselineApprovalInput,requestKey:string): Promise<DesignVersionResponse> {
    this.platform.authorize(user,project,'qa_manager');this.key(key);
    const row=this.db.get('SELECT data FROM design_candidates WHERE project_id=? AND baseline_key=? AND id=?',project,key,id);
    if(!row)throw new NotFoundException('Design candidate not found');
    const candidate:DesignCandidateResponse=JSON.parse(row.data);
    const scope=canonical([project,'approve-design',user]), payload={key,id,...input};
    const replay=this.db.get('SELECT hash,response FROM idempotency WHERE scope=? AND key=?',scope,requestKey);
    if(replay){
      if(replay.hash!==sha256(canonical(payload)))throw new ConflictException('Idempotency key payload conflict');
      return JSON.parse(replay.response);
    }
    const verified=await this.evidence(user,project,candidate);
    if(verified.reportSha256!==candidate.reportSha256 || verified.imageSha256!==candidate.imageSha256)throw new ConflictException('Evidence changed');
    this.platform.authorize(user,project,'qa_manager');
    return this.db.idempotent(scope,requestKey,payload,()=>{
      const previous=this.db.get('SELECT v.revision,c.data FROM design_versions v JOIN design_candidates c ON c.id=v.candidate_id WHERE v.project_id=? AND v.baseline_key=? ORDER BY v.revision DESC LIMIT 1',project,key);
      const revision=previous?.revision??0;
      if(previous && JSON.parse(previous.data).profileHash!==candidate.profileHash)throw new ConflictException('Use a separate baseline key for this capture profile');
      if(revision!==input.expectedRevision || this.db.get('SELECT candidate_id FROM design_versions WHERE candidate_id=?',id))
        throw new ConflictException('Design baseline revision changed');
      const version={...candidate,revision:revision+1,approvedBy:user,approvedAt:new Date().toISOString(),reason:input.reason.trim()};
      this.db.exec('INSERT INTO design_versions VALUES(?,?,?,?,?,?,?)',id,project,key,version.revision,user,version.approvedAt,version.reason);
      this.db.audit(project,user,'design.approved',id);
      return version;
    });
  }

  history(user:string,project:string,key:string): DesignBaselineHistory {
    this.platform.authorize(user,project);this.key(key);
    const versions=this.db.all(`SELECT c.data,v.revision,v.reviewer,v.created_at,v.reason FROM design_versions v JOIN design_candidates c ON c.id=v.candidate_id
      WHERE v.project_id=? AND v.baseline_key=? ORDER BY v.revision DESC`,project,key);
    const pending=this.db.all(`SELECT c.data FROM design_candidates c LEFT JOIN design_versions v ON c.id=v.candidate_id
      WHERE c.project_id=? AND c.baseline_key=? AND v.candidate_id IS NULL ORDER BY c.rowid DESC`,project,key);
    return {versions:versions.map((r:Row)=>({...JSON.parse(r.data),revision:r.revision,approvedAt:r.created_at,approvedBy:r.reviewer,reason:r.reason})),pending:pending.map(r=>JSON.parse(r.data))};
  }
}
