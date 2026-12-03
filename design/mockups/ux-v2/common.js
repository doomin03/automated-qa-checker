// 공통: 테마 전환, 목업 리본, 상태 배지·단계 띠, 토스트. 앱/어드민이 함께 쓴다.
const LABEL = { pass: 'PASS', fail: 'FAIL', infra: '환경 오류', running: '실행 중', unrun: '미실행', cancelled: '중단', draft: '초안', ok: '검사 통과', uncertain: '불확실 종료' };
const esc = s => String(s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]);
const badge = (s, text) => `<span class="st" data-s="${s}">${esc(text || LABEL[s])}</span>`;
const strip = steps => `<span class="strip" aria-label="${steps.map(s => LABEL[s]).join(', ')}">${steps.map(s => `<i data-s="${s}"></i>`).join('')}</span>`;
const $ = (sel, root = document) => root.querySelector(sel);
const $$ = (sel, root = document) => [...root.querySelectorAll(sel)];

function toast(msg) {
  const el = Object.assign(document.createElement('div'), { className: 'toast', role: 'status', textContent: msg });
  document.body.append(el);
  setTimeout(() => el.remove(), 2200);
}

// 선 아이콘 24×24. 버튼·메뉴에서 단어 옆에만 쓴다(아이콘 단독은 테마 버튼뿐).
const ICONS = {
  sun: 'M12 8a4 4 0 1 0 0 8a4 4 0 1 0 0-8M12 2v2M12 20v2M2 12h2M20 12h2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4',
  moon: 'M20 14.5A8 8 0 1 1 9.5 4a6.5 6.5 0 0 0 10.5 10.5z',
  play: 'M7 5v14l11-7z', check: 'M5 12.5l4.5 4.5L19 7.5', stop: 'M7 7h10v10H7z', plus: 'M12 5v14M5 12h14',
  download: 'M12 4v11M7 10l5 5 5-5M5 20h14', draft: 'M6 3h8l4 4v14H6zM14 3v4h4M12 11v6M9 14h6',
  list: 'M9 6h11M9 12h11M9 18h11M4.5 6h.01M4.5 12h.01M4.5 18h.01', layers: 'M12 3l9 5-9 5-9-5zM3 13l9 5 9-5',
  clock: 'M12 3a9 9 0 1 0 0 18a9 9 0 1 0 0-18M12 7v5l3 2', board: 'M4 4h7v7H4zM13 4h7v7h-7zM4 13h7v7H4zM13 13h7v7h-7z',
  gauge: 'M4 15a8 8 0 0 1 16 0M12 15l4-4M4 19h16', inbox: 'M4 13l2.5-8h11L20 13v6H4zM4 13h5l1 2h4l1-2h5',
  activity: 'M3 12h4l3-8 4 16 3-8h4', flag: 'M5 21V4h11l-2 4 2 4H5', calendar: 'M4 6h16v14H4zM4 10h16M8 3v4M16 3v4',
  users: 'M9 11a4 4 0 1 0 0-8a4 4 0 1 0 0 8M2 21a7 7 0 0 1 14 0M16 3.3a4 4 0 0 1 0 7.4M22 21a7 7 0 0 0-4-6.3',
  server: 'M4 4h16v6H4zM4 14h16v6H4zM8 7h.01M8 17h.01', shield: 'M12 3l8 3v6c0 4.5-3.4 8-8 9-4.6-1-8-4.5-8-9V6z',
  terminal: 'M4 5h16v14H4zM8 10l2 2-2 2M12 15h4', code: 'M9 8l-4 4 4 4M15 8l4 4-4 4',
  panelL: 'M4 5h16v14H4zM9.5 5v14', panelR: 'M4 5h16v14H4zM14.5 5v14',
  open: 'M14 4h6v6M20 4l-9 9M18 14v6H4V6h6', type: 'M4 7V5h16v2M12 5v14M9 19h6', pointer: 'M6 3l12 7-5.5 1.8L10 17z',
  checkc: 'M12 3a9 9 0 1 0 0 18a9 9 0 1 0 0-18M8 12.5l2.7 2.7L16 9.8', camera: 'M4 8h4l2-3h4l2 3h4v11H4zM12 10.5a3 3 0 1 0 0 6a3 3 0 1 0 0-6',
  screen: 'M3 5h18v12H3zM8 21h8M12 17v4', chevron: 'M9 6l6 6-6 6',
};
// 로고 「픽셀 Q」: 3×3 칸의 Q, 오른쪽 아래 초록 칸이 꼬리이자 「통과」. logo-mark.svg와 같은 모양을 토큰 색으로 그려 다크 테마에서도 맞는다.
// data-logo="관리"면 작은 꼬리표를 붙인다.
const LOGO_CELLS = [[2, 2], [11.5, 2], [21, 2], [2, 11.5], [21, 11.5], [2, 21], [11.5, 21]];
const LOGO_MARK = `<svg class="logo-mark" viewBox="0 0 32 32" aria-hidden="true">${LOGO_CELLS.map(([x, y]) => `<rect x="${x}" y="${y}" width="8" height="8" rx="2.2" fill="var(--primary)"/>`).join('')}<rect x="22.5" y="22.5" width="8" height="8" rx="2.2" fill="#3DAE6E"/></svg>`;
const logo = tag => `${LOGO_MARK}<span class="logo-word"><b>QA</b>Checker</span>${tag ? `<span class="logo-tag">${esc(tag)}</span>` : ''}`;
const icon = name => `<svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="${ICONS[name]}"/></svg>`;

function initTheme() {
  let saved = null;
  try { saved = localStorage.getItem('ux-v2-theme'); } catch {}
  if (saved) document.documentElement.dataset.theme = saved;
  $$('[data-icon]').forEach(el => el.outerHTML = icon(el.dataset.icon));
  $$('[data-logo]').forEach(el => el.innerHTML = logo(el.dataset.logo));
  const btn = $('#theme'), paint = () => btn && (btn.innerHTML = icon(document.documentElement.dataset.theme === 'dark' ? 'sun' : 'moon'));
  paint();
  btn?.addEventListener('click', () => {
    const next = document.documentElement.dataset.theme === 'dark' ? 'light' : 'dark';
    document.documentElement.dataset.theme = next;
    try { localStorage.setItem('ux-v2-theme', next); } catch {}
    paint();
  });
}

// 해시 라우팅: #view 또는 #view/id
function router(render) {
  const go = () => { const [view, id] = location.hash.slice(1).split('/'); render(view, id); };
  addEventListener('hashchange', go);
  go();
}
