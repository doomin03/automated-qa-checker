// 스토리보드(화면 › 상태) → 상태별 QA 블록. 작업 공간 왼쪽은 이 트리, 가운데는 고른 상태의 블록 그래프다.
const blk = (type, name, target, value = '', actual) => ({ type, name, target, value, actual });
const LOGIN_STEPS = [
  blk('열기', '로그인 페이지 열기', 'url', '/login'),
  blk('입력', '사용자 이름 입력', '#username', 'qa-user'),
  blk('입력', '비밀번호 입력', '#password', 'secretRef:qa-pass'),
  blk('선택', '로그인 버튼 선택', 'button[type=submit]'),
  blk('확인', '환영 문구 확인', '#greeting', 'Welcome qa-user', 'Welcome guest'),
  blk('증거', '화면 증거 저장', 'screenshot'),
];
const copy = i => ({ ...LOGIN_STEPS[i] });
const STORY = [
  { id: 'login', name: '로그인 페이지', x: 60, y: 70, enter: '비로그인 상태에서 /login', src: 'plans/auth.md §2.1 · a1b2c3d', states: [
    { id: 'ok', name: '정상 로그인', account: 'secretRef:qa-user', last: 'fail', to: 'home', via: '로그인 성공', steps: LOGIN_STEPS.map((_, i) => copy(i)) },
    { id: 'wrong', name: '비밀번호 틀림', account: 'secretRef:qa-user', last: 'pass', to: 'reset', via: '비밀번호 찾기',
      steps: [copy(0), copy(1), blk('입력', '틀린 비밀번호 입력', '#password', 'wrong-pass'), copy(3), blk('확인', '오류 문구 확인', '.form-error', '비밀번호가 올바르지 않습니다', '(표시 없음)')] },
    { id: 'empty', name: '빈 입력', account: '없음', last: null,
      steps: [copy(0), copy(3), blk('확인', '필수 입력 안내 확인', '.field-error', '아이디를 입력해 주세요', '(표시 없음)')] },
  ] },
  { id: 'home', name: '홈', x: 520, y: 40, enter: '로그인 완료 후', src: 'plans/home.md §1 · a1b2c3d', states: [
    { id: 'greet', name: '환영 문구', account: 'secretRef:qa-user', last: null,
      steps: [blk('열기', '홈 열기', 'url', '/home'), blk('확인', '환영 문구 확인', '#greeting', 'Welcome qa-user', 'Welcome guest')] },
  ] },
  { id: 'reset', name: '비밀번호 재설정', x: 520, y: 250, enter: '로그인 화면에서 비밀번호 찾기', src: 'plans/auth.md §2.4 · a1b2c3d', states: [
    { id: 'sent', name: '메일 발송 안내', account: '없음', last: null,
      steps: [blk('열기', '재설정 페이지 열기', 'url', '/reset'), blk('입력', '이메일 입력', '#email', 'qa-user@example.com'), blk('선택', '발송 버튼 선택', 'button[type=submit]'), blk('확인', '발송 안내 확인', '.notice', '메일을 보냈습니다', '(표시 없음)')] },
  ] },
];
const flowOf = id => { const [a, b] = id.split('/'), scr = STORY.find(x => x.id === a); return { scr, st: scr.states.find(x => x.id === b) }; };
let STEPS = STORY[0].states[0].steps;

// 시연 결과: 첫 「확인」 블록에서 실패, 환경 오류는 첫 블록에서 멈춘다.
function outcomeFor(kind) {
  if (kind === 'pass') return STEPS.map(() => 'pass');
  if (kind === 'infra') return STEPS.map((_, i) => i ? 'unrun' : 'infra');
  const f = STEPS.findIndex(s => s.type === '확인');
  return STEPS.map((_, i) => i < f ? 'pass' : i === f ? 'fail' : 'unrun');
}

