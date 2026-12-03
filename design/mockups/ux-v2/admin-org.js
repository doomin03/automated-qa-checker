// 사용자·권한(A07)·Agent·리소스(A08)·감사와 알림(A06). A07·A08 웹 화면은 계획 단계다.
adm.auditTab = 'audit';
const ROLES = ['viewer', 'qa_tester', 'qa_editor', 'qa_manager'];
const PERMS = [['결과 조회', [1, 1, 1, 1]], ['실행 요청·예약', [0, 1, 0, 1]], ['초안 작성', [0, 0, 1, 1]], ['검수·게시', [0, 0, 0, 1]], ['사용자 관리', [0, 0, 0, 1]]];
const AUDIT = [['10:31', '최유나', '실행 요청', '결제 전 장바구니 점검 v2.1.0'], ['09:40', '이도윤', '초안 제출', '로컬 로그인 QA v1.4.0'], ['09:00', '예약', '실행 시작', '주간 회귀 Suite v4'], ['어제 18:02', '운영자 A', '역할 변경', '박서준 viewer → qa_tester'], ['어제 11:20', '운영자 A', '초안 제출', '주간 회귀 Suite v5']];
const ALERTS = [{ at: '10:13', text: '#206 로컬 로그인 QA FAIL', ch: 'Slack #qa-alerts', ok: false }, { at: '09:49', text: '#205 모바일 첫 실행 확인 환경 오류', ch: 'Slack #qa-alerts', ok: true }, { at: '어제 15:11', text: '#203 비밀번호 재설정 메일 PASS', ch: '메일 · 커머스 QA', ok: true }];
const planNote = what => `<div class="notice warn">계획 화면입니다. ${what}</div>`;

function renderMembers() {
  const c = can();
  $('#main').innerHTML = page('사용자·권한', '역할은 프로젝트마다 하나입니다.', `<button class="btn primary" ${c.admin ? '' : 'disabled'}>사용자 초대</button>`, `
    ${planNote('사용자·멤버십 서버 API는 구현됐고 이 웹 화면은 후속 구현 대상입니다.')}
    <section class="panel"><table class="table"><thead><tr><th>사용자</th><th>팀</th><th>역할</th><th class="num">사용</th></tr></thead><tbody>
    ${MEMBERS.map((m, i) => { const lock = !c.admin || m.name === '운영자 A'; return `<tr><td><div class="cell-title">${m.name}</div><div class="cell-sub">${m.mail}</div></td><td>${m.team}</td>
      <td><select class="select" data-role="${i}" ${lock ? 'disabled' : ''} aria-label="${m.name} 역할">${ROLES.map(r => `<option ${r === m.role ? 'selected' : ''}>${r}</option>`).join('')}</select>${m.name === '운영자 A' ? '<div class="cell-sub">내 역할은 바꿀 수 없음</div>' : ''}</td>
      <td class="num"><input type="checkbox" class="toggle" data-on="${i}" ${m.on ? 'checked' : ''} ${lock ? 'disabled' : ''} aria-label="${m.name} 사용"></td></tr>`; }).join('')}</tbody></table></section>
    <section class="panel"><div class="panel-head"><h2>역할별 권한</h2></div><table class="table matrix"><thead><tr><th>권한</th>${ROLES.map(r => `<th class="mono small">${r}</th>`).join('')}</tr></thead><tbody>
    ${PERMS.map(([p, v]) => `<tr><td>${p}</td>${v.map(x => `<td>${x ? '<span aria-label="가능">✓</span>' : '<span class="muted" aria-label="불가">–</span>'}</td>`).join('')}</tr>`).join('')}</tbody></table>
    <p class="panel-body small muted">기획 문서(A01~A06)의 역할 정의 기준입니다. 상위 역할이 하위 권한을 포함하는지는 서버 RBAC 정의로 확인이 필요합니다.</p></section>`);
  $$('[data-role]').forEach(s => s.onchange = () => { const m = MEMBERS[s.dataset.role]; toast(`${m.name}의 역할을 ${s.value}(으)로 바꿨습니다. 감사 기록에 남습니다.`); m.role = s.value; });
  $$('[data-on]').forEach(t => t.onchange = () => { MEMBERS[t.dataset.on].on = t.checked; toast(t.checked ? '사용을 켰습니다.' : '사용을 껐습니다. 진행 중인 실행은 계속됩니다.'); });
}

function renderAgents() {
  const c = can(), S = { on: '대기', busy: '실행 중', off: '응답 없음' };
  $('#main').innerHTML = page('Agent·리소스', '서버 실행을 맡는 Agent와 기기입니다.', '', `${planNote('Agent 등록·기기 재고 계약은 후속 범위입니다.')}
    <section class="panel"><table class="table"><thead><tr><th>Agent</th><th>상태</th><th>대상</th><th>현재 실행</th><th class="num">마지막 응답</th><th></th></tr></thead><tbody>
    ${AGENTS.map(a => `<tr><td class="mono">${a.name}</td><td><span class="agent-dot" data-s="${a.s}">${S[a.s]}</span></td><td>${a.labels.map(l => `<span class="chip">${l}</span>`).join(' ')}</td>
      <td class="mono">${a.run ? `<a href="#runs">${a.run}</a>` : '<span class="muted">–</span>'}</td><td class="num muted">${a.seen}</td>
      <td class="num">${a.s === 'off' && c.admin ? '<button class="btn small" data-ping>연결 점검</button>' : ''}</td></tr>`).join('')}</tbody></table></section>`);
  go('[data-ping]', () => toast('연결 점검을 요청했습니다. 응답이 오면 상태가 바뀝니다.'));
}

function renderAudit() {
  const tab = adm.auditTab, c = can();
  $('#main').innerHTML = page('감사·알림', '누가 무엇을 바꿨는지와 결과 알림 전달 상태입니다.', '', `<section class="panel"><div class="panel-head"><div class="tabs" role="tablist">
    ${[['audit', '감사 기록'], ['alerts', '알림 전달']].map(([k, t]) => `<button class="tab" data-t="${k}" aria-selected="${tab === k}">${t}</button>`).join('')}</div></div>
    ${tab === 'audit' ? `<table class="table"><thead><tr><th>시각</th><th>누가</th><th>무엇을</th><th>대상</th></tr></thead><tbody>${AUDIT.map(([a, b, d, e]) => `<tr><td class="muted">${a}</td><td>${b}</td><td>${d}</td><td>${e}</td></tr>`).join('')}</tbody></table>`
    : `<table class="table"><thead><tr><th>시각</th><th>알림</th><th>채널</th><th>전달</th><th></th></tr></thead><tbody>${ALERTS.map((a, i) => `<tr><td class="muted">${a.at}</td><td>${a.text}</td><td>${a.ch}</td>
      <td>${a.ok ? badge('ok', '전달됨') : badge('fail', '전달 실패')}</td><td class="num">${!a.ok && c.admin ? `<button class="btn small" data-retry="${i}">다시 보내기</button>` : ''}</td></tr>`).join('')}</tbody></table>`}</section>`);
  go('[data-t]', b => { adm.auditTab = b.dataset.t; renderAudit(); });
  go('[data-retry]', b => { ALERTS[b.dataset.retry].ok = true; renderAudit(); toast('알림을 다시 보냈습니다.'); });
}
