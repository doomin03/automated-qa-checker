// 관리 앱 예시 데이터. 사람·주소는 모두 가상이다.
const P = 'pass', F = 'fail', I = 'infra', U = 'unrun', R = 'running';
const DRAFTS = [
  { id: 'd1', qa: '로컬 로그인 QA', from: 'v1.3.0', to: 'v1.4.0', author: '이도윤', at: '오늘 09:40', state: 'wait', summary: '환영 문구 확인 뒤 화면 증거 저장 추가',
    diff: [[' ', '<step type="선택" target="button[type=submit]"/>'], [' ', '<step type="확인" target="#greeting" value="Welcome qa-user"/>'], ['+', '<step type="증거" target="screenshot" value="after-login"/>']] },
  { id: 'd2', qa: '결제 전 장바구니 점검', from: 'v2.1.0', to: 'v2.2.0', author: '최유나', at: '어제 17:05', state: 'wait', summary: '수량 변경 대기 시간 3000 → 5000ms',
    diff: [['-', '<step type="입력" target="#qty" value="3" timeout="3000"/>'], ['+', '<step type="입력" target="#qty" value="3" timeout="5000"/>']] },
  { id: 'd3', qa: '주간 회귀 Suite', from: 'v4', to: 'v5', author: '운영자 A', at: '어제 11:20', state: 'wait', summary: '모바일 첫 실행 case를 Suite에 추가', mine: true,
    diff: [[' ', '<case ref="login@v1.3.0"/>'], [' ', '<case ref="cart@v2.1.0"/>'], ['+', '<case ref="mobile@v1.0.2"/>']] },
  { id: 'd4', qa: '비밀번호 재설정 메일', from: 'v1.1.0', to: 'v1.2.0', author: '박서준', at: '11월 24일', state: 'changes', summary: '만료 링크 확인 단계 추가', diff: [] },
];
const ADMIN_RUNS = [
  { id: '208', name: '주간 회귀 Suite v4', by: '예약 · 매주 수 09:00', agent: 'agent-web-02', s: 'running', st: [P, P, P, R, U, U, U, U], at: '09:00' },
  { id: '207', name: '결제 전 장바구니 점검 v2.1.0', by: '최유나', agent: 'agent-web-01', s: 'running', st: [P, P, R, U, U, U, U, U], at: '10:31' },
  { id: '206', name: '로컬 로그인 QA v1.3.0', by: '이도윤', agent: 'agent-web-01', s: 'fail', st: [P, P, P, P, F, U], at: '10:12' },
  { id: '205', name: '모바일 첫 실행 확인 v1.0.2', by: '박서준', agent: 'agent-android-01', s: 'infra', st: [I, U, U, U], at: '09:48' },
  { id: '204', name: '주간 회귀 Suite v4', by: '예약 · 매주 수 09:00', agent: 'agent-web-03', s: 'uncertain', st: [P, P, P, P, P, U, U, U], at: '어제 09:00' },
  { id: '203', name: '비밀번호 재설정 메일 v1.1.0', by: '정민호', agent: 'agent-web-02', s: 'pass', st: [P, P, P, P, P], at: '어제 15:10' },
];
const TRIAGE = [
  { run: '206', qa: '로컬 로그인 QA', s: 'fail', owner: '이도윤', state: '조사 중', base: '#198 PASS' },
  { run: '205', qa: '모바일 첫 실행 확인', s: 'infra', owner: '', state: '미확인', base: '#190 PASS' },
  { run: '204', qa: '주간 회귀 Suite', s: 'uncertain', owner: '운영자 A', state: '미확인', base: '#197 PASS' },
];
const SCHEDULES = [
  { name: '주간 회귀', target: '주간 회귀 Suite v4', cron: '매주 수 09:00', next: '12월 3일 09:00', recent: [P, P, F, P, R], on: true },
  { name: '결제 야간 점검', target: '결제 전 장바구니 점검 v2.1.0', cron: '매일 02:00', next: '내일 02:00', recent: [P, P, P, P, P], on: true },
  { name: '모바일 스모크', target: '모바일 첫 실행 확인 v1.0.2', cron: '매주 월 08:30', next: '12월 1일 08:30', recent: [I, I, P, U, U], on: false },
];
const MEMBERS = [
  { name: '운영자 A', mail: 'operator-a@example.com', team: 'QA 플랫폼', role: 'qa_manager', on: true },
  { name: '이도윤', mail: 'doyoon@example.com', team: '커머스 QA', role: 'qa_editor', on: true },
  { name: '최유나', mail: 'yuna@example.com', team: '커머스 QA', role: 'qa_tester', on: true },
  { name: '박서준', mail: 'seojun@example.com', team: '모바일 QA', role: 'qa_tester', on: true },
  { name: '정민호', mail: 'minho@example.com', team: '기획', role: 'viewer', on: false },
];
const AGENTS = [
  { name: 'agent-web-01', s: 'busy', labels: ['web', 'chromium'], run: '#207', seen: '방금' },
  { name: 'agent-web-02', s: 'busy', labels: ['web', 'chromium'], run: '#208', seen: '방금' },
  { name: 'agent-web-03', s: 'on', labels: ['web', 'firefox'], run: '', seen: '1분 전' },
  { name: 'agent-android-01', s: 'off', labels: ['android', '에뮬레이터'], run: '', seen: '42분 전' },
];
