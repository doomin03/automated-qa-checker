# Proposal

## Why

현재 Desktop 작성기는 기존 XML의 AI 변경 후보를 생성한다. 기획과 시각 자료를 함께 선택하고 어떤 근거에서 어떤 화면별 QA가 생겼는지 보존하는 프로젝트 경로가 필요하다.

## What Changes

- 프로젝트에서 기획과 목업 또는 Figma 자료를 선택해 스토리보드 초안을 생성한다.
- 상태별 근거·전이·충돌을 검토하고 범위를 선택해 실행 대상별 QA를 생성한다.
- 기존 Engine으로 검증한 XML과 출처를 로컬 프로젝트에 저장하고 다시 연다.

## Capabilities

### New Capabilities

- `qa-source-storyboard-authoring` — 자료 등록, AI 상태 도출, 검토 및 검증된 개별 QA 작성.

### Modified Capabilities

없음.

## Impact

Checker Desktop과 ux-v2 작성 여정이 대상이다. Engine 공개 계약을 소비하며 네이티브 디자인 검사는 해당 capability 제공 여부를 따른다. 서버 공용 기준 승인은 qa-design-review-workflow에서 추적한다.
