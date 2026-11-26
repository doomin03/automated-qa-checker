// 스토리보드 그래프: 화면 = 노드, 상태 = 노드 안의 줄, 화면 이동 = 실행 선. 상태 줄을 누르면 그 상태의 QA 블록 그래프로 들어간다.
const SN = { W: 300, HEAD: 40, ENTER: 30, ROW: 36, WORLD_W: 900, WORLD_H: 440 };
const rowY = (scr, i) => scr.y + SN.HEAD + SN.ENTER + i * SN.ROW + SN.ROW / 2;

function storyGraph() {
  const z = work.zoom, w = SN.WORLD_W, h = SN.WORLD_H, targets = new Set(STORY.flatMap(s => s.states.map(t => t.to)).filter(Boolean));
  const wires = STORY.flatMap(scr => scr.states.filter(t => t.to).map(t => {
    const dst = STORY.find(x => x.id === t.to), x1 = scr.x + SN.W, y1 = rowY(scr, scr.states.indexOf(t)), x2 = dst.x, y2 = dst.y + SN.HEAD / 2;
    return `<path class="wire" d="M${x1} ${y1}C${x1 + 90} ${y1} ${x2 - 90} ${y2} ${x2} ${y2}"/><text class="wire-label" x="${(x1 + x2) / 2}" y="${(y1 + y2) / 2 - 8}" text-anchor="middle">${t.via}</text>`;
  }));
  return `<div class="bp-sizer" style="width:${w * z}px;height:${h * z}px"><div class="bp-world" style="width:${w}px;height:${h}px;transform:scale(${z})">
    <svg class="bp-wires" width="${w}" height="${h}" aria-hidden="true">${wires.join('')}</svg>
    ${STORY.map(scr => `<div class="sb-node" aria-current="${scr.id === work.screen}" style="left:${scr.x}px;top:${scr.y}px;width:${SN.W}px">
      <button class="bp-head sb-head" data-pick="${scr.id}">${targets.has(scr.id) ? '<i class="pin exec in"></i>' : ''}<span class="bp-ico">${icon('screen')}</span><span class="bp-name">${scr.name}</span><span class="bp-kind">화면</span></button>
      <div class="sb-enter">진입 · ${scr.enter}</div>
      ${scr.states.map(t => `<button class="sb-state" data-enter="${scr.id}/${t.id}" title="${t.name} QA 블록 열기"><span class="step-dot" data-s="${t.last || 'unrun'}"></span><span class="sb-state-name">${t.name}</span><span class="sb-count">블록 ${t.steps.length}</span>${icon('chevron')}${t.to ? '<i class="pin exec out"></i>' : ''}</button>`).join('')}
    </div>`).join('')}</div></div>`;
}

function storyDetails() {
  const scr = STORY.find(x => x.id === work.screen) || STORY[0];
  const from = STORY.flatMap(s => s.states.filter(t => t.to === scr.id).map(t => `${s.name} · ${t.name}`));
  return `<div class="insp-body"><div><span class="chip">화면</span><h2 style="margin-top:8px">${scr.name}</h2></div>
    <p class="small muted">스토리보드는 Checker가 저장합니다. 각 상태는 엔진 Blueprint 하나(id: 화면-상태)와 연결됩니다.</p>
    <dl class="kv"><dt>진입</dt><dd>${scr.enter}</dd><dt>출처</dt><dd class="small mono">${scr.src}</dd><dt>들어오는 길</dt><dd>${from.join('<br>') || '시작 화면'}</dd></dl>
    <h3>상태 ${scr.states.length}개</h3><div class="sb-list">${scr.states.map(t => `<div class="sb-item">${badge(t.last || 'unrun')}
      <div><b>${t.name}</b><div class="cell-sub">블록 ${t.steps.length}${t.to ? ` · ${t.via} → ${STORY.find(x => x.id === t.to).name}` : ''}</div></div>
      <button class="btn small" data-enter="${scr.id}/${t.id}">QA 열기</button></div>`).join('')}</div>
    <p class="small muted">상태를 열면 그 상태의 QA 블록 그래프로 들어갑니다. 위쪽 경로의 「스토리보드」를 누르면 돌아옵니다.</p></div>`;
}

// Checker가 저장하는 스토리보드 데이터(JSON). 엔진 규격이 아니며, 상태와 QA는 Blueprint id로만 연결한다.
const storyData = () => JSON.stringify({ project: '커머스 품질 검증', screens: STORY.map(s => ({ id: s.id, name: s.name, enter: s.enter, source: s.src,
  states: s.states.map(t => ({ id: t.id, name: t.name, blueprint: `${s.id}-${t.id}`, account: t.account, next: t.to ? { screen: t.to, via: t.via } : null })) })) }, null, 2);

function enterFlow(id) {
  if (work.running) return toast('실행 중에는 다른 상태로 옮길 수 없습니다.');
  work.flow = id; work.screen = id.split('/')[0]; STEPS = flowOf(id).st.steps;
  Object.assign(work, { level: 'qa', sel: 0, st: null, validated: false, xmlErr: '', zoom: 1 });
  renderWork();
}
function toStory(screen) {
  if (work.running) return toast('실행 중에는 스토리보드로 나갈 수 없습니다.');
  Object.assign(work, { level: 'story', zoom: 1, screen: screen || work.screen });
  renderWork();
}
