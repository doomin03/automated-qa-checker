# Proposal

## Why

QA 관리자가 프로젝트 구성원을 확인하고 역할을 수정하려면 서버 API를 직접 호출해야 한다.

## What Changes

공유 연결에서 확인한 역할에 따라 프로젝트의 사용자 목록과 역할 변경을 제공한다. 기존 A07 HTTP 계약과 서버 감사 기록을 사용한다.

## Capabilities

- project-member-web: 프로젝트의 사용자 조회와 역할 변경

## Impact

W3 웹 공유 화면과 TypeScript PlatformClient에 적용한다. HTTP 요청 및 응답은 기존 생성 SDK 스키마를 따른다.
