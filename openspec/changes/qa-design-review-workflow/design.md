# Design

## Context

alpha.10 Desktop은 기준 PNG·수치 JSON을 등록하고 공개 Engine CLI에 검증·실행을 맡긴다. 기본 폼은 viewport 전체를 등록하고 기존 ID 덮어쓰기를 거부한다. 서버에는 프로젝트 권한과 결과·증거 조회가 있다. [현재 작성 경로](../../../docs/architecture/design-ux.md), [현재 runtime 통합](../../../docs/validation-server-runtime-alpha10.md), [Registry 검토 변경](../qa-registry-review-lifecycle/proposal.md)을 따른다.

## Goals / Non-Goals

- 화면·상태·폭을 구분하고 어떤 기준으로 어떤 실행을 비교했는지 담당자가 확인하게 한다.
- 자동 시안 해석, 대상 앱 소스 수정, Flutter 내부 골든 테스트를 실행하는 범용 셸, 새 기기 팜과 영상 저장은 제외한다.

## Decisions

1. **기준 두 종류.** 디자인 시안은 디자이너가 제공한 이미지·명시 수치와 출처를 저장한다. 회귀용 기준은 검증된 실행 캡처에서 출처 run/step과 함께 생성한다. 각 버전에는 프로젝트·화면·상태·플랫폼·프로필·종류·asset hash·규칙이 있다. 자동 승인 없이 독립적으로 선택한다. 폭 390의 시안에서 폭 360의 기대값을 추론하지 않는다.
2. **영역 작성.** Desktop 표시 이미지의 letterbox와 zoom을 제거한 원본 이미지 좌표부터 구한다. 웹은 프로필 DPR로 CSS 좌표에 대응시키고 반올림 경계를 Engine과 대조한다. 네이티브 crop은 공개 계약의 screenshot pixel을 사용한다. 수치 모드는 기존 selector 별칭과 metric·단위·기대값·오차를 편집한다. 미리보기와 최종 확정 범위를 함께 보여준다. 영역이 빈 값이거나 이미지 밖이면 저장 전 진단한다. 기존 전체 화면 등록도 유지한다.
3. **실행과 시작 조건.** Desktop MVVM에서 View는 입력, Repository는 버전/파일, Service는 공개 CLI 호출을 담당한다. 시작 조건 중 자동 검사 가능한 항목은 첫 assertion으로, 사람이 확인할 항목은 준비 체크로 둔다. doctor 구성 확인, 실제 관측 성공, 플랫폼 인수 여부를 분리한다. 공유 웹은 조회와 검토를 제공하고 기기 실행은 Desktop/Agent가 맡는다.
4. **실행 증거.** Checker bridge는 기존 파일 경로·해시·크기 및 run/attempt/node 연계를 검증한다. 비교 상세는 시안/승인 구현/현재 캡처 중 실제 존재하는 자료, Engine diff, 기대·실측·단위·허용 오차 및 가림 상태를 보여준다. 시안과 구현을 나란히 열어도 실행 판정에 사용한 기준 ID/version은 명확히 표시한다. 앱 빌드·기기·화면 방향은 Engine이 반환한 관측값과 선언값을 구분한다.
5. **승인과 공유.** Nest에서 프로젝트의 기존 게시 승인 권한에 대응하는 서버 권한으로 확인한다. 후보의 출처, 승인자, 이유, 시각, 이전 버전 및 증거 hash를 원자적으로 기록한다. 기대 revision 불일치는 충돌로 반환한다. 같은 요청 재전송은 같은 결과를 돌려준다. 이전 Run은 정확한 기준 버전을 계속 참조한다. 로컬 초안은 서버 연결 없이 편집하며 공용 승격은 인증된 API에서 처리한다. Registry 업무 상태와 Engine outcome은 서로 덮어쓰지 않는다.

## Risks / Trade-offs

- 기기 캡처에 개인정보가 있을 수 있다. Engine 정책상 차단·누락·손상된 이미지는 재구성하거나 승인 후보로 올리지 않는다. 공유 시 프로젝트의 증거 접근 권한을 확인한다.
- 동적 데이터·테마가 다르면 비교가 무의미해진다. 파일럿에 고정 데이터·폭·테마를 명시하고 프로필 불일치는 별도로 표시한다.
- 서버 연결이 끊기면 승인 처리 결과가 불명확해질 수 있다. 요청 키로 기존 승인 결과를 확인하고 화면에서 중복 버전을 만들지 않는다.

## Migration Plan

기존 alpha.10 웹 데이터는 기존 전체 화면 기준으로 계속 열고 과거 승인자·종류가 없으면 미기록으로 표시한다. 신기능은 공개 Engine capability와 고정 runtime을 확인한 경우만 사용한다. Checker API 변경은 OpenAPI에서 TS/Dart를 생성하고 기존 조회와 함께 검증한다. 새 pin에서 이전 pin으로 돌아가도 기존 실행 기록을 보존하고 미지원 문서의 실행은 명확히 차단한다.

## References

- 사용자 제공 「Appium QA 자동화 구축 가이드 v1.0」 §7·10의 수동 판정, 실패 증거, 새 시나리오 작성 절차를 반영한다.
- [배민 시안 대조와 사람 검수](https://techblog.woowahan.com/27604/), [우아한공방의 기준 승인](https://techblog.woowahan.com/17081/), [카카오엔터테인먼트 화면 상태·폭 사례](https://tech.kakaoent.com/front-end/2023/230816-backstopjs-vrt2/), [토스의 실기기 단계별 결과](https://toss.tech/article/tossion)를 참고했다.
