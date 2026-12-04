# Windows에서 Android QA 시작하기

1. `Android-QA-Windows-x64.zip`을 원하는 폴더에 모두 푼다. 실행기·앱·runtime·tools 폴더를 함께 둔다. 웹 프로젝트는 `QA-Checker.cmd` 또는 `automated_qa_desktop.exe`로 작업실을 열어 **웹 QA**에서 시작한다.
2. Windows에 Android SDK Platform-Tools와 Android Studio JBR 또는 JDK를 준비한다. 기본 위치와 다른 SDK나 JDK는 `ANDROID_HOME`, `JAVA_HOME`으로 지정한다. 기기의 USB 디버깅을 켜고 이 PC 연결을 허용한다.
3. `Android-QA.cmd`를 연다. 처음에는 번들의 Appium 4.0.2와 UiAutomator2 10.4.2가 사용자 프로필에 풀린다. 후속 실행은 같은 도구를 재사용한다. `Android-QA.cmd --check`는 제품 엔진·Android 환경과 로컬 Appium 응답을 확인한다.
4. **내 프로젝트 → 새 프로젝트**에서 앱 폴더를 지정하고 **Android 앱 검사**에서 기기와 APK 또는 실행 중인 앱을 선택한다. 고유 요소와 기대 문구를 선택해 QA를 만들고 저장·검증·실행한다. 디자인 골든은 확인한 화면을 기준으로 승인한 후 별도로 촬영한 화면과 비교한다.
5. 에디터의 **터미널 열기 → 새 세션**에서 PowerShell이나 설치·로그인된 Codex를 연다. QA에 자동 반영할 작성자 세션을 선택한다. 실패한 단계에서 확인한 증거로 Jira 초안을 검토할 수 있다.

웹 QA는 `automated_qa_desktop.exe`에서 시작한다. ZIP에는 Windows x64용 데스크톱, Node, 고정된 제품 엔진, Chromium 및 Android 자동화 도구가 포함된다. Android SDK·JDK, AI 계정과 팀 서버·Jira 계정은 사용하는 환경에서 준비한다. 공유 서버에 연결할 때는 데이터 보존·인증·백업 정책을 운영 환경에서 확인한다.
