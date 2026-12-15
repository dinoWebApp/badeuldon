# HARNESS_CONVENTION.md — 받을돈 하네스 적용 요약

- **적용 규약 버전**: **v4.2.5** (2026-12-03 정합화본)
- **세부 규약 원본**: `~/.zcode/skills/harness/HARNESS_CONVENTION.md` (120KB+ 대용량 — 전문 읽기 금지, 필요 절만 검색·부분 읽기)
- **아키텍처 기준**: `ARCHITECTURE_CONVENTION.md` (v1.0.0) · **도메인 단일 소스**: `PRD.md` (브리핑 지정 절·행 범위만 부분 읽기)

## 1. 받을돈 하네스 구성 (워크스페이스 전용 `.zcode/`, Git 추적)

- **명령어 4종** (`.zcode/commands/`):
  - `/badeuldon_orchestrator` (일반 · 메인 `GLM-5.3`) / `/badeuldon_orchestrator_lite` (절약 · 메인 `GLM-5.3-Flash`)
  - `/badeuldon_orchestrator_parallel` / `/badeuldon_orchestrator_parallel_lite` (병렬 배치 §6.14 채택)
- **스킬** (`.zcode/skills/`): 공통 `badeuldon-orchestrator` + 도메인 참조 스킬 5종(`business-rules`, `feature-dev`, `review-checklist`, `test-patterns`, `git-deploy` — 받을돈 고유 도메인 분량이 커 유지)
- **프로필 6종** (`.zcode/agents/`, 모든 `model`은 `providerId/modelId` 슬래시 형식, `injectAgentsMd: true`):
  - 일반: `badeuldon-developer` (`GLM-5.3-Flash/high`), `badeuldon-reviewer` (`GLM-5.4/high`, 읽기 전용), `badeuldon-tester` (`GLM-5.3-Flash/high`)
  - 절약: `badeuldon-developer-lite` (`GLM-5.3-Flash/low`), `badeuldon-reviewer-lite` (`GLM-5.3-Flash/high`, 읽기 전용), `badeuldon-tester-lite` (`GLM-5.3-Flash/low`)
- **상태·산출물**: `.zcode/progress.json`, `_workspace/` (병렬 시 `_workspace/parallel/<task-id>/`)
- **플러그인·OMP 미사용**: 플러그인은 워크스페이스 스코프 미지원 및 `agents` 미실행 실측으로 폐기.

## 2. 받을돈 적용 규칙 & 프로젝트 예외

| 항목 | 적용 규칙 |
|:--|:--|
| **승인 게이트** | 규모(`Fast/Standard/Full/Parallel`) 무관하게 플랜 보고 후 `AskUserQuestion` 선택 질의(병렬은 multiSelect) — 승인 전 서브에이전트 호출·코드 수정 금지, 승인 시 같은 턴 진행, 질의 불가 시 텍스트 폴백 후 턴 종료 |
| **규모별 파이프라인** | `Fast`(오타·문구·설정·테스트만): 승인 후 메인 직접 수정·검증(`_workspace/` 생략) · `Standard`(1~2파일 로직·버그): `01_plan.md` → Developer(변경분 단위 테스트 포함) → **Reviewer 필수** → Tester(통합/단위 부재 시 필수) · `Full`/병렬: Phase 0~9, 테스트 파일 작성 Tester 전담 |
| **문서·컨텍스트 경량화** | `AGENTS.md`는 150~200줄 이내 인덱스로 유지하고 장문 이력·운영 노트는 `docs/OPERATIONS_LOG.md`로 분리. 모든 서브에이전트는 `PRD.md` 전문 읽기 금지(브리핑 절·행 범위만 부분 읽기) |
| **Reviewer·Circuit Breaker** | Reviewer는 `git diff + 1-hop` 확인 후 `APPROVED` 시 4줄 체크리스트 / `CHANGES_REQUESTED` 시 지적 목록(`파일:라인`, `Rule ID`, 수정 근거) 반환. Developer 2회 연속 실패 `BLOCKED` → 1차 메인 직접 진단·재위임 → 난해·저추론 시 Reviewer 조언(최대 1회) → 사용자 에스컬레이션 |
| **외부 API·테스트 가드** | 솔라피·메일·포트원·바로빌 4종에 `TEST_GUARD` 내장(test 환경 실호출 차단) — 잡·결제·바로빌 테스트는 `with_*_client` stub 필수. 요청 경로에 외부 호출이 새로 생기는 변경은 가드·대역을 먼저. 전역 카운트 단언 금지, 픽스처 고정 미래 날짜 금지(`fixtures_no_future_date_test`) |
| **병렬 안전 제약** | 소유권 화이트리스트, 자기 스코프 검증만, Developer 테스트 파일 작성 금지(7-P Tester 전담), **git 명령(`git show HEAD:`·`checkout`·`restore`·`stash`)으로 워크트리 쓰기·되돌림 금지**(Edit/Write만, 미커밋 배치 시 `tmp/backups/` tar 백업) |
| **`effort` 실측 & 세션** | `effort` 실측은 최초 구성·모델 변경 직후 1회만 수행(이미 스폰된 유형의 프로필 변경은 새 세션부터 반영). Phase 9 완료 보고 마지막에 `.zcode/progress.json` 리셋 + **"다음 작업은 새 세션(⌘N)에서 시작하세요"** 고정 출력 |
