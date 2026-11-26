// QA 블록 그래프: 「QA 시작」에서 블록이 실행 선으로 이어지고, 준비·동작·검증 묶음 프레임이 뒤에 깔린다. 스토리보드 단계면 화면 그래프를 그린다.
const BP = { W: 236, GAP: 52, X0: 252, Y: 96, H: 340 };
const BP_TYPE = { 열기: ['open', 'open'], 입력: ['input', 'type'], 선택: ['click', 'pointer'], 확인: ['assert', 'checkc'], 증거: ['evidence', 'camera'] };
const PHASE = t => t === '선택' ? '동작' : t === '확인' || t === '증거' ? '검증' : '준비';
const nodeX = i => BP.X0 + i * (BP.W + BP.GAP);
const worldW = () => work.level === 'story' ? SN.WORLD_W : nodeX(STEPS.length) + 200;

function phases() {
  const g = [];
  STEPS.forEach((s, i) => { const p = PHASE(s.type); if (g.length && g.at(-1).p === p) g.at(-1).end = i; else g.push({ p, start: i, end: i }); });
  return g;
}

function qaNode(s, i, st) {
  const [kind, ico] = BP_TYPE[s.type] || BP_TYPE.열기, fail = st === 'fail';
  const field = (label, pin, val, cls = '') => `<div class="bp-row"><i class="pin data" data-t="${pin}"></i><span>${label}</span></div><div class="bp-field ${cls}">${esc(val)}</div>`;
  return `<button class="bp-node" data-sel="${i}" data-type="${kind}" data-s="${st}" aria-current="${i === work.sel}" style="left:${nodeX(i)}px;top:${BP.Y}px;width:${BP.W}px">
    <div class="bp-head"><i class="pin exec in"></i><span class="bp-ico">${icon(ico)}</span><span class="bp-name">${esc(s.name)}</span><span class="bp-no">${pad(i + 1)}</span>
      ${st ? `<span class="bp-stat" data-s="${st}" title="${LABEL[st]}"></span>` : ''}<i class="pin exec out"></i></div>
    <div class="bp-body">${field('대상', 'target', s.target, 'mono')}
      ${s.value ? field(s.type === '확인' ? '기대 값' : '값', s.value.startsWith('secretRef') ? 'secret' : 'text', s.value, fail ? 'bad' : '') : ''}
      ${fail ? `<div class="bp-actual">실제 · ${esc(s.actual || '(다른 값)')}</div>` : ''}</div></button>`;
}

function graph() {
  if (work.level === 'story') return storyGraph();
  const z = work.zoom, w = worldW(), n = STEPS.length, y = BP.Y + 20, st = i => work.st?.[i] || '';
  const ws = i => { const a = i < 0 ? (work.st ? 'pass' : '') : st(i), b = st(i + 1); return a === 'pass' ? (b === 'running' ? 'running' : 'pass') : a ? 'dim' : ''; };
  const wires = STEPS.map((_, i) => `<path class="wire" data-s="${ws(i - 1)}" d="M${i ? nodeX(i - 1) + BP.W : 208} ${y}H${nodeX(i)}"/>`)
    .concat(`<path class="wire ghost" d="M${nodeX(n - 1) + BP.W} ${y}H${nodeX(n)}"/>`);
  const frames = phases().map(g => `<div class="bp-comment" data-p="${g.p}" style="left:${nodeX(g.start) - 18}px;top:${BP.Y - 48}px;width:${nodeX(g.end) + BP.W - nodeX(g.start) + 36}px;height:${BP.H - BP.Y + 16}px"><span>${g.p}</span><span class="n">블록 ${g.end - g.start + 1}</span></div>`);
  return `<div class="bp-sizer" style="width:${w * z}px;height:${BP.H * z}px"><div class="bp-world" style="width:${w}px;height:${BP.H}px;transform:scale(${z})">
    ${frames.join('')}<svg class="bp-wires" width="${w}" height="${BP.H}" aria-hidden="true">${wires.join('')}</svg>
    <div class="bp-node event" style="left:40px;top:${BP.Y}px;width:168px"><div class="bp-head"><span class="bp-ico">${icon('play')}</span><span class="bp-name">QA 시작</span><i class="pin exec out"></i></div>
      <div class="bp-body"><div class="bp-row">${esc(flowOf(work.flow).st.name)}</div></div></div>
    ${STEPS.map((s, i) => qaNode(s, i, st(i))).join('')}
    <button class="bp-ghost" id="add-block" style="left:${nodeX(n)}px;top:${BP.Y}px">${icon('plus')}블록 추가</button></div></div>`;
}

function bindGraph() {
  const g = $('#graph');
  $$('#graph [data-sel]').forEach(b => b.onclick = () => { work.sel = Number(b.dataset.sel); renderWork(); });
  $('#add-block')?.addEventListener('click', () => { if (work.running) return; STEPS.push(blk('확인', '새 확인 블록', '#selector', '기대 문구')); work.sel = STEPS.length - 1; invalidate(); renderWork(); });
  $$('[data-zoom]').forEach(b => b.onclick = () => {
    const k = b.dataset.zoom;
    work.zoom = k === 'fit' ? Math.min(1, (g.clientWidth - 16) / worldW()) : Math.max(.4, Math.min(1.5, work.zoom + (k === '+' ? .1 : -.1)));
    g.innerHTML = graph(); $('#zoom-label').textContent = `${Math.round(work.zoom * 100)}%`; bindGraph(); bindWork.enter();
  });
  // 선택한 블록(실패하면 실패 블록)이 화면 밖이면 가운데로 가져온다.
  if (work.level === 'qa') { const x = nodeX(work.sel) * work.zoom, wd = BP.W * work.zoom; if (x < g.scrollLeft || x + wd > g.scrollLeft + g.clientWidth) g.scrollLeft = x - (g.clientWidth - wd) / 2; }
  let drag = null; // 빈 곳을 끌어 화면을 옮긴다(언리얼 그래프처럼).
  g.onpointerdown = e => { if (e.target.closest('.bp-node, .sb-node, .bp-ghost')) return; drag = { x: e.clientX, y: e.clientY, l: g.scrollLeft, t: g.scrollTop }; g.setPointerCapture(e.pointerId); g.classList.add('panning'); };
  g.onpointermove = e => { if (drag) { g.scrollLeft = drag.l - (e.clientX - drag.x); g.scrollTop = drag.t - (e.clientY - drag.y); } };
  g.onpointerup = g.onpointercancel = () => { drag = null; g.classList.remove('panning'); };
}
