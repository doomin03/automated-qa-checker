# Windows Checker 에뮬레이터 음성 QA

Android 검사에서 프로젝트와 전용 AVD를 선택하고 **음성 QA**를 엽니다. 검사 이름, TC 번호, 앱 패키지를 입력하고 **발화 WAV** 또는 **한국어 문장으로 WAV 만들기**로 발화를 추가하세요. 앱에서 채점 후에 표시하는 문구나 접근성 요소를 마지막 관측 단계에 넣고 계획을 저장합니다.

## 처음 사용하는 PC

1. Android Studio의 SDK Manager에서 Android SDK Platform 35, Build Tools 35.0.1, Platform-Tools, Android Emulator를 설치합니다. Android Studio의 JBR 또는 Java 17 이상이 필요합니다.
2. Checker 저장소의 PowerShell에서 `.\scripts\prepare-emulator-voice.ps1`을 한 번 실행합니다. 처음에는 Gradle과 Google Maven, Maven Central에 접근할 수 있어야 합니다. 설치 위치는 `%LOCALAPPDATA%\AutomatedQA\emulator-voice`입니다. 기본 경로와 다른 SDK 또는 JDK는 `-AndroidSdk`, `-JavaHome`으로 지정합니다. 미리 받은 공식 Gradle 8.10.2 바이너리 ZIP을 `-GradleZip`으로 지정할 수 있습니다. 설치 스크립트는 SHA-256을 확인하고 SDK 검사 앱을 빌드합니다.
3. Android Studio에서 전용 AVD를 실행합니다. Windows용 SDK가 해당 AVD를 `%LOCALAPPDATA%\Temp\avd\running`에 등록하고 SDK 제어 인증을 사용해야 합니다. 여러 AVD 중 어떤 기기를 사용할지는 Checker의 기기 선택에서 지정합니다.

명령줄에서 전용 AVD를 기동하는 운영자는 설치된 SDK에서 `emulator -help-grpc`와 `emulator -help-grpc-use-jwt`를 확인하세요. 기존 AVD 시작 옵션에 **비어 있는 로컬 gRPC 포트와 `-grpc-use-jwt`를 함께** 지정합니다. Windows에서 해당 프로세스의 선택 포트가 `127.0.0.1` 또는 `::1`에서 수신하는지 확인합니다. 현재 사용 중인 AVD에서 재시작이 필요하면 진행 내용을 먼저 저장하세요. Checker는 SDK의 짧은 세션 권한을 사용합니다. 사용자에게 토큰 입력을 요구하지 않습니다. [Android Gradle Plugin EmulatorControl](https://developer.android.com/reference/tools/gradle-api/8.8/com/android/build/api/dsl/EmulatorControl)

## 실행과 판정

1. **실행**을 누르면 Checker가 선택한 AVD에 이 실행만 쓰는 임시 AndroidX 검사 앱을 설치합니다. SDK가 발화 주입 한 가지에 대한 권한을 발급합니다. 패키징과 권한 확인에는 준비 시간이 걸릴 수 있습니다.
2. Checker에서 **지금 에뮬레이터의 대상 앱에서 녹음을 시작하세요**가 표시되면 AVD의 앱에서 녹음을 시작합니다. Checker는 해당 앱이 화면 앞에 있고 유일하게 음소거되지 않은 녹음을 수행하는지 확인합니다. 앱이 녹음을 조기에 종료하거나 기기가 바뀌면 전달이 차단될 수 있습니다.
3. 프로젝트가 보관한 WAV의 SHA-256을 확인한 뒤 20ms씩 가상 마이크에 전달합니다. PCM16 모노·스테레오, 8–48kHz, 최대 60초를 지원합니다. Windows 호스트 마이크의 기존 설정을 유지합니다.
4. **수신**은 AVD가 전체 발화를 받았다는 의미입니다. 앱의 음성 인식·채점 결과는 계획에 지정한 화면 관측을 대조해 판정합니다. 실행 기록에는 기기, TC, 단계, 실제 관측 및 차단 사유가 남습니다. 중단하거나 창을 닫으면 해당 요청의 발화와 임시 계측을 정리합니다.

물리 Android 기기에서는 기존 스피커·마이크 경로를 사용합니다. 음성 QA 편집기에서 안내하는 대로 스피커를 기기 마이크 가까이에 두고 앱에서 확인된 결과를 기록합니다.
