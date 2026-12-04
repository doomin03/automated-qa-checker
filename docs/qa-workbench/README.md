# 프로젝트 중심 QA 작업실

[12월 4일 배포 후보의 수정 사항·성능 실측·기획 대비 범위](release-readiness-20261204.md) · [Windows ZIP 시작 방법](../android-windows-release.md)

QA 작업실은 앱의 화면 요소를 선택해 검사를 만들고, 선택한 프로젝트 폴더에 원문과 지침을 보관한다. 다음 빌드에서 같은 문구와 디자인을 다시 확인하고, 실패한 실행의 증거를 보고 Jira 초안을 작성할 수 있다. Android를 처음 검사한다면 [앱 QA 시작하기](android-app-qa.md) 순서대로 진행한다.

## 무엇을 어디서 하는가

실행 중 녹화하고 결과를 다시 여는 순서는 [프로젝트별 여정 영상과 실패 사진](journey-media.md)에 있다.

| 작업 | 화면에서 할 일 | 사용 안내 |
| --- | --- | --- |
| 프로젝트와 QA 파일 관리 | 대상 앱의 상위 폴더를 지정하고 팀 지침과 원문 버전을 확인한다. 서버에서 받은 XML에는 게시 버전과 해시가 기록된다. | [프로젝트 파일과 수신](project-files-and-delivery.md) |
| Android 검사 | 사용할 기기를 선택한다. 새 빌드는 APK를 골라 설치할 수 있다. 화면에서 고유한 리소스·접근성 ID와 기대 문구를 지정한 후 QA를 실행한다. | [기기 인수 기록](../validation-android-inspector.md) |
| 디자인 회귀 | 승인할 화면과 픽셀 영역을 정하고 새 캡처를 비교한다. 실제 화면과 차이 이미지를 결과 폴더에서 확인한다. | [Android 골든과 실측 이미지](android-app-qa.md#디자인-회귀) |
| AI 작성과 검토 | 프로젝트·세션·개별 QA 대화를 고르고 제안을 검토한 뒤 저장한다. 실제 터미널에서 작성한 파일도 가져와 실행할 수 있다. | [에이전트로 Android·웹 QA 작성하기](agent-workflow.md) |
| 실패 인계 | 실행 결과에서 근거와 기대값을 검토한 뒤 팀의 Jira 폼 또는 개인 테넌트 API로 이슈를 등록한다. | [Jira 등록과 실행 연결](../jira-form-handoff.md) |

### 프로젝트 생성 화면

QA와 증거를 보관할 앱 폴더를 먼저 선택한다. 아래는 예시 프로젝트를 입력한 Windows 작업실이다.

![예시 프로젝트와 작성 지침 저장 위치](evidence/desktop-project-creation.png)

## 설계 목업

프로젝트 파일, 작성 지침, 골든 결과를 살펴볼 수 있다. 저장소를 내려받아 `docs/qa-workbench/mockup/index.html`을 브라우저로 열면 예시 QA를 만들고 비교 상태를 바꿔 볼 수 있다. [목업 HTML](mockup/index.html)

| 프로젝트와 지침 | 골든 차이 검토 |
| --- | --- |
| ![프로젝트 파일 목업](mockup/project.png) | ![골든 결과 목업](mockup/golden.png) |

## 개발 레인과 인수

| 레인 | 담당과 검증 | 주요 문서 |
| --- | --- | --- |
| W1 · 엔진 | 제품 엔진을 기준으로 Chromium 확인 표본에 대해 정상과 의도 변경을 구분하고 허용치에 따른 결함 누락을 측정한다. | [보정 도구와 재현 절차](https://github.com/doomin03/automated-qa-engine/blob/w1/engine/docs/visual-calibration.md) |
| W2 · 데스크톱 | 프로젝트·기기 선택, APK 설치, XML·JSON 작성과 수신, 에디터, 실행 및 골든 검토를 제공한다. | [프로젝트 OpenSpec](../../openspec/changes/qa-desktop-project-files/specs/desktop-project-files/spec.md) · [결과 OpenSpec](../../openspec/changes/qa-design-ux-demo/specs/qa-design-ux-workbench/spec.md) |
| W3 · 서버와 관리 웹 | 프로젝트 역할별 권한과 게시 QA 버전을 관리한다. W2에서 샘플 게시본을 받아 원문 해시를 대조했다. | [게시본 수신 재현](https://github.com/doomin03/automated-qa-checker/blob/w3/server-admin/docs/server-runtime-alpha10.md) · [구성원 관리](https://github.com/doomin03/automated-qa-checker/blob/w3/server-admin/docs/project-member-web.md) |

![샘플 프로젝트의 구성원과 역할을 확인하는 관리 화면](evidence/web-project-members.png)

### 제품 개선안과 파일럿 목표

기획 단계에서 정리한 인수 기준과 비용 측정 계획이다. 실제 검증 대상은 Windows와 전용 Android 에뮬레이터다. 고객 앱·물리 기기·조직 Jira를 연결한 환경에서 같은 흐름을 다시 실행해야 한다. 직접 작성, 공통 YAML 방식, 엔진 작업실의 작성·수정·인계 시간 비교도 이 파일럿에서 측정한다. [데스크톱 설계](desktop-workbench.md) · [효율 측정 설계](engine-pilot.md) · [팀 서비스와 Jira 설계](service-jira.md)
