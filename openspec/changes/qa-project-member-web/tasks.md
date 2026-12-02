# Tasks

- [x] 생성 SDK로 조회·변경, 읽기 전용 모드와 권한별 화면을 연결한다.
- [x] 로컬 브라우저와 서버에서 변경·조회·충돌을 검증해 운영 문서에 기록한다.

W3 로컬 조회·변경 브라우저 검증은 `tests/administration-ui.test.mjs`에서 managed와 provisioned 서버 모두 통과했다. 페이지 추가, 역할 변경, 동시 수정 409, 권한 철회, 좁은 창을 검증했다. [재현 안내](../../../docs/project-member-web.md).
