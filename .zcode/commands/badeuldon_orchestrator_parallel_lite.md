---
description: "받을돈 개발 하네스 실행 — 병렬 배치 절약 모드"
model: "account:zai-individual-coding-plan/GLM-5.3-Flash"
skills: "badeuldon-orchestrator"
---

병렬 배치(절약) 모드로 작업한다. 동일한 `badeuldon-orchestrator` 스킬의 전체 규칙(`Fast/Standard/Full`, 승인 게이트, 토큰 효율화·에스컬레이션 원칙 v4.2.5)과 병렬 배치 파이프라인 규칙(§6.14)을 따른다 — 병렬 배치 절이 일반 Phase 절차에 우선 적용된다. 절약 모드도 승인 게이트·보안·테스트 기준은 동일하다.

- 사용자 승인 전 Developer/Reviewer/Tester 서브에이전트를 호출하지 않는다. 배치 플랜(병렬 그룹·파일 소유권 표) 보고 후 `AskUserQuestion` multiSelect 질의로 태스크 선택·승인을 받는다 — 선택·승인 전 스폰 금지, 승인 시 같은 턴 진행, §6.13 폴백 규칙 동일 적용.
- 호출 프로필(절약): `badeuldon-developer-lite`, `badeuldon-reviewer-lite`, `badeuldon-tester-lite`.
- 병렬 안전 판정(§6.14 3조건 — 파일 소유권 분리·의존 없음·공유 파일 비수정)을 통과한 태스크만 Phase 3-P에서 동시 스폰한다(동시성 상한 기본 3).
- 진행 상태는 `.zcode/progress.json`(`pipelineType: "parallel"` + `parallelTasks`), 태스크별 산출물은 `_workspace/parallel/<task-id>/`에 기록한다.

작업 요청: $ARGUMENTS
