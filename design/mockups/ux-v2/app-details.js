// 오른쪽 세부 정보: 선택한 블록의 속성(고치면 XML·그래프에 바로 반영) + 실패 비교 + 화면 미리보기, 또는 AI 제안.
function details() {
  const s = STEPS[work.sel] || STEPS[0], st = work.st?.[work.sel] || '';
  const tabs = [['props', '세부 정보'], ['ai', 'AI 제안']].map(([k, t]) => `<button class="tab" data-tab="${k}" aria-selected="${work.tab === k}">${t}</button>`).join('');
  if (work.tab === 'ai') return `<div class="tabs" role="tablist">${tabs}</div><div class="insp-body">${aiPanel()}</div>`;
  return `<div class="tabs" role="tablist">${tabs}</div><div class="insp-body">
    ${st === 'fail' ? `<div class="compare"><b>이 블록에서 실패했습니다</b><span class="small">기대</span><code>${esc(s.value)}</code><span class="small">실제</span><code>${esc(s.actual || '(다른 값)')}</code></div>` : ''}
    <div><span class="chip">${s.type}</span><h2 style="margin-top:8px">${pad(work.sel + 1)} ${esc(s.name)}</h2></div>
    <label class="field">이름<input class="input edit" data-k="name" value="${esc(s.name)}" ${work.running ? 'disabled' : ''}></label>
    <label class="field">대상<input class="input mono edit" data-k="target" value="${esc(s.target)}" ${work.running ? 'disabled' : ''}></label>
    ${!['선택', '증거'].includes(s.type) ? `<label class="field">${s.type === '확인' ? '기대 값' : '값'}<input class="input edit" data-k="value" value="${esc(s.value)}" ${work.running ? 'disabled' : ''}></label>` : ''}
    <p class="small muted">고치면 XML과 그래프에 바로 반영되고, 다시 검사해야 실행할 수 있습니다.</p>
    ${preview()}</div>`;
}

const aiPanel = () => `<div class="notice warn small"><span>Codex CLI가 연결되지 않았습니다.</span><span class="spacer"></span><button class="btn quiet small">설정</button></div>
  <label class="field">범위<span class="segmented"><button class="tab" aria-selected="true">선택한 블록</button><button class="tab">이 상태 전체</button></span></label>
  <label class="field">요청<textarea placeholder="예: 로그인 성공을 확인한 뒤 화면 증거를 남겨 주세요."></textarea></label>
  <button class="btn" disabled>제안 받기</button>
  <p class="small muted">제안은 적용 전에 전체 변경을 보여 줍니다. 적용해도 실행되지 않으며 다시 검사해야 합니다.</p>`;

function bindDetails() {
  $$('[data-tab]').forEach(b => b.onclick = () => { work.tab = b.dataset.tab; renderWork(); });
  $$('.edit').forEach(el => el.onchange = () => { STEPS[work.sel][el.dataset.k] = el.value; invalidate(); renderWork(); });
}
