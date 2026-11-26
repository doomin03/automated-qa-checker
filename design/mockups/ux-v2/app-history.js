// 실행 기록 목록과 상세. 첫 줄에서 판정과 원인, 아래에서 단계·기대/실제, 맨 끝에 정보와 다음 행동.
const HEAD = { fail: i => `${String(i + 1).padStart(2, '0')} 단계에서 기대 값과 실제 값이 다릅니다`, infra: () => '실행 환경을 준비하지 못했습니다. QA 실패가 아닙니다', pass: () => '모든 단계를 통과했습니다', cancelled: () => '사용자가 실행을 중단했습니다', unrun: () => '실행되지 않은 단계가 있습니다' };
// 실행마다 블록 이름·실패 블록을 함께 저장한다(없으면 예시 데이터 기준).
const stepNames = r => r.names || (r.qa === 'login' ? LOGIN_STEPS.map(s => s.name) : r.st.map((_, i) => `단계 ${i + 1}`));
const failedStep = (r, i) => r.blocks?.[i] || LOGIN_STEPS[i];

function renderRuns(id) {
  const r = RUNS.find(x => x.id === id);
  if (r) return renderRun(r);
  $('#main').innerHTML = `<div class="page"><div class="page-head"><div><h1>실행 기록</h1><p class="muted">결과는 실행할 때의 문서 판에 묶입니다. 이후 수정해도 바뀌지 않습니다.</p></div></div>
    <section class="panel"><table class="table"><thead><tr><th>실행</th><th>QA</th><th>결과</th><th>단계</th><th>문서</th><th>대상</th><th class="num">소요</th><th class="num">시각</th></tr></thead><tbody>
    ${RUNS.map(x => `<tr data-href="#runs/${x.id}"><td class="mono">#${x.id}</td><td class="cell-title">${QAS.find(q => q.id === x.qa).name}</td><td>${badge(lastVerdict(x.st))}</td>
      <td>${strip(x.st)}</td><td class="mono small">${x.rev}</td><td class="muted">${x.target}</td><td class="num">${x.dur}</td><td class="num muted">${x.at}</td></tr>`).join('')}
    </tbody></table></section></div>`;
  $$('tr[data-href]').forEach(t => t.onclick = () => location.hash = t.dataset.href);
}

function renderRun(r) {
  const v = lastVerdict(r.st), bad = r.st.findIndex(s => s === 'fail' || s === 'infra'), names = stepNames(r), qa = QAS.find(q => q.id === r.qa);
  const passed = r.st.filter(s => s === 'pass').length;
  $('#main').innerHTML = `<div class="page">
    <a class="btn quiet" href="#runs" style="justify-self:start">← 실행 기록</a>
    <section class="panel verdict" data-s="${v}"><div class="panel-body verdict-body">
      <div>${badge(v)}<h1>${HEAD[v](bad)}</h1><p class="muted">${qa.name} · 실행 #${r.id} · 문서 ${r.rev} · ${r.target} · ${r.at}</p></div>
      <dl class="stats"><div><dt>통과</dt><dd>${passed}<small>/${r.st.length}</small></dd></div><div><dt>소요</dt><dd>${r.dur}</dd></div></dl></div></section>
    <div class="run-grid"><section class="panel"><div class="panel-head"><h2>단계별 결과</h2><span class="spacer"></span>${strip(r.st)}</div>
      <ol class="steps">${r.st.map((s, i) => `<li data-s="${s}"><span class="step-no">${String(i + 1).padStart(2, '0')}</span><span>${names[i]}</span>${badge(s)}
        ${i === bad && s === 'fail' && r.qa === 'login' ? `<div class="compare"><span class="small">기대</span><code>${esc(failedStep(r, i).value)}</code><span class="small">실제</span><code>${esc(failedStep(r, i).actual || '(다른 값)')}</code><span class="small muted">대상 ${esc(failedStep(r, i).target)} · 증거 이미지는 목업에서 생성하지 않습니다</span></div>` : ''}</li>`).join('')}</ol></section>
      <aside class="panel"><div class="panel-body" style="display:grid;gap:16px">
        ${v === 'fail' ? `<a class="btn primary" href="#work/${r.qa}" style="text-align:center;line-height:30px;text-decoration:none">실패 단계 편집</a>` : v === 'infra' ? '<button class="btn primary">실행 환경 점검</button>' : ''}
        <button class="btn" id="share">웹에 결과 공유</button>
        <dl class="kv"><dt>문서</dt><dd class="mono">${r.rev}</dd><dt>대상</dt><dd>${r.target}</dd><dt>실행 방식</dt><dd>이 PC에서 직접</dd><dt>공유</dt><dd id="share-state">아직 공유하지 않음</dd></dl>
        <details><summary class="small muted">실행 로그</summary><pre class="mono small">${r.st.map((s, i) => `step ${i + 1} ${s}`).join('\n')}</pre></details>
      </div></aside></div></div>`;
  $('#share').onclick = () => { $('#share-state').textContent = '방금 공유함 · 판정은 바뀌지 않음'; toast('결과를 웹에 공유했습니다.'); };
}
