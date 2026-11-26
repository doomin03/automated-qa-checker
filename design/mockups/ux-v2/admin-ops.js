// 실행 운영(A05)·업무와 비교(A03)·예약(A04). 업무 상태와 테스트 판정은 섞지 않는다.
adm.runFilter = 'all';
const RUN_TABS = [['all', '전체'], ['running', '실행 중'], ['fail', '실패'], ['infra', '환경 오류'], ['uncertain', '불확실 종료']];
const WORK_STATES = ['미확인', '조사 중', '수정 대기', '완료'];

function renderRunsAdmin() {
  const c = can(), rows = ADMIN_RUNS.filter(r => adm.runFilter === 'all' || r.s === adm.runFilter);
  const act = r => r.s === 'running' && c.run ? `<button class="btn small" data-cancel="${r.id}">취소 요청</button>`
    : r.s === 'uncertain' && c.admin ? `<button class="btn small" data-recover="${r.id}">결과 다시 받기</button>` : '';
  $('#main').innerHTML = page('실행 운영', 'Desktop 종료와 관계없이 서버 Agent가 실행합니다. 불확실 종료는 PASS로 세지 않습니다.', '', `
    <section class="panel"><div class="panel-head"><div class="tabs" role="tablist">${RUN_TABS.map(([k, t]) => `<button class="tab" data-f="${k}" aria-selected="${adm.runFilter === k}">${t}</button>`).join('')}</div></div>
    ${rows.length ? `<table class="table"><thead><tr><th>실행</th><th>QA·Suite</th><th>Agent</th><th>상태</th><th>단계</th><th class="num">시작</th><th></th></tr></thead><tbody>
    ${rows.map(r => `<tr><td class="mono">#${r.id}</td><td><div class="cell-title">${r.name}</div><div class="cell-sub">${r.by}</div></td><td class="mono small">${r.agent}</td>
      <td>${badge(r.s)}${r.s === 'uncertain' ? '<div class="cell-sub">Agent 연결이 끊겨 끝났는지 알 수 없음</div>' : ''}</td><td>${strip(r.st)}</td><td class="num muted">${r.at}</td><td class="num">${act(r)}</td></tr>`).join('')}</tbody></table>`
    : '<p class="empty">이 상태의 실행이 없습니다.</p>'}</section>`);
  go('[data-f]', b => { adm.runFilter = b.dataset.f; renderRunsAdmin(); });
  go('[data-cancel]', b => { const r = ADMIN_RUNS.find(x => x.id === b.dataset.cancel); r.s = 'cancelled'; r.st = r.st.map(s => s === 'running' ? 'cancelled' : s); renderRunsAdmin(); toast('취소를 요청했습니다. 진행한 단계 결과는 남습니다.'); });
  go('[data-recover]', () => toast('Agent에 결과를 다시 보내도록 요청했습니다. 받기 전까지 판정은 비어 있습니다.'));
}

function renderTriage() {
  const c = can(), dis = c.run ? '' : 'disabled';
  $('#main').innerHTML = page('업무·비교', '실패를 누가 어디까지 봤는지 관리합니다.', '', `
    <div class="notice">업무 상태는 테스트 판정을 바꾸지 않습니다. FAIL을 「완료」로 닫아도 결과는 FAIL로 남습니다.</div>
    <section class="panel"><table class="table"><thead><tr><th>실행</th><th>QA</th><th>판정</th><th>담당자</th><th>업무 상태</th><th>비교 기준</th></tr></thead><tbody>
    ${TRIAGE.map(t => `<tr><td class="mono">#${t.run}</td><td class="cell-title">${t.qa}</td><td>${badge(t.s)}</td>
      <td><select class="select" ${dis} aria-label="담당자"><option value="">미지정</option>${MEMBERS.filter(m => m.on).map(m => `<option ${m.name === t.owner ? 'selected' : ''}>${m.name}</option>`).join('')}</select></td>
      <td><select class="select" ${dis} aria-label="업무 상태">${WORK_STATES.map(w => `<option ${w === t.state ? 'selected' : ''}>${w}</option>`).join('')}</select></td>
      <td><span class="mono small">${t.base}</span> <button class="btn quiet small" data-cmp="${t.run}">비교</button></td></tr>`).join('')}</tbody></table></section>`);
  $$('#main select').forEach(s => s.onchange = () => toast('업무를 저장했습니다. 판정은 그대로입니다.'));
  go('[data-cmp]', b => toast(`#${b.dataset.cmp}과 기준 실행은 05 단계만 다릅니다.`));
}

function renderSchedules() {
  const c = can();
  $('#main').innerHTML = page('예약', '고정된 버전만 예약할 수 있습니다. 예약 실행도 결과는 실행 운영에 쌓입니다.', `<button class="btn primary" ${c.run ? '' : 'disabled'}>예약 추가</button>`, `
    <section class="panel"><table class="table"><thead><tr><th>예약</th><th>주기</th><th>다음 실행</th><th>최근 5회</th><th class="num">사용</th></tr></thead><tbody>
    ${SCHEDULES.map((s, i) => `<tr><td><div class="cell-title">${s.name}</div><div class="cell-sub">${s.target}</div></td><td>${s.cron}</td><td class="${s.on ? '' : 'muted'}">${s.on ? s.next : '일시 중지됨'}</td>
      <td>${strip(s.recent)}</td><td class="num"><input type="checkbox" class="toggle" data-i="${i}" ${s.on ? 'checked' : ''} ${c.run ? '' : 'disabled'} aria-label="${s.name} 사용"></td></tr>`).join('')}</tbody></table></section>`);
  $$('.toggle').forEach(t => t.onchange = () => { const s = SCHEDULES[t.dataset.i]; s.on = t.checked; renderSchedules(); toast(s.on ? `${s.name} 예약을 다시 켰습니다.` : `${s.name} 예약을 멈췄습니다. 진행 중인 실행은 계속됩니다.`); });
}
