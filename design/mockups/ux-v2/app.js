// Desktop 앱 목업: 데이터·라우팅·QA 목록. 작업 공간은 app-work.js, 실행 기록은 app-runs.js.
const QAS = [
  { id: 'login', name: '로컬 로그인 QA', desc: '로그인부터 환영 문구 확인까지', src: '공용 v1.3.0', doc: 'draft', rev: 'r2', last: ['pass', 'pass', 'pass', 'pass', 'fail', 'unrun'], at: '오늘 10:12' },
  { id: 'cart', name: '결제 전 장바구니 점검', desc: '수량 변경 후 예상 금액 확인', src: '공용 v2.1.0', update: 'v2.2.0', doc: 'ok', rev: 'r3', last: Array(8).fill('pass'), at: '11월 25일' },
  { id: 'mobile', name: '모바일 첫 실행 확인', desc: '시작 화면과 접근 권한', src: '공용 v1.0.2', doc: 'ok', rev: 'r1', last: ['infra', 'unrun', 'unrun', 'unrun'], at: '11월 24일' },
  { id: 'profile', name: '사용자 프로필 수정', desc: '필수 입력과 변경 유지', src: '직접 작성', doc: 'draft', rev: 'r1', last: null, at: '11월 22일' },
  { id: 'reset', name: '비밀번호 재설정 메일', desc: '재설정 링크 발송과 만료', src: '직접 작성', doc: 'ok', rev: 'r4', last: Array(5).fill('pass'), at: '11월 20일' },
];
const lastVerdict = l => !l ? null : l.includes('fail') ? 'fail' : l.includes('infra') ? 'infra' : l.includes('cancelled') ? 'cancelled' : l.every(s => s === 'pass') ? 'pass' : 'unrun';
const app = { filter: 'all', query: '' };

function renderHome() {
  const rows = QAS.filter(q => (app.filter === 'all' || (app.filter === 'fail' ? ['fail', 'infra'].includes(lastVerdict(q.last)) : q.doc === 'draft'))
    && q.name.includes(app.query));
  const upd = QAS.find(q => q.update);
  $('#main').innerHTML = `<div class="page">
    <div class="page-head"><div><h1>커머스 품질 검증</h1><p class="muted">로컬 프로젝트 · QA ${QAS.length}개 · 실패 ${QAS.filter(q => lastVerdict(q.last) === 'fail').length}개</p></div>
      <span class="spacer"></span><button class="btn">${icon('download')}XML 가져오기</button><a class="btn" href="#board/setup">${icon('board')}AI로 스토리보드 만들기</a><button class="btn primary" id="new-qa">${icon('plus')}새 QA</button></div>
    ${upd ? `<div class="notice"><span>공용 <b>${upd.name}</b> ${upd.update}이 게시되었습니다. 내 초안 ${upd.rev}은 그대로 유지됩니다.</span>
      <span class="spacer"></span><button class="btn quiet">변경 비교</button><button class="btn" id="receive">새 버전 받기</button></div>` : ''}
    <section class="panel">
      <div class="panel-head"><div class="tabs" role="tablist">
        ${[['all', '전체'], ['fail', '실패·오류'], ['draft', '검사 전 초안']].map(([k, t]) => `<button class="tab" role="tab" data-filter="${k}" aria-selected="${app.filter === k}">${t}</button>`).join('')}
        </div><span class="spacer"></span><input class="input" id="q" placeholder="QA 이름 검색" value="${esc(app.query)}" aria-label="QA 이름 검색"></div>
      ${rows.length ? `<table class="table"><thead><tr><th>이름</th><th>출처</th><th>문서</th><th>마지막 실행</th><th class="num">수정</th></tr></thead><tbody>
        ${rows.map(q => `<tr data-href="#work/${q.id}"><td><div class="cell-title">${q.name}</div><div class="cell-sub">${q.desc}</div></td>
          <td>${q.src}${q.update ? ` <span class="chip">새 버전 ${q.update}</span>` : ''}</td>
          <td>${q.doc === 'ok' ? badge('ok') : badge('draft', '검사 전')} <span class="small muted mono">${q.rev}</span></td>
          <td>${q.last ? `${badge(lastVerdict(q.last))} ${strip(q.last)}` : '<span class="muted small">실행 기록 없음</span>'}</td>
          <td class="num muted">${q.at}</td></tr>`).join('')}</tbody></table>`
        : '<p class="empty">조건에 맞는 QA가 없습니다. 필터를 바꾸거나 검색어를 지워 보세요.</p>'}
    </section></div>`;
  $$('[data-filter]').forEach(b => b.onclick = () => { app.filter = b.dataset.filter; renderHome(); });
  $('#q').oninput = e => { app.query = e.target.value; renderHome(); const q = $('#q'); q.focus(); q.setSelectionRange(99, 99); };
  $$('tr[data-href]').forEach(r => r.onclick = () => location.hash = r.dataset.href);
  $('#receive')?.addEventListener('click', () => toast('새 버전을 별도 초안으로 받았습니다. 실행은 하지 않습니다.'));
  $('#new-qa').onclick = () => toast('새 QA 만들기 — 목업 범위 밖');
}

addEventListener('DOMContentLoaded', () => {
  initTheme();
  router((view, id) => {
    view = view || 'home';
    $$('[data-nav]').forEach(a => a.setAttribute('aria-selected', a.dataset.nav === view));
    if (view === 'work') return renderWork(id);
    if (view === 'runs') return renderRuns(id);
    if (view === 'board') return id === 'setup' ? renderBoardSetup() : renderBoard(id);
    renderHome();
  });
});
