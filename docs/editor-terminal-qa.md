# 에디터 터미널에서 QA 만들고 실행하기

QA 문서 아래에서 **터미널 열기**를 누르고 **+**로 PowerShell, 명령 프롬프트 또는 설치한 에이전트를 선택한다. 프로그램을 시작하면 실제 셸의 입력과 출력이 체커 안에 표시된다. QA 정의를 자연어로 고치고 변경안을 비교하려면 상단의 **QA 에이전트**를 연다.

### 발표에서 두 탭 보여주기

1. 첫 탭에 PowerShell을 열고 `Get-Location`을 입력한다. 출력된 경로에서 이 세션의 작업 폴더를 확인한다.
2. **+**를 눌러 두 번째 터미널을 연다. 두 탭의 이름을 번갈아 누르면 각 탭의 스크롤과 출력이 돌아온다.
3. 두 번째 탭의 **×**를 누르고, 첫 탭에서 계속 입력되는지 확인한다. 하단 패널만 접으면 두었던 세션은 다시 열 수 있다.

![체커 하단의 PowerShell과 명령 프롬프트 탭, 각 탭의 닫기 버튼과 오른쪽 새 탭 버튼](qa-workbench/evidence/desktop-two-live-terminal-tabs.png)

## 프로젝트 단위의 새 QA 작성

프로젝트 홈의 **프로젝트 에이전트**에서 검사 범위와 대상 QA를 의논한다. 프로젝트 루트에서 CLI로 직접 작업하려면 **보기 → 프로젝트 터미널**을 연다. 패널을 닫았다가 돌아오면 열어 둔 탭을 이어 쓸 수 있다.

| 하고 싶은 작업 | 터미널의 작업 위치 | Checker에서 확인할 곳 |
| --- | --- | --- |
| 프로젝트의 TC로 새 기능·디자인 QA 작성 | 프로젝트 루트. `docs/PROJECT.md`, `docs/QA-METHODS.md`, `docs/QA-XML.md`, `runtime/engine-contract-<해시>.json`을 참조해 `drafts/<검사명>.xml` 또는 `.json`으로 저장 | 터미널의 **작성한 QA 가져오기**에서 파일을 고르고, QA 이름을 확인한 뒤 **검증·실행**으로 결과 확인 |
| 열린 QA의 한 단계 수정 | QA 하단 **새 세션(+)**에서 작성자로 연 세션의 `scenario.xml` 또는 `scenario.json` | **Flow**에 반영된 변경을 저장한 후 검증·실행 |
| Android 발화·침묵 뒤의 화면 확인 | 저장한 **음성 QA → 에이전트 터미널**의 `voice-plan.json` | **변경 확인 → 프로젝트에 적용** 후 지정 기기 실행을 허용하고, 결과에 표시된 프로젝트 실행 기록 확인 |

프로젝트의 가져오기 목록에는 `drafts/`와 그 하위 폴더의 XML·JSON 파일이 상대 경로로 표시된다. 한 파일의 크기 한도는 1 MiB다. 잘못된 문서는 계약 검증 오류를 표시한다. 같은 이름과 같은 원문을 다시 가져오면 기존 QA가 열린다. [프로젝트 생성부터 실행까지](checker-app-usage.md)

웹은 현재 프로젝트의 HTTP(S) URL과 관측한 선택자, Android는 선택한 기기와 앱 패키지를 QA에 지정한다. 기대값은 해당 프로젝트의 TC에서 가져온다. 프로젝트 터미널의 **검증·실행** 또는 저장한 QA의 작업실에서 실행한 뒤, 현재 QA의 실행 ID와 결과를 확인한다. 터미널에서 초안을 작성한 시간과 실제 대상에서 실행한 시간은 각각 기록한다.

## 열린 QA를 터미널에서 수정하기

다음은 샘플 QA를 가져와 실행한 프로젝트 터미널이다. 창 상단에서 선택한 문서와 마지막 결과를 확인하고 하단 입력란으로 요청을 이어간다.

![현재 QA의 결과, 에이전트 터미널, 한국어 요청 입력란이 있는 체커 화면](images/project-terminal-qa-wide.png)

1. QA를 수정할 세션 한 개에 **이 QA의 자동 반영 작성자로 시작**을 선택한다. **Flow** 모드에서 세션 폴더의 `scenario.xml` 또는 `scenario.json`을 편집한다. 이 폴더에는 프로젝트 작성 지침과 선택한 엔진 계약이 함께 들어 있다.
2. 같은 QA에 두 번째 세션을 열고 **분할**로 작성자와 검토자의 결과를 함께 본다. 세션마다 프로세스와 작업 사본이 다르다. 폭과 높이가 충분한 창에서는 Flow 편집기와 분할 터미널이 함께 보인다. 작은 창이나 큰 글꼴에서는 앱 내부의 확대 패널에서 작업한다.
3. 요구사항을 근거로 에이전트가 제시한 기대값·대상·조작을 확인한다. 문서에 반영한 변경은 **저장 → 검증 → 실행**으로 결과를 남긴다. 서버에서 받거나 외부에서 동시에 편집한 사본은 QA·버전을 확인한 뒤 반영한다.

각 창의 **세션 도구**에서 작성 권한 변경, 문맥 갱신, 파일 다시 읽기와 작업 폴더 경로 복사를 할 수 있다. 충돌로 원문을 선택해야 하거나 다른 QA로 돌아가야 할 때는 해당 창에 바로 조치가 표시된다.

## 12월 3일 Windows 인수 결과

![Flow 아래에 열린 실제 PowerShell과 명령 실행 결과](images/editor-terminal.png)

실제 Windows Flutter 러너에서 1264×681 작업실을 열고 PowerShell에 명령을 입력했다. 키보드 Enter 이벤트 뒤 셸이 문자열 조각을 결합해 출력한 `EDITOR_PTY_READY`를 화면 버퍼와 스크린샷에서 확인했다. 두 번째 명령 프롬프트는 서로 다른 PID와 작업 사본을 사용했고, 종료 후에도 작성자 PowerShell은 실행 중이었다.

그 PowerShell에서 로그인된 Codex CLI에 공개 예제의 기대 문구 하나를 바꾸도록 요청했다. 전체 JSON을 검사해 `Welcome qa-user`가 `Ready qa-user`로 바뀐 것만 확인하고 작성 사본에 적용했다. 에디터가 읽은 원문·프로젝트에 저장한 원문이 후보와 같았다. 엔진 0.1.0-alpha.10이 같은 저장 버전으로 다음 결과를 냈다.

| 대상 상태 | 실행 결과 | 실행 ID |
| --- | --- | --- |
| 요구 문구를 표시하는 로컬 웹 화면 | 통과 | `run_9950e6f5-f746-41d1-936a-b7f955b21d06` |
| 표시 문구만 변경한 동일 화면 | 실패 | `run_a6307e57-0c00-41ea-9abe-501d827967ac` |

위 Codex 인수에서 실행한 [분할 터미널 화면](images/editor-terminal-split.png)도 보관한다. 이 예제는 PowerShell 안의 `codex exec`를 사용했다.

같은 날 세션 도구를 접은 화면에서 PowerShell로 같은 기대 문구를 직접 수정했다. 이 한 번의 측정에서 셸 명령 제출 후 2.55초에 에디터가 원문을 반영했다. Flow에서 `home` 노드의 기대값을 확인하고 앱의 **저장 → 검증 → 실행**을 눌렀다. 저장한 QA는 정상 화면에서 통과했다(`run_0821d455-c9f4-4e79-82b5-ff58d7fbf9af`). 대상 화면 문구만 바꾼 뒤 **실행**을 다시 눌렀을 때 같은 노드에서 실패했다(`run_b216b333-e47a-4221-b1f3-272e106cad0d`).

### 에디터 안의 대화형 Codex

**새 세션 → Codex**로 여는 대화형 CLI도 Windows에서 검증했다. 샘플 XML과 JSON에 각각 “마지막 단계 앞에 화면 캡처를 하나 추가해 줘”라는 같은 작업을 맡겼다. 두 세션 모두 프로젝트의 `QA-CONTEXT.md`, `PROJECT.md`, `QA-XML.md`와 세션용 `qa-authoring` 지침을 읽었다. 터미널에서 XML이나 JSON을 저장하면 Flow에 캡처 블록이 생겼다. 에디터에서 **저장 → 검증 → 실행**을 누른 뒤 정상 화면에서 통과하고 문구가 바뀐 화면에서 실패했다.

![실제 Codex가 추가한 캡처 블록과 하단 터미널의 XML 변경 내용](images/editor-terminal-codex.png)

| 작성 원문 | 정상 화면 실행 | 문구 변경 후 실행 |
| --- | --- | --- |
| XML | `run_aff0ce1d-b03f-4447-b983-d57961a76f73` · 통과 | `run_d230cc86-d032-48d4-a516-ba982de71dda` · 실패 |
| JSON | `run_62754555-57f3-442f-bc34-77c814b69568` · 통과 | `run_26f8462b-902a-4dbf-a8de-79fb5c7c91d1` · 실패 |
| XML · 세션 도구 개선 후 재검증 | `run_964d29a8-d6d2-4e43-89f0-6a07b1f3c075` · 통과 | `run_57683120-021e-40dd-86d3-58be74ccd24f` · 실패 |

각 정상 실행에는 PNG 두 장, 각 실패 실행에는 한 장이 남았다. 새 QA를 열면 실행 패널과 Jira 초안은 해당 QA에 귀속된다. 이전 실행 ID와 보고서는 원래 QA의 프로젝트 홈에서 확인한다. 터미널에서 수정한 Android QA의 Appium 검증은 [Android 인수 기록](validation-android-inspector.md)에 있다.

재검증에서는 실제 대화형 Codex에 공개 XML 편집을 한 번 요청했다. 원문 비교에서 캡처 노드 한 개와 그 노드를 경유하도록 바꾼 연결을 확인했다. 프로젝트에 저장한 XML과 터미널에서 작성한 사본의 SHA-256이 일치했다. 세션 종료 뒤 Codex 프로세스 종료와 사용자 설정 파일의 해시도 확인했다.

## 재현

Windows SDK와 제품 엔진 설치가 완료된 Checker 저장소에서 아래 명령을 실행한다. 모델을 사용하려면 테스트 계정의 Codex CLI 로그인이 필요하다. 마지막 `--dart-define=QA_TERMINAL_LIVE_CODEX=true`를 생략하면 PowerShell로 같은 요구사항을 수정해 검증한다.

```powershell
$qaRepo = (Get-Location).Path
node scripts/flutter.mjs test integration_test/editor_terminal_qa_test.dart -d windows --no-pub --reporter expanded "--dart-define=QA_REPO=$qaRepo" --dart-define=QA_TERMINAL_LIVE_CODEX=true
```

각 실행은 `artifacts/editor-terminal/run-*/` 아래에 스크린샷, 모의 서비스 보고서 및 검증 요약을 기록한다. 엔진이 방문한 웹 대상은 이 테스트가 띄운 로컬 HTTP 서버다.

대화형 Codex의 XML·JSON 인수는 아래 명령으로 재현한다. CLI 로그인과 모델 사용이 필요하다. 테스트는 이 실행의 샘플 폴더에만 적용하는 신뢰 설정으로 시작하고 사용자 설정 파일의 해시가 끝까지 같은지 확인한다. 결과·PNG는 `artifacts/terminal-readiness/native/run-*/`에 보관한다.

```powershell
$qaRepo = (Get-Location).Path
node scripts/flutter.mjs test integration_test/terminal_ai_readiness_test.dart -d windows --no-pub --reporter expanded "--dart-define=QA_REPO=$qaRepo"
```
