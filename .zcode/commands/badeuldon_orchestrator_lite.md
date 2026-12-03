---
description: "받을돈 개발 하네스 실행 — 절약 모드"
model: "account:zai-individual-coding-plan/GLM-5.3-Flash"
skills: "badeuldon-orchestrator"
---

절약 모드로 작업한다. 동일한 `badeuldon-orchestrator` 스킬의 전체 규칙(`Fast/Standard/Full` 파이프라인, 승인 게이트, 토큰 효율화·에스컬레이션 원칙 v4.2.5)을 따른다. 절약 모드도 승인 게이트·보안·테스트 기준은 일반 모드와 동일하게 적용한다.

- 사용자 승인 전 서브에이전트 호출 및 코드 수정을 금지한다. 플랜 보고 후 `AskUserQuestion` 선택 질의(승인/수정 요청/중단)로 승인을 받는다 — 승인 선택 전 실행 금지, 승인 시 같은 턴 진행, 질의 불가 시 텍스트 폴백 후 턴 종료.
- 호출 프로필(절약, `Standard`/`Full`): `badeuldon-developer-lite`, `badeuldon-reviewer-lite`, `badeuldon-tester-lite`. (`Fast`는 승인 후 메인 직접 수정·자체 검증)
- 진행 상태는 `.zcode/progress.json`, `Standard`(`01_plan.md`)·`Full` 산출물은 `_workspace/`에 기록한다(`Fast`는 `_workspace/` 생략).

작업 요청: $ARGUMENTS
