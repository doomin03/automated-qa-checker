# 디자인 QA 및 스토리보드 개발·검증 현황

2026-11-26 · Checker와 Engine 로컬 작업본 기준

**웹에서는 기획·목업에서 QA XML을 생성하고, 실제 브라우저에서 의도한 결함을 검출하는 경로를 확인했다.** Android는 추가로 에뮬레이터와 설치 APK까지 검증했다. 실제 Android·iOS 휴대폰과 Windows 배포 앱 인수는 열려 있다.

## 추가 검증 결과

- **앱 아이콘.** ux-v2의 ‘픽셀 Q’ 마크를 Windows Runner의 다중 해상도 ICO에 반영했다. 원본 SVG의 밝은 테마 색상과 투명 배경을 사용했다. 16·20·24·32·40·48·64·128·256 px 각각에서 SVG 렌더링 결과와 ICO 픽셀이 일치했고 Windows `LoadImageW`가 전 크기를 열었다. 설치된 EXE의 작업 표시줄과 탐색기 표시는 Windows 재빌드 후 확인해야 한다. [원본 마크](../../design/mockups/ux-v2/logo-mark.svg) · [Windows 앱 아이콘](../../apps/app/windows/runner/resources/app_icon.ico)
- **실제 프로젝트 자료로 AI 작성.** ux-v2 README의 로고 정의와 원본 SVG를 기존 Checker의 스토리보드 생성 경로에 입력했다. Codex CLI가 제시한 화면 상태 2개와 근거 선택지 3개가 자료 인용 검사를 통과했다. 로고의 실제 요구사항 충족 여부는 별도로 픽셀을 대조해 확인했다.
- **Android 측정.** 격리된 Android 16(API 36) 에뮬레이터에 검증용 APK를 설치했다. Appium 3.9.1과 UiAutomator2 6.9.3에서 창과 PNG는 1080×2340 px, 세로, 배율 2.75였다. 테스트 요소의 드라이버 좌표는 (40, 176), 크기는 320×160이었다. 기존 후보는 배율 문자열 `"2.75"`를 읽지 못해 `PROFILE_UNKNOWN`을 기록했다. Engine에서 십진 문자열을 지원하도록 수정하고 단위가 섞인 값·0·범위 밖 값은 계속 차단하는 회귀를 추가했다.
- **Android 판정.** 동일 화면에서 크기·16×16 px 영역 비교가 두 번 통과했다. 기대 폭을 321로 바꾸자 `LAYOUT_DIFFERENCE`, 다른 기준 이미지를 넣자 256픽셀 전체에 `IMAGE_DIFFERENCE`가 발생했다. 두 번째 시나리오의 버튼 클릭·문구 변경도 통과했다. 탭 직후 준비 조건 없이 캡처한 실행에서는 이전 화면이 일치했다. 같은 동작 뒤 `assertText("Confirmed")`를 넣어 전환을 기다리자 실제 색상 변경 256픽셀을 검출했다. 네이티브 화면 전환의 디자인 판정에는 상태 도달 단언이 필요하다. 각 실행의 산출물 SHA-256을 실제 파일과 대조했다.
- **후보 인수.** 수정 후보 `alpha.11/candidate-2`의 패키지 SHA-256은 `374d4e2440c82624e0fac53112e3c0bd2c97e4e89c47f8baf30431666932104b`다. Engine 전체 212개, 독립 설치 검증, Checker 후보 설치, 실제 Nest·Chromium 디자인 검토 2개, Flutter 집중 테스트 14개, SDK 계약 재생성·호환 검사를 통과했다. Checker 기본값은 alpha.10이다. 원본 실행별 기록은 로컬 `artifacts/android-emulator-validation/verification.json`에서 확인할 수 있다.
- **열린 항목.** Windows Flutter 전체 테스트는 네이티브 PTY 컴파일에 필요한 Visual Studio C++ 도구 확인 단계에서 멈췄다. Checker 전체 `verify`는 과거 인수 로그 누락, 기존 XML 회귀는 고정된 alpha.6 CLI 부재로 완료하지 못했다. 실제 Android·iOS 기기, 회사 앱 APK와 Figma 자료를 사용한 인수도 남아 있다.

## 이전과 달라진 업무 흐름

| 업무 | 개발한 동작 | 확인 범위 |
|---|---|---|
| 자료 등록 | 프로젝트에서 기획과 목업 또는 Figma 내보내기 자료를 선택한다. 텍스트·버전·해시를 원본 근거로 보존한다. | 두 자료 조합, 출처와 인용 검증. 실제 회사 문서는 미제공. Figma 링크 직접 수집, 이미지만 있는 시안의 해석은 미구현. |
| 스토리보드 | AI가 화면·상태별 기대 동작과 출처를 제시한다. 담당자가 충돌을 선택하거나 보류한 뒤 다시 열 수 있다. | 근거 없는 초안 거부와 작업 공간 복원. QA 프로젝트와 문서의 소유자는 Checker다. |
| QA 생성 | 검토한 상태와 생성 범위를 지정하면 Engine이 검증한 XML을 프로젝트에 저장한다. 여러 문서를 만들다가 실패하면 전체 저장을 보류한다. | 동일 요청 재시도 시 중복 0건. 생성 뒤 사용자가 실행을 선택한다. |
| 웹 디자인 | 그림 전체 또는 이름 붙인 영역의 PNG와 수치 규칙을 연결한다. 새 Engine은 일정 간격으로 같은 영역을 관측해 마지막 안정 이미지를 비교한다. | Chromium에서 정상 화면을 두 번 실행하고 간격 16→20 CSS px, 아이콘 누락으로 실패하는 대조군을 확인했다. |
| 공용 기준 | 웹에서 단계별 기준·실제·차이 이미지와 수치를 본다. 검토 사유를 입력해 해당 실행의 실제 이미지를 다음 기준 버전 후보로 승인한다. | 실제 Nest와 브라우저에서 후보 등록·승인·이력 조회. 동시 승인 중 한 요청만 반영, 동일 요청 재전송 시 중복 버전 0건. |
| 모바일 디자인 | Appium 세션에서 확인한 OS·방향·배율·창과 캡처 크기로 비교 가능 여부를 판정한다. 전체/영역 PNG와 요소 경계를 비교한다. | Android·iOS 프로토콜 fixture에서 회전·누락·민감 화면 등을 확인했다. 요소 경계는 드라이버 단위로 기록한다. 실제 기기의 dp/pt 원점과 환산은 미확인. |

## 최초 검증 근거

- 실제 Windows Codex CLI로 예제 기획·HTML에서 화면 상태와 QA XML을 생성하고, 독립 설치된 기본 Engine alpha.10과 Chromium으로 실행했다. 정상 실행은 `run_844fba57-2a68-4ea9-9422-72906cc2c670`, `run_8044f0b1-d7e5-470d-99cc-1eba6311e597`이다. 문구 변경 후 `run_1ac2a83b-73e5-4552-a68f-bbbfab32ba1a`가 의도한 실패를 기록했다.
- Engine 후보 `0.1.0-alpha.11`, 실행 계약 `0.3.0-draft.3`에서 `npm run verify` 212개 테스트와 `npm run test:package` 독립 설치 소비를 통과했다. Checker가 설치한 173개 파일을 검증했다. 패키지 SHA-256은 `579a6c5b21a7eab672732905b0d3973223d28332d7fae3f0925e4e3a5f2dd767`, 계약 번들 SHA-256은 `0ddf42f8ce480ccfce466c06223320d8a09b82261618c3958ecc73d9accbae8a`이다.
- Checker 공식 OpenAPI와 TypeScript·Dart SDK를 생성하고 계약 재생성 일치·호환 검사, lint, 타입 검사, 빌드, 웹 라우트 테스트를 통과했다. 새 Nest HTTP 테스트는 권한, 증거 무결성, 승인 경합, 멱등성, 이전 버전과 원래 실행 판정을 확인한다. 별도 설치한 Engine에서 Chromium으로 얻은 실제 성공·실패 증거를 Nest로 올리고 React 검토 화면을 통과시켰다. [HTTP 테스트](../../apps/server/test/design-baselines.test.mjs) · [웹 인수 테스트](../../tests/workflow-ui.test.mjs)
- Flutter 3.47.8로 Windows에서 정적 분석을 통과했다. WSL에서 동일 소스로 스토리보드·PNG 영역·모바일 기준 입력 폼·AI CLI·작업 공간·프로젝트 홈 관련 6개 테스트 파일의 14개 사례를 통과했다. WSL 전체 스위트 실행은 마지막 입력 폼 테스트를 추가하기 전 65개 통과, 7개 건너뜀, 17개 실패였다. Windows 명령·파일 동작과 설치 경로에 의존하는 기존 테스트가 포함돼 Windows 전체 회귀가 남았다. [스토리보드 회귀](../../apps/app/test/storyboard_authoring_test.dart) · [영역·입력 폼 회귀](../../apps/app/test/reference_region_test.dart)
- OpenSpec strict 검증은 Checker 33건, Engine 18건 모두 통과했다. 기본 Git 공백 검사에는 공식 SDK 생성기가 출력하는 TypeScript 주석의 후행 공백과 Engine 패키지 설명 파일 끝의 빈 줄이 남아 있다.

## 배포 판단과 남은 인수

### 2026-11-27 Flutter 스토리보드 구현

프로젝트 홈에서 스토리보드를 열면 화면별 상태, 전환 목적지, 기획·디자인 근거, 연결된 QA를 조회할 수 있다. 상태에서 QA 블록 편집기를 열고 다시 돌아오면 같은 상태가 선택된다. 디자인 탭은 저장한 QA의 이미지 비교 범위·허용치와 수치 기준을 읽는다. 기준 PNG는 해시가 일치할 때 원본 크기와 함께 표시한다.

Flutter 3.47.8에서 Windows 정적 분석과 WSL 관련 테스트 7개 파일 16건을 통과했다. 위젯 테스트로 1440×900과 640×720에서 탐색하고, PNG 파일을 변경해 불일치 안내도 확인했다. 아래 이미지는 예제 프로젝트를 실제 Flutter 위젯으로 렌더링한 캡처다. Windows 전용 디자인 실행 테스트는 C++ 컴파일러가 없어 네이티브 자산 빌드 단계에서 중단됐다.

[화면 그래프](images/storyboard-ux-v2/storyboard.png) · [디자인 기준](images/storyboard-ux-v2/design.png) · [QA 블록 편집기](images/storyboard-ux-v2/qa-blocks.png) · [동선 회귀 테스트](../../apps/app/test/storyboard_workspace_test.dart)

| 항목 | 완료 조건 |
|---|---|
| 사내 자료와 Windows Desktop | 실제 Git 기획+목업, Git 기획+Figma 내보내기 표본으로 Windows 앱에서 생성·보류·재열기·실행을 확인한다. 이 PC에는 Windows 네이티브 빌드용 Visual Studio C++ 도구가 없다. |
| 모바일 실물 | Android 기기·설치 APK·테스트 상태, iOS 기기·XCUITest 환경을 준비한다. 각 플랫폼에서 정상 2회·고의 실패 1회, 두 번째 시나리오, 화면 방향과 좌표를 독립 확인한다. 점검 시 ADB 연결 목록은 비어 있었다. |
| Desktop 디자인 검토 | 폭별 기준 선택과 기준 부재 안내, 과거 ROI를 다시 여는 편집 동선, 수동 점검과 단계별 표시를 실제 앱에서 명세와 대조한다. 승인한 서버 기준 버전을 이후 실행에 사용하는 흐름도 별도 인수가 필요하다. |
| 전체 회귀 | Checker의 전체 `pnpm verify`는 과거 검증 문서가 참조하는 로컬 산출물 누락으로 통과하지 못했다. 기존 서버·UI 회귀 일부에는 과거 alpha.6 설치본도 필요하다. 해당 산출물을 복구한 뒤 전체 검사를 다시 실행한다. |
| 기본 버전 | Checker의 기본 런타임은 alpha.10이다. 새 Engine의 안정 표본·모바일 비교는 alpha.11 독립 후보에서 검증했다. 실물 인수와 전체 회귀 결과를 확보한 뒤 기본 버전 변경을 판단한다. |

[당초 기획](source-to-qa-storyboard.md) · [스토리보드 OpenSpec](../../openspec/changes/qa-source-storyboard-authoring/tasks.md) · [Checker 디자인 검토 OpenSpec](../../openspec/changes/qa-design-review-workflow/tasks.md). Engine의 실행 명세는 형제 저장소의 `automated-qa-engine/openspec/changes/qa-reproducible-design-runs/tasks.md`에 있다.
