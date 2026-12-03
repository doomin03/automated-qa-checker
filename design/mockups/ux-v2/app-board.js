// 스토리보드: 자료 연결 → AI 초안 → 화면별 보드 검토 → 상태별 QA 초안. 예시는 docs/planning/source-to-qa-storyboard.md.
const SCREENS = [
  { id: 'cart', name: '장바구니', enter: '상품 1개 이상 담김', review: 'done', flags: 0, states: [['정상', '상품 목록과 합계 표시'], ['빈', '담긴 상품 없음 → 빈 안내']], next: [['주문하기', 'address']] },
  { id: 'address', name: '배송지 목록', enter: '장바구니에서 주문하기', review: 'done', flags: 0, states: [['정상', '저장된 배송지 2개'], ['빈', '저장된 배송지 없음 → 추가 안내']], next: [['수정', 'edit'], ['선택', 'confirm']] },
  { id: 'edit', name: '배송지 수정', enter: '배송지 목록에서 수정 선택', review: 'todo', flags: 1, states: [['정상', '모든 필드 입력 후 저장 → 목록으로'], ['오류', '주소 누락 → 저장 제한, 오류 문구'], ['오류', '서버 저장 실패 → 재시도 안내']], next: [['저장 성공', 'address']] },
  { id: 'confirm', name: '주문 확인', enter: '배송지 선택 완료', review: 'hold', flags: 1, states: [['정상', '배송지·금액 요약'], ['오류', '배송 불가 지역']], next: [['결제하기', 'pay']] },
  { id: 'pay', name: '결제', enter: '주문 확인에서 결제하기', review: 'todo', flags: 0, states: [['정상', '결제 수단 선택'], ['오류', '결제 실패']], next: [] },
];
const SOURCES = [
  { id: 'plan', role: '기획', where: 'git commerce-docs · main · plans/checkout.md', ver: '커밋 a1b2c3d', reuse: true },
  { id: 'mock', role: '디자인 목업', where: 'git commerce-mock · Vue 프리뷰 /address/edit', ver: '빌드 #418', reuse: true },
  { id: 'figma', role: 'Figma 디자인·화면설계', where: 'Checkout v3 · 페이지 "배송"', ver: '버전 미확정', reuse: false },
];
const board = { combo: 'A', made: false, screen: 'edit', state: 1, panel: null, flagsOnly: false, gen: null };
const REVIEW = { done: ['ok', '검토 완료'], hold: ['infra', '보류'], todo: ['draft', '미검토'] };

function renderBoardSetup() {
  $('#main').innerHTML = `<div class="page"><a class="btn quiet" href="#home" style="justify-self:start">← QA 목록</a>
    <div class="page-head"><div><h1>AI로 스토리보드 만들기</h1><p class="muted">자료를 한 번 연결하면 화면·상태·전이 초안을 만듭니다. 확인할 것은 모호하거나 충돌하는 항목뿐입니다.</p></div></div>
    <section class="panel"><div class="panel-head"><h2>1. 자료 조합</h2></div><div class="panel-body combo">
      ${[['A', 'Git 기획 + 디자인 목업', 'HTML·Vue 저장소, 프리뷰 URL, 이미지 중 실제 형태'], ['B', 'Git 기획 + Figma', '디자인과 화면설계가 한 파일이든 따로든']].map(([k, t, d]) => `<label class="combo-opt"><input type="radio" name="combo" value="${k}" ${board.combo === k ? 'checked' : ''}><b>${k}. ${t}</b><span class="small muted">${d}</span></label>`).join('')}</div></section>
    <section class="panel"><div class="panel-head"><h2>2. 자료 위치와 역할</h2><span class="spacer"></span><button class="btn quiet small">+ 자료 추가</button></div>
      <table class="table"><thead><tr><th>사용</th><th>역할</th><th>위치</th><th>버전</th></tr></thead><tbody>
      ${SOURCES.map(s => `<tr><td><input type="checkbox" ${s.reuse && (board.combo === 'A' ? s.id !== 'figma' : s.id !== 'mock') ? 'checked' : ''} aria-label="${s.role} 사용"></td><td>${s.role}</td><td class="mono small">${s.where}</td>
        <td>${s.ver === '버전 미확정' ? badge('unrun', s.ver) : `<span class="small">${s.ver}</span>`}</td></tr>`).join('')}</tbody></table>
      <p class="panel-body small muted">이미 이 프로젝트에 연결된 자료는 다시 등록하지 않고 재사용합니다. 버전이 미확정인 자료는 스냅샷을 받을 때까지 표시가 남습니다.</p></section>
    <section class="panel"><div class="panel-head"><h2>3. 시험 대상</h2><span class="small muted">자료와 따로 등록합니다</span></div><div class="panel-body combo">
      ${[['목업', '목업 프리뷰에서 시나리오 작성'], ['서비스 웹', 'staging 배포 URL'], ['실기기 앱', 'APK와 기기']].map(([t, d], i) => `<label class="combo-opt"><input type="checkbox" ${i < 2 ? 'checked' : ''}><b>${t}</b><span class="small muted">${d}</span></label>`).join('')}</div></section>
    <div class="actions" style="justify-content:flex-end"><button class="btn primary" id="make">${icon('draft')}초안 만들기</button></div></div>`;
  $$('[name=combo]').forEach(r => r.onchange = () => { board.combo = r.value; renderBoardSetup(); });
  $('#make').onclick = () => { $('#make').disabled = true; $('#make').textContent = '자료 대조 중…'; setTimeout(() => { board.made = true; location.hash = '#board/edit'; toast('화면 5개, 상태 11개 초안을 만들었습니다. 확인할 항목 2개.'); }, 900); };
}
