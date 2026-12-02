## Why

QA 담당자가 실제 앱 프로젝트에서 저장된 QA 파일과 AI 작성 규칙을 찾아야 한다.

## What Changes

- 프로젝트 홈에서 대상 폴더와 저장된 QA 버전 경로를 제공한다.
- 기존 프로젝트는 사용자가 폴더를 연결할 때 문서를 내보낸다.
- 파일 기반 작성 지침을 AI 후보와 격리 터미널 세션에 전달한다.

## Capabilities

### New Capabilities

- `desktop-project-files`: 프로젝트 폴더와 AI 작성 자료.

### Modified Capabilities

없음.

## Impact

Flutter 프로젝트 저장, 홈, AI 세션. 서버와 엔진 계약은 기존 계약을 사용한다.
