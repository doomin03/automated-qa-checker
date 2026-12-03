import React,{useState,useEffect,useRef,useMemo} from 'react';
import {engineContract} from '@automated-qa-checker/contract';
import {readBlueprint,readEvents,replay,layout,exportBlueprintXml} from '../../entities/blueprint/index.js';
import {ServerConnection} from '../../features/server-connection/index.js';
import {SharedScenarios} from '../../features/shared-scenarios/index.js';
import {ProjectAdministration} from '../../features/project-administration/index.js';
import {Blueprint} from '../../widgets/blueprint/index.js';
const initial=JSON.stringify(engineContract.example,null,2);
// 실행·노드 상태 → 목업 상태 배지(모양 + 색 + 단어)
const STATUS={running:['running','실행 중'],passed:['pass','PASS'],failed:['fail','FAIL'],infra_error:['infra','환경 오류'],cancelled:['cancelled','중단'],blocked:['cancelled','차단'],unrun:['unrun','미실행']};
export function BlueprintPage({section='blueprint'}) {
 const [blueprint,setBlueprint]=useState(()=>readBlueprint(initial)),[text,setText]=useState(initial),[events,setEvents]=useState([]),[cursor,setCursor]=useState(0),[selected,setSelected]=useState('start'),[error,setError]=useState(''),[notice,setNotice]=useState(''),[playing,setPlaying]=useState(false),[following,setFollowing]=useState(false);
 const handle=useRef(null),generation=useRef(0),alive=useRef(false),controllers=useRef(new Set()),downloads=useRef(new Map());
 const beforeReplay=useRef(null);
 useEffect(()=>{alive.current=true;return()=>{alive.current=false;generation.current++;handle.current=null;for(const controller of controllers.current)controller.abort();controllers.current.clear();for(const [url,timer] of downloads.current){clearTimeout(timer);URL.revokeObjectURL(url);}downloads.current.clear();};},[]);
 function invalidate(){generation.current++;for(const controller of controllers.current)controller.abort();controllers.current.clear();return generation.current;}
 const current=token=>alive.current&&token===generation.current;
 const state=useMemo(()=>replay(blueprint,events,cursor),[blueprint,events,cursor]),graph=useMemo(()=>layout(blueprint),[blueprint]);
 function receiveReplay(document,records,stop){
  if(!beforeReplay.current){
   beforeReplay.current={blueprint,text,events,cursor,selected,notice,error,handle:handle.current,following,playing,displayedText:text};
  }
  const prior=beforeReplay.current;
  const previousText=prior.displayedText;
  const nextText=JSON.stringify(document,null,2);
  prior.stop=stop;prior.displayedText=nextText;
  invalidate();handle.current=null;setFollowing(false);setPlaying(false);
  setBlueprint(document);setText(value=>value===previousText?nextText:value);
  setEvents(records);setCursor(records.length);setSelected(document.flow.entryNode);setError('');
  setNotice('서버에서 받은 실행 기록을 불러왔습니다.');
 }
 function restoreLocal(){
  const prior=beforeReplay.current;
  if(!prior)return;
  beforeReplay.current=null;
  invalidate();handle.current=prior.handle;setFollowing(prior.following);setPlaying(prior.playing);
  setBlueprint(prior.blueprint);setText(value=>value===prior.displayedText?prior.text:value);
  setEvents(prior.events);setCursor(prior.cursor);setSelected(prior.selected);setNotice(prior.notice);setError(prior.error);
 }
 function apply(source) {
  const local=readBlueprint(source);
  beforeReplay.current?.stop();beforeReplay.current=null;
  invalidate();handle.current=null;setFollowing(false);setPlaying(false);setBlueprint(local);setText(JSON.stringify(local,null,2));setEvents([]);setCursor(0);setSelected(local.flow.entryNode);setError('');setNotice('문서를 불러왔습니다. 자동으로 실행하지 않습니다. 최종 실행 검증은 aqa validate로 진행합니다.');return local;
 }
 async function guard(fn) {try{setError('');await fn();}catch(e){if(alive.current&&e.name!=='AbortError'){setError(e.message);setPlaying(false);}}}
 async function readFile(file,kind){const token=invalidate();try{const content=await file.text();if(!current(token))return;if(kind==='blueprint')apply(content);else{setFollowing(false);setPlaying(false);await loadEvents(content);}}catch(e){if(current(token))throw e;}}
 async function loadEvents(source,b=blueprint,live=false) {
  const token=generation.current,parsed=await readEvents(source,b,{live});
  if(!current(token))return;
  setEvents(parsed);setCursor(parsed.length);
 }
 useEffect(()=>{
  if(!playing)return;
  const timer=setInterval(()=>setCursor(c=>{if(c>=events.length){setPlaying(false);return c;}return c+1;}),400);
  return ()=>clearInterval(timer);
 },[playing,events.length]);
 useEffect(()=>{
  if(!following||!handle.current)return;
  let busy=false,cancelled=false;
  const poll=async()=>{if(busy)return;busy=true;try{const file=await handle.current.getFile();const content=await file.text();if(!cancelled)await loadEvents(content,blueprint,true);}catch(e){if(!cancelled){setError(e.message);setFollowing(false);}}finally{busy=false;}};
  poll();const timer=setInterval(poll,800);
  return ()=>{cancelled=true;clearInterval(timer);};
 },[following,blueprint]);
 async function follow() {
  if(!window.showOpenFilePicker)throw new Error('이 브라우저는 파일 따라가기를 지원하지 않습니다. 이벤트 파일 불러오기를 사용하세요.');
  const token=generation.current,handles=await window.showOpenFilePicker({multiple:false,types:[{description:'QA JSONL events',accept:{'application/json':['.jsonl']}}]});if(!current(token))return;[handle.current]=handles;setPlaying(false);setFollowing(true);
 }
 function download(format='json') {
  const checked=readBlueprint(text),content=format==='xml'?exportBlueprintXml(checked):JSON.stringify(checked,null,2),url=URL.createObjectURL(new Blob([content],{type:format==='xml'?'application/xml':'application/json'}));
  const a=document.createElement('a');a.href=url;a.download=checked.id+'.qa.'+format;a.click();downloads.current.set(url,setTimeout(()=>{URL.revokeObjectURL(url);downloads.current.delete(url);},1000));
  setNotice(format==='xml'?'XML을 내려받았습니다. Flutter Desktop에서 열거나 붙여넣고 검증 후 실행하세요. 파일 전달이며 서버 자동 동기화는 아닙니다.':'JSON을 내려받았습니다.');
 }
 async function sample() {
  const token=invalidate(),controller=new AbortController();controllers.current.add(controller);
  try{const fetchText=async path=>{const response=await fetch(path,{signal:controller.signal});if(!response.ok)throw new Error('예제 파일을 읽을 수 없습니다.');return response.text();};const [source,eventText]=await Promise.all([fetchText('/demo/blueprint.json'),fetchText('/demo/events.jsonl')]);if(!current(token))return;const b=readBlueprint(source),parsed=await readEvents(eventText,b);if(!current(token))return;apply(source);setEvents(parsed);setCursor(parsed.length);setNotice('실제 Playwright 실행에서 생성한 실패 기록을 불러왔습니다.');}catch(e){if(current(token))throw e;}finally{controllers.current.delete(controller);}
 }
 const node=blueprint.flow.nodes.find(n=>n.id===selected);
 const sharedFirst=section==='shared';
 const registry=<section id="shared-scenarios" className="panel"><SharedScenarios renderAdministration={props=><ProjectAdministration {...props}/>} sourceXml={()=>exportBlueprintXml(readBlueprint(text))} onRemote={receiveReplay} onDisconnect={restoreLocal}/></section>;
 return <main>
  <header className="page-head"><div><h1>{sharedFirst?'공용 시나리오와 실행':'Blueprint 관찰'}</h1><p>{sharedFirst?'프로젝트에 게시된 QA와 Suite를 조회하고 데스크톱에서 받을 버전을 확인합니다.':'테스트 원문을 편집하고 실행 기록에서 실패한 단계를 확인합니다.'}</p></div><a href="#handoff">데스크톱으로 받는 방법</a></header>
  {sharedFirst&&registry}
  <section className="panel" aria-label="실행 기록">
  <div className="section-head"><h2>실행 기록</h2><span>엔진 {engineContract.engineVersion}</span></div>
  <div className="toolbar" aria-label="파일 작업">
   <label className="button">Blueprint JSON 가져오기<input data-testid="blueprint-file" type="file" accept=".json" onChange={e=>{const f=e.target.files[0];if(f)guard(()=>readFile(f,'blueprint'));e.target.value='';}}/></label>
   <label className="button">이벤트 JSONL 불러오기<input data-testid="events-file" type="file" accept=".jsonl" onChange={e=>{const f=e.target.files[0];if(f)guard(()=>readFile(f,'events'));e.target.value='';}}/></label>
   <button onClick={()=>guard(sample)}>실제 실패 기록 예제</button>
   <button onClick={()=>guard(follow)} disabled={following}>이벤트 파일 따라가기</button>
   {following&&<button onClick={()=>setFollowing(false)}>따라가기 중지</button>}
  </div>
  {error&&<p role="alert" className="error">{error}</p>}
  {notice&&<p role="status">{notice}</p>}
  <section className="summary"><span className="st" data-s={STATUS[state.outcome]?.[0]||'unrun'}>{STATUS[state.outcome]?.[1]||'실행 전'}</span><strong data-testid="run-outcome" data-outcome={state.outcome}>{state.outcome}</strong><span className="strip" aria-hidden="true">{blueprint.flow.nodes.map(n=><i key={n.id} data-s={STATUS[state.states[n.id]]?.[0]||'unrun'}/>)}</span><span>방문 완료 {state.completed} / 전체 {blueprint.flow.nodes.length}</span><span>이벤트 {cursor} / {events.length}</span>{following&&<span>파일 변경 확인 중</span>}</section>
  <div className="toolbar"><button disabled={!events.length||following} onClick={()=>{setCursor(0);setPlaying(true);}}>처음부터 재생</button><button onClick={()=>setPlaying(false)} disabled={!playing}>일시정지</button><input aria-label="이벤트 재생 위치" type="range" min="0" max={events.length} value={cursor} disabled={following} onChange={e=>{setPlaying(false);setCursor(Number(e.target.value));}}/></div>
  <Blueprint blueprint={blueprint} graph={graph} states={state.states} selected={selected} onSelect={setSelected}/>
  </section>
  <div className="columns">
   <section><h2>선택한 노드: {node?.id}</h2><pre>{JSON.stringify(node,null,2)}</pre>{state.failure&&<><h3>실패 원인</h3><pre data-testid="failure">{JSON.stringify(state.failure,null,2)}</pre></>}<h3>실행 이벤트</h3><ol className="events">{events.slice(0,cursor).map(e=><li key={e.sequence}>{e.sequence} · {e.type} · {e.nodeId||'run'} {e.outcome||''}</li>)}</ol></section>
   <section><h2>Flow JSON</h2><textarea aria-label="Blueprint JSON 편집" value={text} onChange={e=>{invalidate();setText(e.target.value);}} spellCheck="false"/><div className="toolbar"><button className="primary" onClick={()=>guard(()=>apply(text))}>검사 후 화면에 적용</button><button onClick={()=>guard(()=>download())}>JSON 내보내기</button><button onClick={()=>guard(()=>download('xml'))}>Flutter용 XML 내보내기</button></div></section>
  </div>
  <section className="panel" id="handoff"><h2>데스크톱으로 받는 방법</h2>
   <div className="delivery-options">
    <div><h3>XML 파일로 전달</h3><p>Flow JSON에서 <strong>Flutter용 XML 내보내기</strong>를 누릅니다. 데스크톱에서 대상 프로젝트의 QA 작업실을 열고 <strong>XML 직접 열기</strong>로 파일을 불러온 뒤 저장하세요.</p></div>
    <div><h3>서버 게시본 받기</h3><p>데스크톱의 <strong>서버에서 받기</strong>에서 연결할 서버 프로젝트와 게시 버전을 고릅니다. 대상 로컬 프로젝트를 선택하면 서버 버전과 연결된 QA 사본을 보관할 수 있습니다.</p></div>
   </div>
   <p>Flutter에서 검증 후 실행하면 실제 테스트가 시작됩니다. 실행 폴더의 blueprint.json과 events.jsonl을 웹에서 열어 진행을 확인할 수 있습니다.</p>
  </section>
  <ServerConnection/>
  {!sharedFirst&&registry}
 </main>;
}

