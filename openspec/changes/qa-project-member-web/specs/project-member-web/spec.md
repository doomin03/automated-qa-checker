## ADDED Requirements

### Requirement: Project member directory and role changes

웹 SHALL 현재 서버 프로젝트의 사용자 목록을 관리자 권한으로 읽고 저장 모드와 구성원의 역할을 표시한다.

#### Scenario: Read a provisioned directory
- **WHEN** qa_manager 또는 system_admin이 provisioned 프로젝트에서 사용자 관리를 연다
- **THEN** 활성·비활성 회원과 역할, 읽기 전용 상태를 표시하고 변경을 제공하지 않는다

#### Scenario: Confirm a membership revision
- **WHEN** managed 프로젝트의 관리자가 대상과 허용된 역할을 확인하여 저장한다
- **THEN** 읽은 membershipRevision으로 해당 회원을 변경하고 서버의 결과를 표시한다

#### Scenario: Concurrent change or lost permission
- **WHEN** 서버에서 버전 충돌이나 권한 상실을 응답한다
- **THEN** 이전 선택을 해제하고 최신 정보를 다시 조회하도록 안내한다
