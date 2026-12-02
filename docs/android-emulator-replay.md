# 이 PC에서 Android QA 다시 실행하기

W2에는 전용 Pixel 에뮬레이터 `QAStudio_API30`이 준비되어 있다. 영어 Android 11(API 30), 1080×1920, 420dpi 환경이다. 시스템 이미지는 `.local/android-emulator/sdk`, 가상 기기 데이터는 `.local/android-emulator/avd`, 도구 설정은 `.local/android-emulator/user`에 있다. 다음 명령은 W2 Checker 루트에서 실행한다.

## 작업실에서 직접 확인하기

1. PowerShell에서 아래 명령으로 준비된 가상 기기를 연다. 에뮬레이터 창은 테스트하는 동안 열어 둔다. 이미 `emulator-5580`이 실행 중이면 새로 열지 않고 2단계로 간다.

```powershell
$qaDeviceRoot = (Resolve-Path .local/android-emulator).Path
$env:ANDROID_HOME = Join-Path $qaDeviceRoot sdk
$env:ANDROID_SDK_ROOT = $env:ANDROID_HOME
$env:ANDROID_USER_HOME = Join-Path $qaDeviceRoot user
$env:ANDROID_EMULATOR_HOME = $env:ANDROID_USER_HOME
$env:ANDROID_AVD_HOME = Join-Path $qaDeviceRoot avd
& "$env:ANDROID_HOME/emulator/emulator.exe" -avd QAStudio_API30 -port 5580 -accel on -gpu software -cores 2 -memory 2048 -no-audio -no-boot-anim -no-snapshot
```

2. 에뮬레이터 홈 화면이 보이면 두 번째 PowerShell에서 아래 명령을 실행한다. 기기 이름이 `QAStudio_API30`, 부팅 상태가 `1`인지 확인한 뒤 **Android 설정**을 열고 QA 작업실을 실행한다.

```powershell
$qaAdb = (Resolve-Path .local/android-emulator/sdk/platform-tools/adb.exe).Path
& $qaAdb -s emulator-5580 emu avd name
& $qaAdb -s emulator-5580 shell getprop sys.boot_completed
& $qaAdb -s emulator-5580 shell am start -W --activity-clear-top -a android.settings.SETTINGS -p com.android.settings
.\Android-QA.cmd
```

3. 작업실의 Android 검사에서 `emulator-5580`을 선택하고 전면 앱과 화면 요소를 확인한다. 설정 첫 화면의 `com.android.settings:id/search_action_bar_title`에 대한 기대 문구는 `Search settings`다. QA 작성과 실행은 [Inspector 인수 기록](validation-android-inspector.md)에 있다.

## 골든 화면 재검증

같은 설정 화면을 다시 촬영한 결과와 화면 이동으로 실제 내용이 달라진 경우를 비교한다. 전용 에뮬레이터 사용 중 다른 도구에서 화면을 조작하면 결과가 달라질 수 있다. W2 루트의 새 PowerShell에서 실행한다.

```powershell
$env:QA_ANDROID_ACCEPTANCE_SERIAL = 'emulator-5580'
$env:ANDROID_HOME = (Resolve-Path .local/android-emulator/sdk).Path
$env:ANDROID_USER_HOME = (Resolve-Path .local/android-emulator/user).Path
Push-Location apps/app
try {
  & "$env:USERPROFILE/fvm/versions/3.47.9/bin/flutter.bat" test --no-pub --concurrency=1 --reporter expanded test/android_golden_device_test.dart
} finally {
  Pop-Location
}
```

실제 W2 검수에서 검색 문구의 영역은 `x=205, y=139, 너비=290, 높이=57`이었다. 기준 승인 후 두 번 다시 촬영했을 때 각각 16,530픽셀 중 0픽셀이 달랐다. 같은 앱의 디스플레이 설정으로 이동하면 16,516픽셀이 달랐고, 첫 화면으로 돌아오면 다시 0픽셀이 달랐다. 프로젝트별 `android-inspections` 안의 승인 PNG, 실제 PNG, 차이 PNG와 `inspection.json`을 대조한다. 테스트가 생성한 프로젝트는 W2의 `artifacts/android-golden`에 보관된다.

사용이 끝나면 가상 기기 창을 닫는다. 창 없이 시작한 경우에는 두 번째 PowerShell에서 `& $qaAdb -s emulator-5580 emu avd name`으로 이 전용 기기를 확인하고 `& $qaAdb -s emulator-5580 emu kill`을 실행한다. 다음 시작 시 같은 AVD와 SDK를 재사용한다.
