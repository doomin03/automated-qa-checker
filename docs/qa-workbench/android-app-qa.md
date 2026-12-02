# Windows에서 Android 앱 QA 시작하기

[Android-QA.cmd](../../Android-QA.cmd)를 실행하면 제품 엔진 버전을 확인하고 로컬 Appium과 Windows 작업실을 연다. 앱을 닫으면 실행기가 직접 시작한 Appium도 종료한다. 명령으로 설치 상태만 확인하려면 작업 루트에서 `.\Android-QA.cmd --check`를 실행한다.

## 내 앱으로 첫 검사

1. Android 기기에서 USB 디버깅을 켜고 연결한 PC를 기기 화면에서 허용한다. 기기를 잠금 해제하고 검사할 앱의 첫 화면을 연다. 검증 환경과 같은 에뮬레이터를 준비한 경우 재시작 안내를 따를 수 있다. [Android 기기 연결](https://developer.android.com/tools/adb) · [연습용 기기 재시작](../android-emulator-replay.md)
2. **내 프로젝트 → 새 프로젝트**에서 이름과 앱 프로젝트의 상위 폴더를 지정한다. **Android 앱 검사**에서 사용할 기기를 선택한다. 새 APK가 있으면 **APK 선택 → 이 기기에 설치**에서 파일·해시·대상 기기를 확인해 설치하고 기기에서 앱을 연다. 이미 설치한 앱은 바로 **기기의 전면 앱 확인 → 화면·요소 확인**을 누른다. 패키지명과 캡처가 의도한 화면인지 확인한다.
3. 화면에서 고유한 리소스 ID 또는 접근성 ID를 고르고 요구사항에 쓰인 기대 문구를 입력한다. **Android QA 만들기**를 누르면 프로젝트에 QA가 생긴다. 생성한 흐름은 앱 열기 → 문구 확인 → 화면 캡처다. 로그인이나 탭 이동이 필요한 화면은 작업실에서 해당 단계를 추가한다.
4. 작업실에서 검증하고 실행한다. 성공과 실패는 단계별로 표시되며 실행별 PNG가 남는다. 처음에는 정상 기대값으로 한 번, 별도 QA 사본에는 일부러 틀린 기대값으로 한 번 실행하면 해당 검사가 결함을 검출하는지 확인할 수 있다. [제품 엔진으로 확인한 두 종류의 선택자](../validation-android-inspector.md)

## 에디터에서 AI와 QA 작성

**터미널로 QA를 작성할 때**는 에디터 하단의 **터미널 열기 → 새 세션(+)**에서 Codex 또는 PowerShell을 선택한다. 원문을 수정할 세션은 **이 QA의 자동 반영 작성자로 시작**을 선택한다. 같은 QA의 두 번째 세션을 열어 변경을 검토할 수 있다. **직접 문서 / Flow**에서 작성자 사본이 반영된 뒤 저장·검증·실행한다. 터미널 입력, 모델 후보와 회귀 결과는 [에디터 터미널 인수 기록](../editor-terminal-qa.md)에서 확인한다.

실제 Windows 에디터에서 Codex가 XML·JSON에 캡처 단계를 추가하자 Flow에 바로 나타났고 두 형식 모두 정상 화면 통과와 회귀 실패를 구분했다. Android에서는 같은 QA의 기대 문구를 내장 PowerShell에서 바꾸고 두 버전을 각각 저장했다. 전용 에뮬레이터의 설정 앱에서 올바른 문구는 통과했고 잘못된 문구는 `check` 단계에서 실패했다. [대화형 Codex 화면](../images/editor-terminal-codex.png) · [터미널에서 Android 앱을 검사한 기록](../validation-android-inspector.md)

## 디자인 회귀

**Android 앱 검사 → 화면·요소 확인 → 디자인 골든 비교**에서 새 기준 이름을 입력한다. 같은 화면에서 꼭 보존할 영역이 있으면 원본 이미지의 픽셀 좌표를 `x,y,너비,높이`로 입력한다. 비워 두면 상태바·시계를 포함한 전체 화면을 비교한다.

1. 요구 디자인과 일치하는 캡처를 확인한 후 **현재 캡처를 기준으로 승인**한다.
2. 비교할 빌드에서 같은 화면을 열고 **화면·요소 확인**을 다시 누른다. 목록에서 승인할 때 지정한 이름과 시각을 확인하고 **현재 캡처와 비교**를 누른다.
3. 결과에서 변경 픽셀 수와 분홍색 차이 이미지를 확인한다. 앱·기기·OS·화면 설정·해상도가 다르면 비교를 보류한다. 새 기준은 별도 버전으로 남는다. 기준 창에서 보고 있는 캡처를 그대로 재사용하면 다시 촬영하라는 안내가 나온다.

| 실제 Android 11 에뮬레이터의 검색 문구 영역 | 변경 픽셀 / 전체 | 판정 |
| --- | ---: | --- |
| 설정 홈을 독립적으로 두 번 다시 촬영 | 각각 0 / 16,530 | 두 번 통과 |
| 같은 앱에서 디스플레이 설정으로 이동 | 16,516 / 16,530 | 차이 발견 |
| 설정 홈으로 복귀 후 다시 촬영 | 0 / 16,530 | 통과 |

| 승인 기준 화면 | 변경된 화면 | 검색 문구 영역의 실제 차이 |
| --- | --- | --- |
| <img src="evidence/android-settings-baseline.png" width="180" alt="영어 Android 설정 홈"> | <img src="evidence/android-settings-display.png" width="180" alt="Android 디스플레이 설정"> | <img src="evidence/android-settings-diff.png" width="230" alt="분홍색 차이 픽셀"> |

이 표본은 화면 이동으로 검출과 복원을 확인한 것이다. 고객 앱의 애니메이션·개인화 데이터·로딩에 따른 오탐은 같은 빌드에서 반복 촬영해 확인한다. 가림 영역과 기준은 팀의 `docs/PROJECT.md`에 기록한다. 현재 Android 비교는 한 개의 사각 영역에서 RGBA 값이 달라진 픽셀을 센다.

## 프로젝트에 생기는 파일

```text
<선택한 앱 폴더>/AutomatedQA/<이름>-<프로젝트 ID>/
├─ docs/PROJECT.md
├─ docs/QA-XML.md
├─ qa/<QA ID>/<원문 SHA-256>/scenario.json 또는 scenario.xml
└─ android-inspections/<캡처 ID>/
   ├─ inspection.json
   ├─ screen.png
   └─ diff.png              골든 비교 결과에만 생성
```

QA 원문과 작성 지침은 프로젝트 안에 저장된다. 기기 선택은 이 PC의 작업실 설정에서 관리하며 Inspector로 만든 QA를 다시 열면 해당 QA의 기기 설정을 불러온다. 앱 실행 보고서 경로는 작업실 실행 설정에서 확인한다. [폴더·백업·XML 수신 안내](project-files-and-delivery.md)

## 팀 QA와 Jira

- **서버 게시본 받기**는 **서버에서 받기 → 게시 버전 선택 → 프로젝트로 가져오기**로 진행한다. 로컬 W3 샘플 서버에 게시한 XML을 W2로 받아 파일 SHA-256이 일치하는지 검증했다. [W3 샘플 서버 및 계정 준비](https://github.com/doomin03/automated-qa-checker/blob/w3/server-admin/docs/server-runtime-alpha10.md)
- **실패 → Jira 초안**에서 실패 단계와 기대값을 확인한다. 팀 공유 폼에 제출하거나 개인 Jira Cloud 테넌트를 설정하고 앱에서 직접 생성할 수 있다. 직접 등록은 검토한 제목·본문과 프로젝트·유형을 전송하고 반환받은 키를 실행에 연결한다. 수신 여부가 불확실하면 해당 실행의 재전송을 막는다. 실제 고객 Jira에 게시하려면 해당 사이트의 권한·필드로 확인해야 한다. [폼과 개인 API 사용법](../jira-form-handoff.md)

## 검증 환경

Windows Release와 Flutter 3.47.9, Node 24.18.0, 제품 엔진 0.1.0-alpha.10, Appium 4.0.2, UiAutomator2 10.4.2, Android API 30 전용 에뮬레이터를 사용했다. 일반 Windows Release는 빌드한 PC에 설치한 SDK와 제품 엔진을 참조한다. 다른 PC에서는 아래 설치 안내에 따라 환경을 준비한다. 에뮬레이터에서는 Android 설정 앱과 전용 네이티브 샘플 앱을 사용했다. 고객 APK·물리 단말·업무 계정으로 하는 최종 인수는 별도다. [Appium Android 드라이버 안내](https://appium.io/docs/en/latest/quickstart/uiauto2-driver/)

[Windows 설치와 배포 안내](../portable-desktop-quickstart.md) · [제품 안내 목차](README.md)
