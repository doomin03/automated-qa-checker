// 화면 한 장 = 보드 하나. 왼쪽 화면 목록으로 자유 이동, 아래 버튼으로 검토 완료·보류.
const FLAGS = {
  edit: { kind: '충돌', title: '주소가 비었을 때 저장 버튼', a: ['기획 plans/checkout.md §3.2', '저장 버튼을 비활성화한다'], b: ['목업 /address/edit #418', '활성 버튼을 누르면 오류 문구를 보여준다'] },
  confirm: { kind: '모호', title: '「배송 불가」 프레임이 두 개입니다', a: ['목업 /order/confirm?zone=x', '배송 불가 안내 배너'], b: ['기획 §4.1', '도서산간 추가 배송비 안내'] },
};
const SRC = { cart: '기획 §2.1 · 목업 /cart', address: '기획 §3.1 · 목업 /address', edit: '기획 §3.2 · 목업 /address/edit', confirm: '기획 §4.1 · 목업 /order/confirm', pay: '기획 §5 · 목업 /pay' };

function renderBoard(id) {
  if (!board.made) return renderBoardSetup();
  if (id && id !== board.screen) { board.screen = id; board.state = 0; }
  const s = SCREENS.find(x => x.id === board.screen), f = FLAGS[s.id], done = SCREENS.filter(x => x.review === 'done').length;
  const list = SCREENS.filter(x => !board.flagsOnly || x.flags);
  $('#main').innerHTML = `<div class="board ${board.panel ? 'with-panel' : ''} ${board.left === false ? 'no-left' : ''}">
    <div class="work-bar"><button class="btn quiet icon-only" id="tg-left" aria-pressed="${board.left !== false}" aria-label="화면 목록 열기·닫기" title="화면 목록">${icon('panelL')}</button><b>스토리보드 · 커머스 체크아웃</b><span class="small muted">화면 ${SCREENS.length} · 상태 ${SCREENS.reduce((n, x) => n + x.states.length, 0)}</span>
      <span class="progress" aria-label="검토 ${done}/${SCREENS.length}"><i style="width:${done / SCREENS.length * 100}%"></i></span><span class="small">검토 ${done}/${SCREENS.length}</span>
      <span class="spacer"></span><label class="small muted"><input type="checkbox" class="toggle" id="flags" ${board.flagsOnly ? 'checked' : ''}> 확인 필요만</label><a class="btn quiet" href="#board/setup">자료</a></div>
    ${board.left === false ? '' : `<nav class="outline" aria-label="화면">${list.map(x => `<a class="step-link" href="#board/${x.id}" aria-current="${x.id === s.id}"><span>${x.name}</span>
      ${x.flags ? `<span class="chip">확인 ${x.flags}</span>` : ''}<span style="margin-left:auto">${badge(...REVIEW[x.review])}</span></a>`).join('')}</nav>`}
    <section class="canvas board-main"><div class="panel board-sheet">
      <div class="panel-head"><h2>${s.name}</h2>${badge(...REVIEW[s.review])}<span class="spacer"></span><span class="small muted">진입: ${s.enter}</span></div>
      <div class="panel-body" style="display:grid;gap:16px"><p class="small muted">출처 <span class="chip">${SRC[s.id]}</span> <span class="chip">커밋 a1b2c3d · 빌드 #418</span></p>
      ${f ? `<div class="flag"><b>${f.kind}: ${f.title}</b>${[f.a, f.b].map(([w, t]) => `<div><span class="small muted">${w}</span><p>${t}</p></div>`).join('')}
        <div class="actions"><button class="btn small" data-res="a">${f.a[0].split(' ')[0]} 따름</button><button class="btn small" data-res="b">${f.b[0].split(' ')[0]} 따름</button><button class="btn quiet small" data-res="hold">나중에</button>
        <span class="small muted">이 동작에 의존하는 QA만 검토 대기로 둡니다.</span></div></div>` : ''}
      <div class="states">${s.states.map(([k, t], i) => `<button class="state" data-st="${i}" aria-current="${i === board.state}"><span class="chip">${k}</span><b>${t.split(' → ')[0]}</b>
        ${t.includes(' → ') ? `<span class="small muted">도달 후: ${t.split(' → ')[1]}</span>` : ''}<span class="small muted">근거 ${SRC[s.id].split(' · ')[i % 2]}</span></button>`).join('')}</div>
      <div class="actions"><button class="btn" id="gen">${icon('draft')}이 상태로 QA 초안 생성</button><button class="btn" id="design">디자인 기준</button></div>
      ${s.next.length ? `<div><h3>이어지는 화면</h3><div class="actions" style="margin-top:8px">${s.next.map(([why, to]) => `<a class="btn quiet" href="#board/${to}">${why} → ${SCREENS.find(x => x.id === to).name}</a>`).join('')}</div></div>` : ''}
      </div></div></section>
    ${board.panel ? `<aside class="inspector">${qaPanel(s)}</aside>` : ''}
    <div class="results"><span class="small muted">생성한 QA는 QA 목록에 초안으로 들어갑니다. 실행은 거기서 따로 합니다.</span><span class="spacer"></span>
      <button class="btn" id="hold">보류하고 다른 화면 보기</button><button class="btn primary" id="next">검토 완료 후 다음 화면</button></div></div>`;
  bindBoard(s);
}

function bindBoard(s) {
  const nextOpen = () => (SCREENS.find(x => x.review !== 'done' && x.id !== s.id) || s).id;
  $('#tg-left').onclick = () => { board.left = board.left === false; renderBoard(); };
  $('#flags').onchange =e => { board.flagsOnly = e.target.checked; renderBoard(); };
  $$('[data-st]').forEach(b => b.onclick = () => { board.state = Number(b.dataset.st); renderBoard(); });
  $$('[data-res]').forEach(b => b.onclick = () => { if (b.dataset.res !== 'hold') { s.flags = 0; delete FLAGS[s.id]; } renderBoard(); toast(b.dataset.res === 'hold' ? '보류했습니다. 관련 QA는 검토 대기로 남습니다.' : '근거를 정했습니다. 관련 QA 초안에 반영됩니다.'); });
  $('#gen').onclick = () => { board.panel = 'qa'; renderBoard(); };
  $('#design').onclick = () => { board.panel = 'design'; renderBoard(); };
  $('#hold').onclick = () => { s.review = 'hold'; location.hash = `#board/${nextOpen()}`; };
  $('#next').onclick = () => {
    if (s.flags) return toast(`확인할 항목 ${s.flags}개가 남아 있습니다. 정하거나 「보류하고 다른 화면 보기」를 쓰세요.`);
    s.review = 'done'; const n = nextOpen(); n === s.id ? (renderBoard(), toast('모든 화면을 검토했습니다.')) : location.hash = `#board/${n}`; };
  bindQaPanel(s);
}
