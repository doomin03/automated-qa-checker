// 상태별 QA 초안 패널. 케이스 종류(기능·디자인·실기기)와 대상 기기·검사 종류를 따로 고른다. 생성은 실행하지 않는다.
const CASES = [
  { kind: '기능', target: '웹 · Chromium', check: '동작·문구 확인', how: '배송지 수정 열기 → 주소 비우기 → 저장 → 오류 문구 확인' },
  { kind: '디자인', target: '웹 · 390px', check: '수치 · 이미지 비교', how: '같은 상태를 승인 데이터로 재현' },
  { kind: '실기기', target: 'Android · Galaxy S23', check: '화면 비교', how: '지정 APK로 같은 상태 재현 → 실제 요소 확인' },
];
const AREAS = [['오류 문구 위 간격', '16px', '±1px', 'Figma 노드 812:40', 'ok'], ['오류 아이콘 영역', '이미지 비교', '차이 0.5% 이하', '승인 캡처 v2', 'ok'], ['저장 버튼 상태', '비활성 여부', '—', '충돌 해결 후 확정', 'draft']];
const caseXml = (s, st) => `<qa name="${s.name} · ${st[1].split(' → ')[0]}" target="web">\n  <!-- 출처: ${SRC[s.id]} · 커밋 a1b2c3d -->\n  <step type="열기" target="url" value="/address/edit"/>\n  <step type="입력" target="#address" value=""/>\n  <step type="선택" target="button[type=submit]"/>\n  <step type="확인" target=".field-error" value="주소를 입력해 주세요"/>\n</qa>`;

function qaPanel(s) {
  const st = s.states[board.state], tab = board.panel;
  return `<div class="tabs" role="tablist">${[['qa', 'QA 초안'], ['design', '디자인 기준']].map(([k, t]) => `<button class="tab" data-panel="${k}" aria-selected="${tab === k}">${t}</button>`).join('')}
    <span class="spacer" style="flex:1"></span><button class="btn quiet small" id="close" aria-label="닫기">닫기</button></div>
    <div class="insp-body"><div><h2>${s.name}</h2><p class="small muted">${st[0]} · ${st[1].split(' → ')[0]}</p></div>
    ${tab === 'qa' ? `<label class="field">범위<select class="select" id="scope"><option>이 상태</option><option>이 화면의 모든 상태</option><option>프로젝트 전체</option></select></label>
      <div class="cases">${CASES.map((c, i) => `<label class="case"><input type="checkbox" data-case="${i}" ${i < 2 ? 'checked' : ''}><b>${c.kind}</b>
        <span class="small">대상 <span class="chip">${c.target}</span> 검사 <span class="chip">${c.check}</span></span><span class="small muted">${c.how}</span></label>`).join('')}</div>
      <details open><summary class="small muted">XML 미리보기 · 기능</summary><pre class="mono small">${esc(caseXml(s, st))}</pre></details>
      ${FLAGS[s.id] ? '<div class="notice warn small">충돌이 남아 있어 저장 버튼에 의존하는 케이스는 검토 대기로 만들어집니다.</div>' : ''}
      <button class="btn primary" id="make-qa">QA 초안 만들기</button><p class="small muted">만든 QA는 실행되지 않습니다. QA 목록에서 검사 후 따로 실행합니다.</p>`
    : `<p class="small muted">같은 화면·상태의 디자인 비교 기준입니다. 승인 기준을 바꾸면 검토 이력에 남습니다.</p>
      ${s.id !== 'edit' ? '<p class="empty">아직 이 상태의 비교 영역이 없습니다.</p>' : ''}
      <table class="table" ${s.id === 'edit' ? '' : 'hidden'}><thead><tr><th>영역</th><th>기준</th><th>허용</th></tr></thead><tbody>${AREAS.map(([a, v, t, src, s2]) => `<tr><td><div class="cell-title">${a}</div><div class="cell-sub">${src}</div></td><td>${v}</td><td>${s2 === 'ok' ? t : badge('draft', '미확정')}</td></tr>`).join('')}</tbody></table>
      <div class="actions"><button class="btn small">+ 비교 영역</button><button class="btn small">승인 캡처 바꾸기</button></div>`}</div>`;
}

function bindQaPanel(s) {
  $$('[data-panel]').forEach(b => b.onclick = () => { board.panel = b.dataset.panel; renderBoard(); });
  $('#close')?.addEventListener('click', () => { board.panel = null; renderBoard(); });
  $('#make-qa')?.addEventListener('click', () => {
    const picked = $$('[data-case]:checked').map(c => CASES[c.dataset.case]), st = s.states[board.state][1].split(' → ')[0];
    if (!picked.length) return toast('케이스를 하나 이상 고르세요.');
    picked.forEach(c => QAS.push({ id: `sb-${QAS.length}`, name: `${s.name} · ${st} (${c.kind})`, desc: `스토리보드에서 생성 · ${c.target}`, src: `스토리보드 · ${s.name}`, doc: 'draft', rev: 'r1', last: null, at: '방금' }));
    toast(`QA ${picked.length}개를 초안으로 추가했습니다. 실행은 QA 목록에서 따로 합니다.`);
  });
}
