---
name: badeuldon-orchestrator
description: 받을돈(BadeulDon) 개발 오케스트레이터. 신규 기능 구현, 코드 수정, 리팩터링, 버그 수정, 테스트 작성, 코드 리뷰, 디버깅, 라우트·API 설계, 데이터베이스 마이그레이션, 비즈니스 로직 검증 등 받을돈 Rails 프로젝트의 모든 개발 작업을 Fast/Standard/Full 파이프라인과 병렬 배치로 조율한다. 받을돈 관련 개발 요청, 기능 구현, 코드 리뷰, 테스트 작성, 디버깅, 마이그레이션 요청 시 사용한다. 후속 작업(수정, 보완, 개선, 리팩터링, 재실행, 업데이트)도 처리한다.
---

# 받을돈 개발 오케스트레이터

## 이 스킬의 목적

사용자의 개발 요청을 **Thin Workflow + Hard Guardrails**(규약 v4.2.5) 원칙으로 통제해 `PRD.md` 비즈니스 규칙과 `ARCHITECTURE_CONVENTION.md` 아키텍처를 준수하는 코드가 구현·리뷰·테스트되도록 보장한다.

이 스킬은 일반(`badeuldon_orchestrator`)·절약(`badeuldon_orchestrator_lite`)·병렬 배치(`badeuldon_orchestrator_parallel`·`badeuldon_orchestrator_parallel_lite`) 명령어가 공유한다. 일반/절약 모드는 동일한 절차와 승인·보안·테스트 기준을 적용하며, 호출하는 서브에이전트 프로필만 다르다. 병렬 배치 명령어로 진입하면 말미의 **병렬 배치 파이프라인** 절이 우선 적용된다.

- **일반 모드 프로필**: `badeuldon-developer`, `badeuldon-reviewer`, `badeuldon-tester`
- **절약 모드 프로필**: `badeuldon-developer-lite`, `badeuldon-reviewer-lite`, `badeuldon-tester-lite`

## 하드 룰 (절대 위반 불가)

1. **사용자 승인 게이트 (모든 규모 공통)**: 플랜 보고 후 **`AskUserQuestion` 선택 질의(승인/수정 요청/중단; 병렬은 multiSelect)**를 띄운다. 사용자의 선택이 돌아오기 전 어떤 서브에이전트도 호출하거나 코드를 수정하지 않는다. **승인 선택 시 같은 턴에서** 재승인 없이 진행한다(질의 취소·불가 환경은 텍스트로 승인을 요청한 뒤 턴을 종료한다). 세션 재개 시 `currentPhase=awaiting_approval`이면 플랜 요약 재보고 후 선택 질의를 재제시한다.
2. **역할 분리 (`Fast` 제외 직접 구현 금지)**: `Standard`/`Full`/병렬 규모에서 오케스트레이터는 직접 코드를 수정하지 않는다(문서 현행화 Phase 2와 기계적 검증 Phase 4·8만 직접 수행). **`Fast`(소규모)**에 한해 사용자 승인 후 메인 에이전트가 직접 수정·자체 검증한다.
3. **위임 압축 브리핑 & `PRD.md` 부분 읽기**: 모든 위임은 Agent tool로 신규 서브에이전트를 호출한다. 파일 전문 복붙을 금지하되 서브에이전트가 탐색에 헤매지 않도록 아래 4항목을 빠짐없이 압축 전달한다:
   - ① 대상 파일·수정 위치
   - ② 적용할 Rule ID 핵심 조건 및 **`PRD.md` 해당 절·행 범위** (`PRD.md` 전문 읽기 금지)
   - ③ 실행할 검증 명령어
   - ④ **파이프라인 종류(`Standard`/`Full`/`Parallel`)와 단위 테스트 작성 여부**
4. **모드 프로필 준수**: 일반 모드는 `-developer`/`-reviewer`/`-tester`만, 절약 모드는 `-developer-lite`/`-reviewer-lite`/`-tester-lite`만 호출한다. 동일 파일을 수정하는 Developer 작업은 병렬화하지 않는다.
5. **정적 검증 선행 & 로그 절단**: `bin/rubocop`, `bin/rails zeitwerk:check`, 관련 단위 테스트는 Developer 단계에서 먼저 통과시킨 뒤 Reviewer를 호출한다. 성공 로그 전문은 출력·기록하지 않고 **통과/실패 건수와 실패 스택(핵심 30~50줄 이내)**만 확인·기록한다.
6. **진행 상태 동기화**: `Standard`/`Full`/병렬에서 단계 완료 직후 `.zcode/progress.json`과 세션 todo를 갱신한다(`Fast`는 필요 시 `progress.json`만 갱신).
7. **`effort` 최초 1회 실측**: 모델 I/O 로그(`~/.zcode/cli/rollout/model-io-sess_subagent_agent_*.jsonl`의 `effort`) 실측은 **최초 구성 또는 모델 변경 직후 1회만** 수행하고, 일상 작업에서는 반복 실측과 `_workspace/00_delegation_log.md` 기록을 생략한다.

## 규모별 실행 파이프라인 (`Fast / Standard / Full`)

| 규모 | 판별 기준 | 실행 경로 (승인 게이트 공통) | `_workspace/` 산출물 |
|:--|:--|:--|:--|
| **Fast (소규모)** | 오타·메시지·포매팅·단순 설정값·주석·테스트만 추가(기능 변경 없음) | Phase 1(간이) → ✋승인 → **메인 직접 수정 + 자체 검증** (서브에이전트 스폰 생략) | 생략 (필요 시 `progress.json`만 갱신) |
| **Standard (중규모)** | 기존 로직 수정, 1~2파일 기능 변경, 로직 오류 버그 수정 | Phase 1 → ✋승인 → (소폭 문서 갱신) → **Developer(변경분 단위 테스트 작성·실행 포함)** → **Reviewer(필수)** → **Tester**(통합·엣지케이스 필요 또는 단위 테스트 부재 시 필수) → 보고 | `01_plan.md` 작성 (나머지 중간 보고서는 요약·생략 가능) |
| **Full (대규모·병렬)** | 신규 도메인/API, DB 스키마·마이그레이션, 3개+ 파일 변경, 다중 독립 태스크 | 풀 파이프라인(Phase 0~9, 3-에이전트) 또는 병렬 배치 (**테스트 파일 작성은 Tester 전담**) | Phase별 압축 불릿 기록 |

## 서브에이전트 호출 (Agent tool)

호출 시 `subagent_type`에 모드별 프로필을 지정하고 위임 압축 브리핑 4항목으로 지시한다:

- **Developer** (`badeuldon-developer[-lite]`): 대상 파일·위치, Rule ID 핵심·`PRD.md` 절·행 범위, 레이어 순서, 검증 명령어, 파이프라인 종류(`Standard`면 변경분 단위 테스트 작성·실행 포함, `Full`/병렬이면 구현 파일만).
- **Reviewer** (`badeuldon-reviewer[-lite]`, 읽기 전용): `git diff` 진입점 + 변경 심볼의 호출부·연관 타입·관련 Rule ID(`PRD.md` 지정 범위, 1-hop) 확인 지시.
  - **`APPROVED` 시**: 4줄 체크리스트(`Rule ID 정합성` / `엣지케이스·에러 처리` / `기존 타입·호출부 영향` / `판정: APPROVED`).
  - **`CHANGES_REQUESTED` 시**: Developer가 바로 수정할 수 있도록 **지적 목록(`파일:라인`, `Rule ID`, 수정 근거)**과 심각도(BLOCKER/CRITICAL/WARNING) 첨부.
- **Tester** (`badeuldon-tester[-lite]`): 대상 파일·Rule ID 시나리오·`PRD.md` 절·행 범위·실행 명령어. 통과/실패 건수와 실패 스택(30~50줄 이내)만 보고.

## Phase 0 — 컨텍스트 확인 (오케스트레이터)

1. `.zcode/progress.json` 읽기: `currentPhase != null`이면 resume 모드, `awaiting_approval`이면 플랜 재보고 후 선택 질의 재제시.
2. `Full`/병렬 새 작업에서 `_workspace/` 존재 시 직전 산출물 보존 후 초기화.
3. Git 사전 점검: `git status --short` — 미커밋 소스 변경 있으면 사용자 확인.
4. `PRD.md`에서 요청 도메인의 기능·Rule ID와 해당 절·행 범위를 식별(서브에이전트 브리핑용).
5. **규모 판별(`Fast` | `Standard` | `Full` | `parallel`)** → `progress.json`에 `pipelineType` 기록, 세션 todo 초기화.

## Phase 1 — 요구사항 분석 (오케스트레이터)

PRD에서 관련 Rule ID·에러 조건·행 범위 추출, 대상 파일·마이그레이션·PRD 갱신 필요성 식별.
- **`Standard` / `Full` / `parallel`**: `_workspace/01_plan.md` 작성(압축 불릿).
- **`Fast`**: 채팅 간이 플랜으로 대체(`_workspace/` 생략).

## ✋ 사용자 승인 게이트 (모든 규모 공통)

1. `progress.json`: `"currentPhase": "awaiting_approval"` + todo 갱신.
2. 플랜 요약 보고: 규모(`Fast`/`Standard`/`Full`/`parallel`)·실행 경로, 호출 예정 프로필(`Fast`는 메인 직접 수정 명시), 변경 예상 파일, 관련 Rule ID, 리스크·모호점.
3. 플랜 보고 출력 후 **`AskUserQuestion` 선택 질의** — 표준 선택지: **승인 — 계속 진행**(첫 번째, "이후 재승인 없음" 명시) / **수정 요청** / **중단**.
4. **선택이 돌아오기 전 서브에이전트 호출·코드 수정 금지.** 승인 선택 시 같은 턴에서 다음 단계 자동 진행. 수정 요청 시 Phase 1 재계획 후 재질의. 중단 시 진행 상태 정리 후 종료.
5. **폴백**: 질의 취소·불가 환경이면 텍스트로 승인을 요청한 뒤 **턴을 종료**한다(`awaiting_approval` 유지). 승인은 오케스트레이터만 받는다. (Plan mode UI만으로 서브에이전트 호출 차단이 보장된다고 가정하지 않는다.)

## Phase 2 — 문서 현행화 (오케스트레이터, 규칙·API 변경 시 필수)

API·도메인·비즈니스 규칙 변경이 있으면 구현 전 `PRD.md`·`AGENTS.md`를 갱신한다(신규 규칙은 Rule ID 마지막 번호+1, 재사용 금지). `Full`은 `_workspace/02_prd_update.md` 압축 기록. `Fast`처럼 규칙 변동이 없으면 생략한다.

## Phase 3 — 구현 (`Fast`: 메인 직접 / `Standard`·`Full`: Developer 위임)

- **`Fast`**: 승인 후 메인 에이전트가 직접 수정하고 정적 검증(`bin/rubocop`, 관련 테스트)을 통과시킨 뒤 바로 완료 보고로 이동한다.
- **`Standard`·`Full`**: `ARCHITECTURE_CONVENTION.md` 레이어 순서(마이그레이션 → 모델 → 서비스/폼/쿼리 → 컨트롤러 → 뷰 → 라우트 → 잡) 준수. Developer는 정적 검증과 대상 단위 테스트를 먼저 통과시킨 뒤 결과를 압축 반환한다(`Standard`는 변경분 단위 테스트 작성·실행 포함, `Full`은 구현 파일만).
- **2회 실패 시 에스컬레이션 (Circuit Breaker)**: Developer가 동일 에러·막힘으로 **2회 연속 실패**하면 즉시 중단하고 `BLOCKED`(에러 핵심, 시도 2건, 파일 경로)를 반환한다.
  1. **1차**: 오케스트레이터(메인 에이전트)가 직접 원인을 진단해 수정 방향과 함께 Developer에 재위임한다.
  2. **2차(조건부)**: 메인이 원인을 특정하기 어렵거나 절약모드에서 메인 추론 수준이 낮을 때만 Reviewer에게 짧은 조언("원인 1줄 + 수정 방향")을 받아 Developer에 재위임한다(최대 1회).
  3. 이후에도 실패하면 사용자에게 `AskUserQuestion`으로 에스컬레이션한다.

## Phase 4 — 코드 정리 (오케스트레이터, `Full` 규모)

Developer가 선행 통과시킨 정적 검증을 전체 범위에서 최종 확인한다:

```bash
bin/rubocop && bin/rails zeitwerk:check   # 스키마 변경 시 bin/rails db:migrate 포함
```

## Phase 5 — 코드 리뷰 (Reviewer 위임 — `Standard`·`Full` 필수)

검증 기준: ① PRD Rule ID 정합성(최우선) ② 데이터 무결성·보안(소유권·토큰·멱등성·noindex·권한) ③ 아키텍처 의존 방향 ④ 디자인 기준(DESIGN-1~7). Reviewer는 `git diff` 진입점 + 변경 심볼의 호출부·연관 타입·관련 Rule ID(1-hop)까지 읽고 응답한다(읽기 전용 — `Full` 보존 시 오케스트레이터가 `_workspace/05_review.md`에 전사).

- `판정: APPROVED` (4줄 체크리스트) → 다음 단계(`Standard`는 필요 시 Tester / `Full`은 Phase 7)
- `판정: CHANGES_REQUESTED` (CRITICAL/WARNING만, 지적 목록 첨부) → Phase 6 → 다음 단계 (재리뷰 불필요)
- `판정: CHANGES_REQUESTED` (BLOCKER 포함) → Phase 6 → Phase 5 재리뷰 (루프 최대 2회, 초과 시 루트 원인 분석 후 사용자 보고)

## Phase 6 — 수정 (Developer 재위임)

리뷰 지적 목록만 최소 수정(압축 브리핑). 관련 없는 코드 변경 금지. 2회 연속 동일 실패 시 Circuit Breaker 적용.

## Phase 7 — 테스트 (Tester 위임 — `Full` 필수, `Standard` 조건부 필수)

`Standard`에서는 통합·엣지케이스 검증이 필요하거나 Developer 단계 단위 테스트가 부재할 때 필수 호출한다. Rule ID별 정상/경계/예외 minitest 작성·실행(외부 API stub 필수, 전역 카운트 단언 금지). 성공 로그 전문은 생략하고 통과/실패 건수와 실패 스택(30~50줄 이내)만 보고. 실패 분류: 코드 버그 → Phase 6, 테스트 오류 → Phase 7 재실행.

## Phase 8 — 실행 검증 (오케스트레이터, `Full` 규모)

라우트·마이그레이션·부트 영향이 있으면 `bin/ci` 및 로컬 부트/응답 확인([수정 필요] WARN은 Phase 6 회귀). 결과 요약만 `_workspace/08_run_report.md` 기록.

## Phase 9 — 완료 보고 (오케스트레이터)

변경 파일 요약, 리뷰·테스트·검증 결과, 실행 모드·규모·호출 프로필을 간결하게 보고 → 주요 완료 내역은 `docs/OPERATIONS_LOG.md`(필요 시 `AGENTS.md` 요약) 갱신 → `.zcode/progress.json` 리셋(`currentPhase: null`) → **완료 보고 마지막에 다음 고정 문구를 반드시 출력한다**:

> **다음 작업은 새 세션(⌘N)에서 시작하세요.**

Git 커밋은 사용자 요청 시 `badeuldon-git-deploy` 스킬로 수행한다.

## 에러 핸들링

| 상황 | 대응 |
|:--|:--|
| Developer 동일 에러 2회 연속 실패 | **Circuit Breaker**: `BLOCKED` → 1차 메인 직접 진단·재위임 → 난해·절약모드 저추론 시 Reviewer 조언("원인 1줄 + 수정 방향") 후 재위임(최대 1회) → 재실패 시 `AskUserQuestion`으로 사용자 에스컬레이션 |
| 서브에이전트 런타임 실패 | 1회 재시도(신규 호출) → 재실패 시 누락 명시 후 보고 |
| 비즈니스 규칙 충돌·모호함 | PRD 원문 인용, 해석 모호 시 사용자 질의 |
| 테스트 실패 | 코드 버그(Phase 6) vs 테스트 오류(Phase 7) 분기 |
| 리뷰 루프 2회 초과 | 루트 원인 분석 후 사용자 보고 |

## 병렬 배치 파이프라인 (병렬 명령어 진입 시 우선 적용 — 규약 v4.2.5 §6.14)

서로 독립된 다수 작업을 일괄 처리할 때 **구현(Phase 3-P)과 테스트 작성(Phase 7-P)만 병렬 fan-out**하고 문서 현행화·통합·리뷰·게이트 실행은 직렬 배치로 처리한다.

**Phase 구조**: 0(컨텍스트) → 1-P(태스크 분해·소유권 표 `01_plan.md`) → ✋승인 게이트 **배치 단위 1회**(`AskUserQuestion` multiSelect 태스크 선택·확정 — 승인 전 스폰 금지, 승인 시 같은 턴 진행) → 2(문서 현행화 직렬 1회) → 3-P(병렬 구현 fan-out, Developer N개·동시성 상한 기본 3) → 3-S(통합 — 결선·공유 파일·마이그레이션 단 1회) → 4→5→6?(직렬 배치 1사이클) → 7-P(병렬 테스트 작성 — 선택) → 7-S(전체 게이트 1회) → 8→9(직렬 + 새 세션 고정 안내).

**병렬 안전 판정 3조건** (미충족은 3-S 통합 작업으로):
1. 파일 소유권 분리 — 태스크 간 생성/수정 파일 미중복
2. 의존 없음 — 같은 배치 다른 태스크 산출물 미참조
3. 공유 파일 비수정 — `config/routes.rb`·마이그레이션 체인·PRD/AGENTS·`progress.json` 직접 수정 없음

**fan-out 위임 필수 제약** (각 병렬 Developer/Tester 지시서에 압축 브리핑 4항목과 함께 명시):
- 소유권 화이트리스트(자기 태스크 파일만) · 자체 검증은 자기 파일/경로 스코프만(전체 테스트·repo-wide 명령 금지)
- **테스트 파일 작성 금지(3-P Developer)**: 병렬 배치의 테스트 작성은 Phase 7-P Tester 전담 — 3-P Developer는 구현 파일만 수정
- 정적 검증 선행 + 로그 절단(30~50줄 이내) · 2회 연속 실패 시 `BLOCKED` 반환(Circuit Breaker)
- 문서 수정 금지(Phase 2 확정분) · `PRD.md` 전문 읽기 금지(브리핑 지정 절·행 범위만) · `effort` 실측은 최초 구성·모델 변경 직후 1회만
- **워크트리 되돌림 금지**: `git show HEAD:`·`git checkout`·`git restore`·`git stash` 등 git 명령으로 워크트리 파일을 쓰거나 되돌리지 않는다(원본 확인은 `git diff` 읽기만, 수정은 Edit/Write 도구만; 미커밋 배치가 있으면 fan-out 전 `tmp/backups/` tar 백업)

**상태·산출물·충돌 검증**: `progress.json`은 오케스트레이터만 기입(`pipelineType: "parallel"` + `parallelTasks`). 태스크별 산출물은 `_workspace/parallel/<task-id>/`(압축 불릿). 완료 수신마다 `git diff`를 소유권 표와 대조해 위반 시 재위임한다.
