// 작업 공간: 두 단계를 오간다. 스토리보드(화면 그래프) ⇄ 상태 하나의 QA 블록 그래프. 양쪽 패널은 닫을 수 있다.
const work = { level: 'story', screen: 'login', qa: 'login', flow: 'login/ok', tab: 'props', sel: 4, validated: false, checking: false, running: false, st: null, left: true, right: true, xml: false, xmlErr: '', zoom: 1 };
const pad = n => String(n).padStart(2, '0');
const stateCount = () => STORY.reduce((n, s) => n + s.states.length, 0);
const qaName = () => { const { scr, st } = flowOf(work.flow); return work.flow === 'login/ok' ? (QAS.find(q => q.id === work.qa) || QAS[0]).name : `${scr.name} · ${st.name}`; };

const bar = () => {
  const story = work.level === 'story', { scr, st } = flowOf(work.flow), tg = (id, on, ico, label) => `<button class="btn quiet icon-only" id="${id}" aria-pressed="${on}" aria-label="${label} 열기·닫기" title="${label}">${icon(ico)}</button>`;
  return `<div class="work-bar">${tg('tg-left', work.left, 'panelL', '스토리보드 패널')}
    ${story ? `<b>스토리보드</b><span class="crumb">커머스 품질 검증 · 화면 ${STORY.length} · 상태 ${stateCount()}</span>` : `<b class="${work.validated ? '' : 'dirty'}">${qaName()}</b><span class="crumb">${scr.name} <span class="muted">›</span> ${st.name}</span>`}
    <span class="spacer"></span><button class="btn ${work.xml ? 'on' : ''}" id="tg-xml" aria-pressed="${work.xml}">${icon('code')}XML</button>
    ${story ? '<span class="small muted">상태를 열면 QA 블록을 검사·실행할 수 있습니다</span>' : `${work.running ? badge('running') : work.validated ? badge('ok') : badge('draft', '검사 전')}
    ${work.running ? `<button class="btn danger" id="stop">${icon('stop')}중단</button>`
      : `<button class="btn ${work.validated ? '' : 'primary'}" id="check" ${work.checking ? 'disabled' : ''}>${icon('check')}${work.checking ? '검사 중…' : '검사'}</button>
         <button class="btn ${work.validated ? 'primary' : ''}" id="run" ${work.validated ? '' : 'disabled title="검사를 통과해야 실행할 수 있습니다"'}>${icon('play')}실행</button>`}`}
    ${tg('tg-right', work.right, 'panelR', '세부 정보 패널')}</div>`;
};

const tree = () => `<div class="outline-head"><span>스토리보드</span><button class="btn quiet small" data-up>전체 그래프</button></div>`
  + STORY.map(scr => `<button class="tree-screen" data-pick="${scr.id}" aria-current="${work.level === 'story' && scr.id === work.screen}">${icon('screen')}${scr.name}</button>` + scr.states.map(t => {
    const id = `${scr.id}/${t.id}`;
    return `<button class="tree-state" data-enter="${id}" aria-current="${work.level === 'qa' && id === work.flow}"><span class="step-dot" data-s="${t.last || 'unrun'}"></span>${t.name}<span class="count">${t.steps.length}</span></button>`;
  }).join('')).join('');

const meta = () => { const { scr, st } = flowOf(work.flow);
  return work.level === 'story' ? `<span class="meta-label">스토리보드</span><b>커머스 품질 검증</b><span class="chip">출처 · plans/ · a1b2c3d</span><span class="chip">상태 줄을 누르면 그 상태의 QA 블록으로 들어갑니다</span>`
    : `<button class="crumb-link" data-up>${icon('board')}스토리보드</button><span class="muted">›</span><button class="crumb-link" data-pick="${scr.id}">${scr.name}</button><span class="muted">›</span><b>${st.name}</b>
    <span class="chip">진입 · ${scr.enter}</span><span class="chip mono">계정 · ${st.account}</span><span class="chip">출처 · ${scr.src}</span>`; };

// 스토리보드와 QA의 연결은 XML 밖(Checker)에 둔다. 엔진은 이 정보를 읽지 않는다.
const linkInfo = () => { const { scr, st } = flowOf(work.flow);
  return `<b class="small">Checker 연결 정보</b><span class="small muted">XML 밖에 저장 · 엔진은 읽지 않음</span>
    <dl class="kv small"><dt>화면</dt><dd>${scr.name}</dd><dt>상태</dt><dd>${st.name}</dd><dt>출처</dt><dd class="mono">${scr.src}</dd>
    <dt>Blueprint</dt><dd class="mono">${scr.id}-${st.id}</dd><dt>해시</dt><dd>검사하면 엔진이 SHA-256을 기록</dd></dl>`; };

const resultText = v => work.level === 'story' ? (s => `상태 ${s.length}개 · 통과 ${s.filter(x => x === 'pass').length} · 실패 ${s.filter(x => x === 'fail').length} · 미실행 ${s.filter(x => !x).length}`)(STORY.flatMap(x => x.states.map(t => t.last)))
  : work.running ? '실행 중입니다. 문서는 잠겨 있습니다.' : v === 'fail' ? `${pad(work.st.indexOf('fail') + 1)} 블록에서 기대 값과 실제 값이 다릅니다. 이후 블록은 실행하지 않았습니다.`
  : v === 'infra' ? '실행 환경을 준비하지 못했습니다. QA 실패가 아닙니다.' : v === 'pass' ? `${STEPS.length}개 블록을 모두 통과했습니다.`
  : v === 'cancelled' ? '실행을 중단했습니다. 진행한 블록의 결과는 남아 있습니다.' : '검사를 통과하면 실행할 수 있습니다.';

function renderWork(id) {
  if (id && QAS.some(q => q.id === id)) { work.qa = id; if (work.level !== 'qa' || work.flow !== 'login/ok') { STEPS = flowOf('login/ok').st.steps; Object.assign(work, { flow: 'login/ok', level: 'qa', st: null, sel: 0 }); } }
  const story = work.level === 'story', v = !story && work.st && !work.running ? lastVerdict(work.st) : null;
  $('#main').innerHTML = `<div class="work ${work.left ? '' : 'no-left'} ${work.right ? '' : 'no-right'}">${bar()}
    ${work.left ? `<nav class="outline" aria-label="스토리보드">${tree()}</nav>` : ''}
    <section class="center"><div class="meta">${meta()}</div>
      <div class="bp-wrap"><div class="bp" id="graph">${graph()}</div>
        <div class="bp-tools"><button class="bp-tool" data-zoom="-" aria-label="축소">−</button><span id="zoom-label">${Math.round(work.zoom * 100)}%</span><button class="bp-tool" data-zoom="+" aria-label="확대">+</button><button class="bp-tool" data-zoom="fit">맞춤</button></div>
        <span class="bp-mark">${story ? '스토리보드' : 'QA 블루프린트'}</span></div>
      ${!work.xml ? '' : story ? `<div class="xml-dock"><div class="xml-head">${icon('code')}<b>스토리보드 데이터</b><span class="chip">Checker 저장 형식 · JSON</span><span class="small muted">엔진 XML이 아닙니다. 화면·상태·이동과 QA 연결을 Checker가 따로 저장합니다</span></div><textarea class="source" readonly aria-label="스토리보드 데이터">${esc(storyData())}</textarea></div>`
        : `<div class="xml-dock"><div class="xml-head">${icon('code')}<b>Blueprint XML</b><span class="chip mono">qa.blueprint/v1</span><span class="small ${work.xmlErr ? 'err' : 'muted'}" id="xml-state">${work.xmlErr || XML_OK}</span></div>
        <div class="xml-body"><textarea class="source" id="src" spellcheck="false" aria-label="Blueprint XML 원문" ${work.running ? 'readonly' : ''}>${esc(toXml())}</textarea><aside class="link-info">${linkInfo()}</aside></div></div>`}</section>
    ${work.right ? `<aside class="inspector" id="details">${story ? storyDetails() : details()}</aside>` : ''}
    <div class="results"><b>${story ? '상태 요약' : '실행 결과'}</b>${!story && work.st ? strip(work.st) : ''}<span class="${v || story ? '' : 'muted'}">${resultText(v)}</span>
      <span class="spacer"></span>${v ? `${badge(v)}<a class="btn quiet" href="#runs/${RUNS[0].id}">자세히</a>` : ''}</div>
    <div class="term">${icon('terminal')}<span>터미널 · 세션 2개</span><span class="muted small">Codex 작성 · PowerShell</span><span class="spacer"></span><button class="btn quiet small" id="term">열기 <kbd>Ctrl+\`</kbd></button></div>
  </div>`;
  bindWork();
}
