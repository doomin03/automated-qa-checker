# Proposal

## Why

현재 Desktop은 기준 PNG·수치를 연결하고 결과를 표시하지만 기본 폼은 전체 viewport를 등록한다. 담당자가 시안의 특정 영역을 지정하고 실제 기기·상태별 실행과 승인된 기준 버전을 추적하는 사용자 경로가 필요하다.

## What Changes

- Flutter Desktop에서 화면·상태·프로필별로 시안과 승인 구현 기준을 구분하고, 원본 위에서 이름 있는 비교 영역 및 명시 수치 규칙을 편집한다.
- 실행 전 시작 조건과 수동 확인을 표시하고, 실행 후 단계·빌드·기기 조건, 기준/실제/차이 및 수치 근거를 한 화면에 연결한다.
- Nest/웹에서 승인과 변경 이유를 버전별로 기록하고 고정된 기존 실행·증거와 함께 조회한다. 실제 실행과 리뷰의 상태를 각각 보존한다.

## Capabilities

### New Capabilities

- `qa-screen-reference-authoring` — 화면 상태별 기준·영역·수치 작성과 실행 전 점검.
- `qa-design-evidence-review` — 실행 증거 검토와 권한 있는 기준 버전 승인·이력 조회.

### Modified Capabilities

없음. 기존 qa-design-ux-demo 및 Registry, Suite, 업무 권한을 소비한다.

## Impact

Flutter Desktop MVVM, Nest 영속 저장소와 Checker HTTP 계약·TS/Dart SDK, 사용자 웹의 실행 상세가 대상이다. 상대 제안은 automated-qa-engine의 `qa-reproducible-design-runs`다. 기존 웹 region 작성은 alpha.10으로 진행할 수 있고 신규 모바일 관측·웹 안정화는 후속 고정 Engine 계약으로 연결한다. 웹이나 Desktop에서 비교기·Appium 드라이버를 재구현하지 않는다.
