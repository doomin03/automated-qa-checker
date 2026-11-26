// 실행 시연 로직과 실행 기록 데이터. 검사만으로는 실행되지 않고, 블록·XML을 고치면 검사가 무효가 된다.
const RUNS = [
  { id: '12', qa: 'login', st: ['pass', 'pass', 'pass', 'pass', 'fail', 'unrun'], rev: 'r2', target: '로컬 Chromium', dur: '2.4s', at: '오늘 10:12' },
  { id: '11', qa: 'cart', st: Array(8).fill('pass'), rev: 'r3', target: '로컬 Chromium', dur: '5.1s', at: '11월 25일 16:40' },
  { id: '10', qa: 'mobile', st: ['infra', 'unrun', 'unrun', 'unrun'], rev: 'r1', target: 'Android 에뮬레이터', dur: '0.8s', at: '11월 24일 09:05' },
  { id: '9', qa: 'reset', st: Array(5).fill('pass'), rev: 'r4', target: '로컬 Chromium', dur: '3.0s', at: '11월 20일 14:22' },
];
let tick = null;

// 상태만 바꾼다. 다시 그리는 것은 호출한 쪽이 정한다(XML 입력 중에는 글자 위치를 지키려고 일부만 그린다).
function invalidate() {
  if (work.running) return;
  if (work.validated) toast('수정되었습니다. 다시 검사해야 실행할 수 있습니다.');
  work.validated = false;
  work.st = null;
}

function finishRun() {
  work.running = false;
  const qa = QAS.find(q => q.id === work.qa) || QAS[0];
  RUNS.unshift({ id: String(Number(RUNS[0].id) + 1), qa: qa.id, st: [...work.st], names: STEPS.map(s => s.name), blocks: STEPS.map(s => ({ ...s })), rev: qa.rev, target: '로컬 Chromium', dur: '2.1s', at: '방금' });
  qa.last = [...work.st];
  flowOf(work.flow).st.last = lastVerdict(work.st);
  const bad = work.st.findIndex(s => s === 'fail' || s === 'infra');
  if (bad >= 0) { work.sel = bad; work.tab = 'props'; work.right = true; }
  onWork();
}

// 실행 중 다른 화면으로 옮겨 가도 그 화면을 덮어 그리지 않는다.
const onWork = () => location.hash.startsWith('#work') && renderWork();

function step(i, final) {
  work.st[i] = 'running';
  onWork();
  tick = setTimeout(() => {
    work.st[i] = final[i];
    if (final[i] !== 'pass' || i === STEPS.length - 1) return finishRun();
    step(i + 1, final);
  }, 450);
}

function bindWork() {
  bindWork.enter();
  $('#src')?.addEventListener('input', e => {
    work.xmlErr = fromXml(e.target.value);
    Object.assign($('#xml-state'), { textContent: work.xmlErr || XML_OK, className: `small ${work.xmlErr ? 'err' : 'muted'}` });
    if (work.xmlErr) return;
    work.sel = Math.min(work.sel, STEPS.length - 1); invalidate();
    $('#graph').innerHTML = graph(); bindGraph();
    if ($('#details')) { $('#details').innerHTML = details(); bindDetails(); }
    $('.work-bar').outerHTML = bar(); bindWork.bar();
  });
  bindWork.bar(); bindGraph(); bindDetails();
  $('#term').onclick = () => toast('터미널 dock은 xml-block-studio 목업을 따릅니다.');
}
// 스토리보드 ⇄ QA 블록 이동: 상태 열기(data-enter), 화면 고르기(data-pick), 스토리보드로 나가기(data-up).
bindWork.enter = () => {
  $$('[data-enter]').forEach(b => b.onclick = () => enterFlow(b.dataset.enter));
  $$('[data-pick]').forEach(b => b.onclick = () => toStory(b.dataset.pick));
  $$('[data-up]').forEach(b => b.onclick = () => toStory());
};
bindWork.bar = () => {
  const flip = k => () => { work[k] = !work[k]; renderWork(); };
  $('#tg-left').onclick = flip('left'); $('#tg-right').onclick = flip('right'); $('#tg-xml').onclick = flip('xml');
  $('#check')?.addEventListener('click', () => {
    work.checking = true; renderWork();
    setTimeout(() => { work.checking = false; work.validated = true; renderWork(); toast('검사를 통과했습니다. 이제 실행할 수 있습니다.'); }, 600);
  });
  $('#run')?.addEventListener('click', () => { work.running = true; work.st = STEPS.map(() => 'unrun'); step(0, outcomeFor($('#demo-outcome').value)); });
  $('#stop')?.addEventListener('click', () => { clearTimeout(tick); work.st = work.st.map(s => s === 'running' ? 'cancelled' : s); finishRun(); });
};
