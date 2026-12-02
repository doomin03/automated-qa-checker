## 1. Desktop

- [x] 1.1 프로젝트 폴더와 저장 버전 제공
- [x] 1.2 AI 경로와 기존 프로젝트·충돌 회귀 검증
- [x] 1.3 Android 기기 상태·전면 앱을 확인하고 실제 화면에서 QA 원문 생성 및 Appium 실행
- [x] 1.4 네이티브 화면의 영역 기준 승인, 독립 재촬영·변경·복원 비교, 이미지 해시와 차이 기록
- [x] 1.5 현재 화면에 한 번만 등장하는 접근성 ID로 QA 생성, 빈 기대 문구 입력란과 실제 Appium 기기의 통과·실패 검증
- [x] 1.6 단일 APK·기기·해시 검토 후 설치, 파일 및 기기 변경·승인 철회 검증, 전용 API 30 에뮬레이터의 실제 신규 설치·업데이트

Windows Flutter 3.47.9에서 관련 7개 테스트 파일 14건 통과. 프로젝트 파일 저장·재시작·외부 변경 충돌·기존 v1 연결은 `apps/app/test/project_files_test.dart`, 후보 입력은 `desktop_workspace_test.dart`, 격리된 터미널 문서 사본은 `terminal_workspace_test.dart`에서 검증했다. AI 동작은 테스트 대역을 사용했다. 저장소의 고정 Flutter 3.47.5 재검증은 후속 인수다.

2026-12-03 후속 검증에서 Node 24.18.0과 Flutter 3.47.9로 전체 데스크톱 테스트를 실행해 113건 통과, 환경 선택형 8건 건너뜀, 실패 0건을 확인했다. `android_qa_device_binding_test.dart`는 QA 두 개에 다른 기기를 연결한 뒤 다시 열고 저장·재시작한 결과를 검증한다. `android_golden_integrity_test.dart`는 재사용한 캡처, 표시 조건 변경, 기준 PNG 손상 때 비교 결과를 저장하지 않는 동작을 확인한다.

조직 로그인 테스트는 W2에 설치한 CLI와 manifest를 함께 전달해 실제 로컬 OIDC 왕복을 검증했다. 별도의 공개 예제 실험에서는 기존 로그인으로 Codex가 생성한 후보를 엔진이 검증해 이름 변경 한 건을 미리보기에 표시했다. [AI 재현 명령](../../../docs/desktop-ai-quickstart.md)
