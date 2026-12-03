// 관리 앱: 라우팅·역할·운영 개요·검수. 실행 계열은 admin-ops.js, 조직·기록은 admin-org.js.
const adm = { role: 'qa_manager', draft: 'd1' };
const can = () => ({ publish: adm.role === 'qa_manager', run: adm.role !== 'viewer', admin: adm.role === 'qa_manager' });
const DSTATE = { wait: ['draft', '검수 대기'], changes: ['infra', '변경 요청'], published: ['ok', '게시됨'] };
const page = (title, sub, actions, body) => `<div class="page"><div class="page-head"><div><h1>${title}</h1><p class="muted">${sub}</p></div><span class="spacer"></span>${actions}</div>${body}</div>`;
const go = (sel, fn) => $$(sel).forEach(el => el.onclick = () => fn(el));

function renderOverview() {
  const running = ADMIN_RUNS.filter(r => r.s === 'running').length, online = AGENTS.filter(a => a.s !== 'off').length;
  const stat = (href, label, val, note, s = '') => `<a class="stat" href="${href}" data-s="${s}"><dt>${label}</dt><dd>${val}</dd><span class="note">${note}</span></a>`;
  const todo = (b, text, label, href) => `<li>${b}<span>${text}</span><a class="btn" href="${href}">${label}</a></li>`;
  $('#main').innerHTML = page('운영 개요', '11월 26일 · 커머스 품질 검증', '', `
    <dl class="panel stats-row">${stat('#review', '검수 대기', DRAFTS.filter(d => d.state === 'wait').length, '가장 오래된 것 어제 11:20')}${stat('#runs', '진행 중 실행', running, '예약 1 · 요청 1')}
      ${stat('#triage', '24시간 실패', ADMIN_RUNS.filter(r => r.s === 'fail').length, '환경 오류 1 · 불확실 종료 1은 따로 셈', 'fail')}${stat('#agents', 'Agent 온라인', `${online}/${AGENTS.length}`, 'agent-android-01 응답 없음')}</dl>
    <div class="two"><section class="panel"><div class="panel-head"><h2>지금 처리할 일</h2></div><ul class="todo">
      ${todo(badge('uncertain'), '<b>#204 주간 회귀 Suite</b>가 불확실하게 끝났습니다. 결과를 확정하기 전에 확인하세요.', '확인', '#runs')}
      ${todo(badge('draft', '검수'), '<b>로컬 로그인 QA v1.4.0</b> 초안이 검수를 기다립니다 · 이도윤', '검수', '#review/d1')}
      ${todo(badge('infra'), '<b>agent-android-01</b>이 42분째 응답하지 않습니다. 모바일 예약이 멈췄습니다.', 'Agent 보기', '#agents')}
      ${todo(badge('fail', '알림 실패'), 'Slack <b>#qa-alerts</b> 알림 1건을 전달하지 못했습니다.', '알림 보기', '#audit')}</ul></section>
    <section class="panel"><div class="panel-head"><h2>최근 실행</h2><span class="spacer"></span><a class="btn quiet" href="#runs">전체 보기</a></div>
      <table class="table"><tbody>${ADMIN_RUNS.slice(0, 5).map(r => `<tr data-href="#runs"><td><div class="cell-title">${r.name}</div><div class="cell-sub">#${r.id} · ${r.by}</div></td><td>${badge(r.s)}</td><td>${strip(r.st)}</td><td class="num muted">${r.at}</td></tr>`).join('')}</tbody></table></section></div>`);
  go('tr[data-href]', t => location.hash = t.dataset.href);
}

function renderReview(id) {
  if (id) adm.draft = id;
  const d = DRAFTS.find(x => x.id === adm.draft), c = can(), blocked = d.mine || !c.publish || d.state !== 'wait';
  $('#main').innerHTML = page('검수 대기', '작성자와 다른 qa_manager가 승인해야 게시됩니다. 게시된 버전은 바뀌지 않습니다.', '', `
    <section class="panel split"><div class="list">${DRAFTS.map(x => `<button class="list-item" data-id="${x.id}" aria-current="${x.id === d.id}">
      <span class="cell-title">${x.qa} <span class="mono small muted">${x.to}</span></span><span class="cell-sub">${x.summary}</span><span class="cell-sub">${badge(...DSTATE[x.state])} ${x.author} · ${x.at}</span></button>`).join('')}</div>
    <div class="detail"><div><h2>${d.qa}</h2><p class="muted">${d.from} → ${d.to} 초안 · ${d.author} · ${d.at}</p></div>
      <p>${d.summary}</p><div class="actions">${badge('ok', 'XML 검사 통과')}${badge(...DSTATE[d.state])}</div>
      ${d.mine ? '<div class="notice warn">직접 작성한 초안은 승인할 수 없습니다. 다른 qa_manager의 검수가 필요합니다.</div>' : ''}
      ${!c.publish ? `<div class="notice">검수와 게시는 qa_manager만 할 수 있습니다. 지금 역할: ${adm.role}</div>` : ''}
      ${d.diff.length ? `<pre class="diff">${d.diff.map(([k, l]) => `<span class="${k === '+' ? 'add' : k === '-' ? 'del' : ''}">${k} ${esc(l)}</span>`).join('')}</pre>` : '<p class="empty">작성자가 변경 요청을 반영하는 중입니다.</p>'}
      <div class="actions"><button class="btn" id="changes" ${blocked ? 'disabled' : ''}>변경 요청</button><button class="btn primary" id="approve" ${blocked ? 'disabled' : ''}>승인하고 ${d.to} 게시</button></div></div></section>`);
  go('[data-id]', b => location.hash = `#review/${b.dataset.id}`);
  $('#approve').onclick = () => { d.state = 'published'; renderReview(); toast(`${d.to}을 게시했습니다. 이 버전은 더 이상 바뀌지 않습니다.`); };
  $('#changes').onclick = () => { d.state = 'changes'; renderReview(); toast('작성자에게 변경을 요청했습니다.'); };
}

const VIEWS = { overview: renderOverview, review: renderReview, runs: () => renderRunsAdmin(), triage: () => renderTriage(), schedules: () => renderSchedules(), members: () => renderMembers(), agents: () => renderAgents(), audit: () => renderAudit() };
addEventListener('DOMContentLoaded', () => {
  initTheme();
  const setRole = () => { adm.role = $('#role').value; $('#me').textContent = `운영자 A · ${adm.role}`; };
  setRole(); // 새로고침 뒤 브라우저가 복원한 선택값과 맞춘다
  $('#tg-side').onclick = e => { const slim = $('.admin').classList.toggle('slim'); e.currentTarget.setAttribute('aria-pressed', !slim); };
  $('#role').onchange = () => { setRole(); dispatchEvent(new HashChangeEvent('hashchange')); };
  router((view, id) => { view = VIEWS[view] ? view : 'overview'; $$('[data-nav]').forEach(a => a.dataset.nav === view ? a.setAttribute('aria-current', 'page') : a.removeAttribute('aria-current')); VIEWS[view](id); });
});
