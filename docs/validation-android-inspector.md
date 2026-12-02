# Android Inspector에서 작성한 QA 실행

### 전체 저장소 검증 재현

W2 루트에서 Node 24.18.0과 pnpm 10.34.8을 사용한다. 서버 패키지 테스트에는 [공식 alpha.10 서버 런타임 준비](server-runtime-alpha10.md)가 필요하다. 앱 CLI가 설치된 뒤 다음 두 값을 지정하면 웹의 XML 내려받기와 Flutter 조직 로그인 검사도 같은 버전을 사용한다.

```powershell
$env:QA_ENGINE_CLI = (Get-Content -Raw apps/app/assets/desktop-installation.json | ConvertFrom-Json).cliPath
$env:QA_ENGINE_MANIFEST = (Resolve-Path apps/app/assets/desktop-engine-runtime.json).Path
pnpm run verify
pnpm run test:xml
pnpm run contract:compatibility
```

계약 생성물 대조는 [고정 생성기 준비](../packages/contract/generator/README.md) 후 `pnpm run contract:check`로 실행한다. 12월 3일 위 명령들과 데스크톱 전체 Flutter 회귀가 모두 종료 코드 0을 반환했다.

새 Windows 체크아웃은 Node 24.18과 Android SDK Platform Tools, JDK 및 Flutter Windows 빌드 도구가 필요하다. 저장소 루트에서 `npm install --prefix .local/android-tools --no-audit --no-fund --save-exact appium@4.0.2 appium-uiautomator2-driver@10.4.2`로 로컬 Android 도구를 준비한다. 승인한 엔진 tgz와 verification.json의 절대 경로를 `node scripts/install-desktop-engine.mjs`에 순서대로 전달한 뒤 `node scripts/flutter.mjs build windows --release`로 현재 PC용 빌드를 만든다. `.\Android-QA.cmd --check`에서 엔진 버전과 Appium 준비 상태를 확인할 수 있다. 공식 엔진 패키지의 소스 체크포인트와 SHA는 아래에 있다.

2026-12-03 Windows 데스크톱의 Inspector, 프로젝트 저장소와 실행 서비스를 통해 전용 Android 에뮬레이터에서 두 개의 QA를 실행했다. 테스트 화면은 영어 Android 11 기본 설정이고, 확인할 요구 문구는 `Search settings`였다.

## 재현

### 받은 APK부터 검사하기

프로젝트 홈에서 **Android 앱 검사**를 열고 연결 상태가 **연결됨**인 기기를 선택한다. **APK 선택**에서 로컬 단일 APK를 고르면 파일 이름, SHA-256과 대상 기기 serial이 나온다. 확인 후 **이 기기에 설치**를 누른다. 이미 설치한 앱은 동일 서명과 호환 버전이면 업데이트된다. 완료 메시지가 나오면 기기에서 앱을 열고 **기기의 전면 앱 확인 → 화면·요소 확인**으로 이어간다. 기존 설치 앱은 곧바로 전면 앱을 확인할 수 있다.

잘못 선택한 파일은 **APK 선택**으로 바꾸고, 기기를 바꾼 뒤에는 파일을 다시 선택한다. 파일 내용이 바뀌면 설치 직전 SHA-256 대조가 변경을 감지한다. 서명이나 버전 오류가 나오면 기존 앱과 같은 서명·같거나 높은 버전 코드로 빌드한 APK를 준비한다. Android App Bundle·split 배포본은 해당 기기에 맞게 하나로 설치 가능한 APK가 필요하다.

전용 API 30 에뮬레이터에서 공백과 한글이 있는 파일명으로 새 패키지 `org.example.qa.apkinstallfixture`를 설치하고 같은 버전을 한 번 업데이트했다. 두 번 모두 Android 패키지 목록에 표시되었고 기존 전면 앱도 유지됐다. 최초 검증 기록은 `artifacts/android-inspector/apk-install-fixture/acceptance.json`에 있다. 이후 검증은 실행마다 `verification-*/acceptance.json`에 보관한다.

다음 명령은 W2 루트에서 전용 기기를 기동한 뒤 재현한다. [연습용 기기 시작](android-emulator-replay.md)

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/build-android-selector-fixture.ps1 -ForApkInstall
$env:QA_ANDROID_APK_FIXTURE = '1'
$env:ANDROID_HOME = (Resolve-Path .local/android-emulator/sdk).Path
$env:FLUTTER_SDK = "$env:USERPROFILE/fvm/versions/3.47.9"
node scripts/flutter.mjs test --no-pub test/android_apk_device_test.dart
```

### 화면에서 QA 생성 및 실행

1. 실제 테스트에 사용할 전용 영어 AOSP API 30 에뮬레이터를 부팅하고 설정 앱의 첫 화면을 연다. 이번 기기는 `QAStudio_API30`, ADB serial은 `emulator-5580`이다.
2. W2의 `node scripts/start-android-qa.mjs`로 작업실을 연다. 아래 테스트가 실행되는 동안 Appium 서버를 열어 둔다. 이 PC에서 확인한 버전은 Appium 4.0.2와 UiAutomator2 10.4.2다.
3. W2 `apps/app`에서 별도 PowerShell을 열어 다음 명령을 실행한다. 이 검사는 표시된 serial의 기기에만 세션을 연다.

```powershell
$env:QA_ANDROID_ACCEPTANCE_SERIAL = 'emulator-5580'
flutter test --no-pub --concurrency=1 --reporter expanded test/android_inspector_device_test.dart
```

Inspector는 전면 패키지 `com.android.settings`와 한 번만 등장하는 `com.android.settings:id/search_action_bar_title`을 확인한다. 프로젝트에 화면 증거를 저장하고 각각 다른 기대 문구의 QA를 생성한다. 기본 엔진 설정과 기기에 연결된 Appium 로컬 설정을 사용하여 검증하고 실행한다.

| 입력 기대 문구 | 실제 실행 결과 | 실행 결과 PNG | 정리 오류 |
| --- | --- | --- | --- |
| `Search settings` | `passed` | 138,056바이트 | 0 |
| `Wrong settings label` | `check` 단계의 `ASSERTION_FAILED` | 137,762바이트 | 0 |

실행별 보고서 디렉터리는 테스트 출력에 표시된다. 이번 결과는 W2 `artifacts/android-inspector/device-139e6695/reports/`에 있다. 올바른 문구의 실행 ID는 `run_ebddf58d-6394-4396-ab58-b8b3f3dc6ecb`, 틀린 문구는 `run_491d34d8-18b2-466b-b6d4-6a221d9ec701`이다. 첫 검증에서는 기대값 불일치가 5초 내 해소되지 않아 같은 검사 단계가 `TIMEOUT`으로 종료된 기록도 있다. 두 경우 모두 실패로 집계한다. 고객 앱과 USB 연결 물리 단말의 판정은 해당 빌드와 기기로 확인해야 한다.

### 편집기 PowerShell에서 같은 Android QA를 수정하고 재실행하기

Windows 작업실의 PowerShell 작성자 세션에서 같은 프로젝트 QA의 `scenario.json`을 두 번 수정했다. 파일 변경을 감지한 편집기가 각 원본을 새 리비전으로 저장했고, 검증을 거친 실행 계획으로 실제 Android 설정 앱을 검사했다. 두 번째 실행 후에도 첫 번째 원본의 내용이 보존됐다.

| 터미널에서 입력한 기대 문구 | 실제 Appium 결과 | 실행 보고서 PNG |
| --- | --- | --- |
| `Search settings` | 통과 | 137,446바이트 |
| `Wrong screen label` | `check` 단계에서 `TIMEOUT`으로 실패 | 137,915바이트 |

두 실행은 같은 QA의 서로 다른 리비전과 실행 ID를 사용했고 정리 오류는 각각 0건이었다. 2026년 12월 3일 기록은 `artifacts/android-editor-terminal/run-e9c98f64/verification.json`에 있다. 이 파일에 원본 SHA-256과 각 보고서 위치가 기록된다. 로컬 증거는 검증할 때마다 새 폴더에 생성된다.

재현하려면 영어 API 30 전용 기기에서 설정 첫 화면을 열고 Appium을 시작한다. W2 루트에서 다음 명령을 실행하면 편집기의 실제 PowerShell과 파일 감지, 프로젝트 저장, 설치된 엔진과 Android 화면을 함께 검사한다. [전용 기기 시작 방법](android-emulator-replay.md)

```powershell
$env:QA_ANDROID_PTY_SERIAL = 'emulator-5580'
$env:FLUTTER_SDK = "$env:USERPROFILE/fvm/versions/3.47.9"
$releasePty = 'apps/app/build/windows/x64/runner/Release/flutter_pty2.dll'
if (Test-Path $releasePty) { $env:FLUTTER_PTY2_LIBRARY = (Resolve-Path $releasePty).Path }
$installed = Get-Content -Raw apps/app/assets/desktop-installation.json | ConvertFrom-Json
& $installed.nodePath scripts/flutter.mjs test --no-pub --concurrency=1 --reporter expanded test/android_editor_terminal_device_test.dart
```

## 접근성 ID만 있는 앱

전용 예제 앱에는 리소스 ID가 없는 텍스트 요소가 하나 있다. 이 요소의 접근성 ID는 `order-heading`이고, 명세에서 정한 기대 문구는 `Order review`다. Inspector는 전면 패키지의 비밀번호가 아닌 요소만 후보로 삼고, 같은 종류의 식별자가 전체 화면 계층에서 한 번만 나오는지 확인한다. 식별자를 고르면 기대 문구는 비어 있다. 언어나 앱 빌드가 바뀔 때도 같은 식별자가 유지되는지는 해당 환경에서 다시 확인한다.

위 재현 절차에서 띄운 Appium을 사용한다. 예제 APK를 빌드할 때는 Android SDK Platform 35, Build Tools 35.0.1과 Android Studio JBR이 필요하다. W2 루트에서 시작한다. 생성된 APK와 테스트용 서명 키는 `artifacts/android-inspector/selector-fixture/`에 저장된다.

```powershell
& ./scripts/build-android-selector-fixture.ps1
$adb = Join-Path $env:LOCALAPPDATA 'Android/Sdk/platform-tools/adb.exe'
$env:QA_ANDROID_ACCEPTANCE_SERIAL = 'emulator-5580'
& $adb -s $env:QA_ANDROID_ACCEPTANCE_SERIAL install -r artifacts/android-inspector/selector-fixture/selector-fixture.apk
& $adb -s $env:QA_ANDROID_ACCEPTANCE_SERIAL shell am start -W -n org.example.qa.selectorfixture/.FixtureActivity
$env:QA_ANDROID_ACCEPTANCE_SCREEN = 'accessibility'
Push-Location apps/app
try {
  flutter test --no-pub --concurrency=1 --reporter expanded test/android_inspector_test.dart test/android_inspector_ui_test.dart test/android_inspector_device_test.dart
} finally {
  Pop-Location
  Remove-Item Env:QA_ANDROID_ACCEPTANCE_SCREEN
}
```

파서·작업실 UI·실제 기기 검증 5건이 통과했다. 실제 기기에서는 생성된 시나리오의 `accessibilityId`가 Appium에 전달됐다. 같은 화면을 두 번 실행해 독립적으로 지정한 기대 문구에 따라 판정이 달라지는지 확인했다.

| 입력 기대 문구 | 실제 실행 결과 | 실행 ID |
| --- | --- | --- |
| `Order review` | `passed` | `run_bca613c2-b66a-42a1-8506-74c9bf9f9ed7` |
| `Wrong screen label` | `check` 단계의 `TIMEOUT`, `failed` | `run_74ef1976-fa3f-4bbd-bb2e-8f86227ffd4a` |

두 실행 모두 같은 화면의 PNG 28,942바이트를 저장했고 세션 정리 오류는 0건이었다. 보고서는 W2 `artifacts/android-inspector/device-b141cea1/reports/`에 있다. 위의 리소스 ID 검사를 다시 실행하려면 설정 앱 첫 화면을 연다.

## 이 PC의 엔진

원격에서 처음 준비할 때에는 별도 Engine 체크아웃에서 Node 24.18·npm 11.16으로 `npm ci`와 `npm run test:package`를 실행한다. 아래 체크포인트의 `artifacts/package/0.1.0-alpha.10/`에 생성되는 `automated-qa-engine-0.1.0-alpha.10.tgz`와 `verification.json` 두 파일을 Checker 설치 스크립트에 전달한다. [검증한 Engine 브랜치](https://github.com/doomin03/automated-qa-engine/tree/4d3a06b347770404816317e58bfc5a010461cbe0)

공식 엔진 체크포인트 `d0518ecae4be11117bc4baa57506d5f5fecebc67`에서 만든 tgz가 데스크톱 핀의 SHA-256 `0476445261b2596954167f335968d8bbb0a513867c930553604ba9b2b1c780e3`와 일치했다. 공식 `npm run test:package`로 독립 설치·API·CLI를 검증한 뒤 `scripts/install-desktop-engine.mjs`로 설치했다. 검증된 파일 167개, 실행·작성 bundle SHA, Chromium 설치가 일치했다. 사용한 제품 버전은 Engine 0.1.0-alpha.10, Node 24.18.0이다.

재설치에 필요한 tgz와 `verification.json`은 W2 `.local/approved-archives/0.1.0-alpha.10/`에 있다. 현 PC용 `apps/app/assets/desktop-installation.json`에는 확인된 Node와 엔진의 절대 경로가 있다. 일반 Release는 이 영수증을 포함하도록 설치 후 다시 빌드한다. 다른 PC로 옮길 때는 [Portable 안내](portable-desktop-quickstart.md)를 따른다.

W2 루트에서 설치 영수증이 가리키는 실제 CLI 버전을 점검할 수 있다.

```powershell
$installed = Get-Content -Raw apps/app/assets/desktop-installation.json | ConvertFrom-Json
& $installed.nodePath $installed.cliPath --version
```

작업실에서 엔진을 직접 지정했던 사용자는 설정의 기본 실행 환경을 선택하면 검증된 로컬 경로를 다시 적용할 수 있다.
