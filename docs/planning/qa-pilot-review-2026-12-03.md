# 웹 QA 파일럿 재검증

2026-12-03 · Checker `feat/ai-project-flow-authoring` 로컬 작업본과 Engine `690dfbc` 기준.

웹은 실제 Chromium에서 간격이 16 CSS px인 화면을 두 번 통과시키고, 20 CSS px로 바꾸거나 아이콘을 지우면 차이를 검출했다. 웹 파일럿에서 사용할 수 있는 근거다. 네이티브 디자인 비교와 웹 안정화 캡처는 Engine `alpha.11` 후보 기능이다. Checker Desktop과 서버의 기본 실행 버전은 `alpha.10`이다. [Desktop 버전](../../apps/app/engine-runtime-pin.json) · [서버 버전](../../packages/contract/runtime/engine-runtime.json)

## 기대 결과가 바뀐 경우

연결된 QA 목록은 생성 당시 선택한 기대 결과, 출처와 버전, 인용문 및 매핑을 현재 보드와 대조한다. 여정 QA는 연결된 각 단계를 확인한다. 현재 근거의 QA를 먼저 보여주고 과거 문서에는 **이전 근거로 생성됨**, 증거가 불충분한 이전 형식에는 **생성 근거 확인 불가**를 표시한다. 당시 XML과 실행 결과는 보관한다. 선택한 문구가 같아도 출처 버전이 달라지면 새 QA를 별도로 생성할 수 있다. [근거 상태 회귀 테스트](../../apps/app/test/qa_evidence_status_test.dart)

## 모바일 디자인 비교

11월 26일 Android 에뮬레이터에서 탭 직후 이전 화면이 기준 이미지와 일치한 기록을 확인했다. 당시 버튼 탭 뒤에 `assertText("Confirmed")`를 추가하자 변경한 영역의 256픽셀이 검출됐다. 이번 검증에서는 실기기 화면을 다시 캡처하지 않았다. [에뮬레이터 검증 기록](qa-improvement-status-2026-11-26.md)

Checker의 스토리보드 작성과 에이전트 수정 제안은 Engine이 검증한 그래프에서 디자인 비교에 도달하는 경로를 검사한다. 요청한 앱에서 마지막 화면 조작 이후 해당 행의 근거에 맞는 요소가 보이거나 실제 문구·값이 일치해야 한다. 여러 단계의 여정은 각 비교를 해당 단계 근거와 대조한다. 직접 작성한 XML의 실행, 실제 앱에서 표식이 화면을 고유하게 식별하는지와 실기기 좌표·배율은 별도의 확인 대상이다. [화면 도달 검사](../../apps/app/lib/features/design_baselines/models/native_design_readiness.dart) · [회귀 테스트](../../apps/app/test/native_design_readiness_test.dart)

## 스토리보드 작성과 추가 요청

자료 입력은 스토리보드 작성까지 진행한다. Figma 링크 아래에는 본문을 붙여넣어야 AI에 전달된다는 안내가 있다. 행에서 근거 창을 연 뒤 기능 QA와 디자인 QA를 여러 건 추가할 수 있다. 같은 요청은 중복 생성을 피하고 서로 다른 요청은 각각 문서를 만든다. TC 순서와 분기를 따라 다음 행으로 이동할 수 있다. 단순 검토 순서로 이동하는 경우에는 **다음 검토 행**으로 표시한다. [Flutter 앱의 기대 결과·근거 창](images/storyboard-ux-v2/row-evidence-modal.png)

QA 에이전트에서는 보드·행·개별 QA를 기준으로 요청하고 대화를 다시 열 수 있다. 추가 검증은 선택한 행에 새 QA로 만들고, 열린 XML의 변경 제안은 차이를 확인한 뒤 편집기에 적용한다. 자동 회귀에서는 CLI 응답을 고정해 대상과 대화 이력이 섞이지 않고 명시적으로 적용할 때만 편집 문서가 바뀌는지를 검사했다. [앱 사용법](../checker-app-usage.md) · [에이전트 회귀 테스트](../../apps/app/test/storyboard_agent_thread_test.dart)

## 인수 범위

- Engine `npm run verify` 212건 통과. 실제 Chromium 디자인 회귀를 포함한다.
- Checker `pnpm run verify`가 Node 24와 Desktop의 고정 설치 영수증에 있는 CLI 경로로 통과했다. 11월의 과거 로그 관련 중단은 이번 실행에서 재현되지 않았다. 서버 디자인 기준 및 런타임 집중 테스트 3건도 별도로 통과했다.
- Flutter 3.47.8 정적 분석 통과. 전체 테스트 171건 통과, 별도 환경을 요구하는 10건은 건너뛰었다. Windows Release를 빌드하고 분리된 사용자 데이터로 실행해 네이티브 창 초기화를 확인했다.
- 코리안쌤 사내 자료를 넣은 Windows 앱에서 실제 모델로 작성한 뒤 실기기까지 실행하는 인수, Android 및 iOS 실물에서 동일 화면을 정상·실패 조건으로 재현하는 인수가 남아 있다.
