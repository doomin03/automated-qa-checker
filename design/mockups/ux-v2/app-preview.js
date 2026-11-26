// 세부 정보 패널의 화면 미리보기. 선택한 블록의 대상 요소를 페이지 위에 표시하고, 실패하면 실제 값을 그 자리에서 보여 준다.
const PV_KEY = { '#username': 'username', '#password': 'password', 'button[type=submit]': 'submit', '#greeting': 'greeting', '.form-error': 'error', '.field-error': 'error' };

function preview() {
  const s = STEPS[work.sel] || STEPS[0], t = PV_KEY[s.target] || 'page', failed = work.st?.[work.sel] === 'fail';
  const home = t === 'greeting' || (t === 'page' && STEPS[0].value === '/home');
  const hl = k => t === k ? `hl${failed ? ' hl-fail' : ''}` : '';
  const shown = failed ? s.actual || '' : s.value;
  const page = home
    ? `<div class="site"><span class="small muted">커머스 데모</span><h2 class="${hl('greeting')}" data-tag="#greeting">${esc(t === 'greeting' ? shown : 'Welcome qa-user')}</h2>
        <span class="fake-row"></span><span class="fake-row short"></span></div>`
    : `<div class="site"><h2>로그인</h2><span class="fake-in ${hl('username')}" data-tag="#username">qa-user</span>
        <span class="fake-in ${hl('password')}" data-tag="#password">••••••••</span>
        ${t === 'error' ? `<span class="fake-err ${hl('error')}" data-tag="${esc(s.target)}">${esc(shown)}</span>` : ''}
        <span class="fake-btn ${hl('submit')}" data-tag="button[type=submit]">로그인</span></div>`;
  return `<div class="preview"><div class="preview-head"><b class="small">화면 미리보기</b><span class="small muted">${work.st ? '마지막 실행 캡처' : '목업 프리뷰'} · 예시</span></div>
    <div class="frame ${t === 'page' ? 'hl' : ''}" data-tag="${esc(s.target)}"><div class="frame-bar"><i></i><i></i><i></i><span class="mono small">shop.example.com${home ? '/home' : '/login'}</span></div>${page}</div>
    ${failed ? `<p class="small fail-note">기대 <b>${esc(s.value)}</b> · 실제 <b>${esc(s.actual || '(다른 값)')}</b></p>` : ''}</div>`;
}
