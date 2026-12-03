import React, {useRef, useState} from 'react';

export function DesignEvidence({api,runId,entry,images,verified}) {
  const {report}=entry;
  const [key,setKey]=useState(report.nodeId),[history,setHistory]=useState(null),[reason,setReason]=useState('');
  const [busy,setBusy]=useState(false),[error,setError]=useState('');
  const retry=useRef(new Map()), epoch=useRef(0);
  const validKey=/^[A-Za-z0-9][A-Za-z0-9_.-]{0,127}$/.test(key);
  async function perform(action){
    if(busy || !validKey)return;
    const ticket=epoch.current;
    setBusy(true);setError('');
    try{
      await action();
      const next=await api.designHistory(api.project,key);
      if(ticket===epoch.current)setHistory(next);
    }catch(e){if(ticket===epoch.current)setError(e.message);}
    finally{if(ticket===epoch.current)setBusy(false);}
  }
  function approve(candidate){
    const revision=history.versions[0]?.revision??0;
    const payload={expectedRevision:revision,reason:reason.trim()};
    const identity=JSON.stringify([key,candidate.id,payload]);
    if(!retry.current.has(identity))retry.current.set(identity,crypto.randomUUID());
    return perform(()=>api.approveDesign(api.project,key,candidate.id,payload,retry.current.get(identity)));
  }
  const roles={baseline:'기준',actual:'실제',diff:'차이'};
  return <section aria-label={`단계 ${report.nodeId} 증거`}>
    <h4>{report.nodeId} · {report.verdict}</h4><p>{report.reason}</p>
    <dl>{Object.entries({기대값:report.expected,관측값:report.actual,허용치:report.tolerance}).filter(([,v])=>v!=null).map(([label,value])=><React.Fragment key={label}><dt>{label}</dt><dd><pre>{JSON.stringify(value,null,2)}</pre></dd></React.Fragment>)}</dl>
    {report.artifactRefs.map(ref=>{const item=images.get(ref.path);return <figure key={ref.role}><figcaption>{roles[ref.role]??ref.role} · {ref.path}</figcaption>{item?<img src={item.src} alt={`${report.nodeId} ${roles[ref.role]??ref.role}`} style={{maxWidth:'100%'}}/>:<p>검증된 이미지가 없습니다.</p>}</figure>;})}
    {report.kind==='image' && <fieldset disabled={busy}><legend>공용 디자인 기준</legend>
      <label>기준 이름<input value={key} onChange={e=>{epoch.current++;setKey(e.target.value);setHistory(null);setError('');}}/></label>
      <button disabled={!validKey} onClick={()=>perform(async()=>{})}>승인 이력 조회</button>
      <button disabled={!validKey||!verified||!['passed','failed'].includes(report.verdict)||!report.artifactRefs.some(r=>r.role==='actual'&&images.has(r.path))} onClick={()=>perform(()=>api.submitDesign(api.project,key,{runId,reportArtifactId:entry.artifactId}))}>실제 이미지를 기준 후보로 등록</button>
      {history&&<><ol>{history.versions.map(v=><li key={v.revision}>v{v.revision} · {v.approvedBy} · {v.approvedAt} · {v.reason} · {v.runId} / {v.nodeId} · {v.imageSha256}</li>)}</ol>
      {history.pending.length>0&&<label>승인 사유<input maxLength={1024} value={reason} onChange={e=>setReason(e.target.value)}/></label>}
      {history.pending.map(candidate=>{
        const currentReport = candidate.runId === runId && candidate.reportArtifactId === entry.artifactId;
        return <div key={candidate.id}>{candidate.runId} / {candidate.nodeId} · {candidate.submittedBy} · {candidate.imageSha256} {currentReport
          ? <button disabled={!verified || !reason.trim()} onClick={()=>approve(candidate)}>후보 승인</button>
          : <span>이 후보를 등록한 실행의 원본 보고서에서 승인할 수 있습니다.</span>}</div>;
      })}</>}
      {error&&<p role="alert">{error}</p>}
    </fieldset>}
  </section>;
}
