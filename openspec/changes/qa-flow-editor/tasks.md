# Tasks

## 1. P0 기획과 구조

- [x] 1.1 실제 저장소·참조 branch·도구 현황과 제약을 문서화한다.
- [x] 1.2 역할 경계·계약 초안·counterpart·인수 시나리오를 작성한다.
- [x] 1.3 고정 dependency 설치와 foundation/OpenSpec strict 검증 결과를 기록한다. 근거: docs/validation.md.

## 2. P2 구현 및 인수 — 개별 작업별 실제 증거

- [x] 2.1 Flutter/Dart/Windows toolchain과 provider 버전을 검증·고정하고 apps/app의 기능별 MVVM shell을 생성한다. analyze/상태·생명주기/widget tests 및 Windows build와 실제 실행 증거를 상위 모노레포 6.1과 공유한다. 근거: docs/validation.md.
- [x] 2.2 engine 검증 release/version/hash를 pin하고 schema/fixture를 소비한다.
- [x] 2.3 TC/Flow CRUD, drag/drop node editor, branch/settings, undo/redo와 validation을 구현한다.
- [x] 2.4 capability/device picker 및 argument-array CLI bridge를 구현한다. 실제 public CLI Provider 테스트에서 Chromium target과 native 정적 지원·미연결 상태를 구분했다.
- [x] 2.5 event/result/artifact 경로 검증과 run view/취소를 구현한다.
- [x] 2.6 UI round-trip contract test와 실제 engine web PASS/FAIL 통합을 실행한다.

- [x] 2.7 alpha.5 공개 expand로 반복 폼·직접 authoring XML을 전개하고 원본/sourceMap hash·회차 표시·편집 후 무효화를 실제 CLI로 인수한다. capture/optional screenshot 계약도 소비한다.

- [x] 2.8 실제 Windows Flow 작업 공간을 발표 9장의 QA 블록 그래프와 대조한다. 종류별 헤더, 대상·기대값, 선택·실행 상태, 블록 탐색과 상세 패널을 실제 QA 데이터에 연결하고 좁은 폭에서 편집을 확인한다.
- [x] 2.9 같은 제품 화면에서 핀 연결을 조작하고 검증·실행 결과와 구별하여 발표 영상에 사용한 장면을 확인한다.

2026-12-05 인수에서 Windows 체커의 출력 핀을 다음 블록의 입력 핀까지 끌어 연결한 뒤 문서를 검증했다. 별도 Chromium 실행에서 의도적으로 실패시킨 텍스트 검사의 `step.finished` 이벤트와 상세 패널이 같은 PNG 126,799바이트를 표시하는지 대조했다. `apps/app/test/terminal_workspace_test.dart`에서 넓은 창의 탐색과 좁은 창의 속성 편집을 확인했다.

- [x] 2.10 프로젝트에서 전체 XML·JSON 파일을 검증해 새 QA로 저장하고, QA 행을 누르면 유효한 문서를 Flow로 연다. 같은 원문, 실패 및 취소에서 프로젝트 문서를 보존한다.
- [x] 2.11 저장 대화창으로 완전한 XML을 내보내고 원문 보존, JSON 변환과 파일 블록 조합 결과를 검증한다.

집중 검증은 `apps/app/test/project_scenario_exchange_test.dart`에서 테스트 파일 선택기를 주입해 취소와 저장 위치를 확인하고, 설치된 alpha.10 실제 CLI로 XML·JSON·블록 조합을 검증했다. 같은 XML 재선택, 동명 파일, 잘못된 XML, 원문 및 내보낸 파일 보존을 확인했다. `project_scale_save_test.dart`에서 2,000개 문서의 검색 결과에서 QA 행 열기와 상세 버튼 선택을 따로 확인했다. 운영체제 파일 창의 마우스 조작은 이 테스트의 검증 범위 밖이다.

## 3. 완료 처리

- [ ] 3.1 실제 검증 증거를 연결하고 미완료 기능이 없는지 확인한 뒤 기준 spec sync/archive를 수행한다.


2026-10-31 인수 근거: docs/validation.md의 로컬 CLI·블록·웹 XML·서버 기반 인수 및 apps/server/VALIDATION.md. 미체크 항목은 부분 구현/후속 검증으로 유지한다.

2026-10-31 alpha.5 인수 근거: docs/validation.md 및 artifacts/flutter-design/verification.json, flutter-design-ui/ui-verification.json, flutter-authoring/verification.json, flutter-shared/verification.json, flutter-shared-ui/verification.json, shared-web-verification.json. 전체 서버 OIDC/Agent/Suite/예약 인수와 구분한다.
