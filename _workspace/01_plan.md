# 01_plan — 바로빌 운영 키 결함 수정(A) + 웹·잡 통합(B) (2026-12-14)

- 접수: 2026-12-14 07:59 운영 조회에서 발견(런칭 테스트 체크리스트 §7 94·차단) → 사용자 "둘다 진행해주세요"
- 순서: **A → 커밋·배포·운영 검증 → B → 커밋·배포·옛 잡 컨테이너 삭제·검증**(따로 배포해 원인을 가릴 수 있게). 배포는 발송 시간대(평일 09:00~09:35·14:00~14:15·06:05~06:35 KST)를 피한다
- 시작 상태: HEAD `6de845d`·운영 `321d07a`·미커밋 문서 4파일(`AGENTS.md`·`LAUNCH_TEST_CHECKLIST.md`·`docs/OPERATIONS_LOG.md` — §7 94 발견 기록, `ARCHITECTURE_CONVENTION.md` — 사용자 수정분 v1.2.0). 직전 `_workspace` 루트 산출물(12-11 전자세금계산서 작업)은 HEAD와 동일해 git 이력에 보존돼 있다.

## A. 바로빌 운영 키 결함 — 규모 **Standard**(로직 버그 수정) · lite 프로필

- 결함: `BaroBill::ClientService#default_auth_key`가 조건 없이 `credentials.barobill.test_auth_key`를 돌려준다. 생성자의 `release:` 기본값(`release_mode?` — 운영 = true)은 엔드포인트만 바꿔서 운영에서 RELEASE 호스트에 테스트 키가 간다 → 모든 호출 `-10002`(회원사 가입 첫 단계부터 실패). 앱 호출 지점 8곳이 전부 키를 넘기지 않는 기본 생성자를 쓴다. 자동 테스트는 `auth_key:`를 항상 직접 넘겨 통과했다.
- 수정 1파일(`app/services/baro_bill/client_service.rb`): 생성자를 `initialize(auth_key: nil, release: release_mode?, keys: default_keys, savon_factory: …)`로 바꾸고 `@auth_key = auth_key || keys.fetch(release ? :release : :test)` — 기본 키가 **결정된 `release` 값**을 따르게 한다(래퍼 공통 패턴 "credentials 기본값 + 초기화 인자 주입"). `private def default_keys`는 `{ test: credentials.barobill&.test_auth_key, release: …release_auth_key }`. 머리 주석 갱신. 메모리 패치로 동작 검증 완료(운영 모드 → 운영 키·RELEASE, 아니면 테스트 키·TESTBED, 명시 키 우선).
- 테스트(`test/services/baro_bill/client_service_test.rb`에 2건): ① 키 미지정 + `release: true` → `CERTKEY`가 운영 키·RELEASE WSDL ② 키 미지정 + `release: false` → 테스트 키·TESTBED WSDL. savon 대역만 쓴다(실호출 없음 — TEST_GUARD).
- Rule: **TAX-1**(PRD 253행)·**TAX-4**(256행) — 규칙 변경 없음(구현 결함)이라 PRD 수정 없음
- 경로: Developer-lite(단위 테스트 작성·실행 포함) → Reviewer-lite(필수) → Tester 생략(단위 테스트 있음, 통합 검증은 배포 뒤 운영 runner) → `bin/ci` → 커밋·push·`bin/kamal deploy` → 운영에서 `BaroBill::ClientService.new`로 `GetBalanceCostAmount` 11,000원 확인(읽기 전용·무료) → 체크리스트 §7 94 ☑·AGENTS.md ①·운영 로그

## B. 웹·잡 통합(`SOLID_QUEUE_IN_PUMA`) — 규모 **Fast**(설정값·테스트·문서) · 메인 직접

- 기준: `ARCHITECTURE_CONVENTION.md` v1.2.0(§11.3·§12)·서버 공용 `~/server-ops/DEPLOY_CONVENTION.md` §3. 같은 서버의 다른 앱이 이미 그 방식.
- `config/deploy.yml`: `job:` role 주석 처리(분리 조건 명시), `env.clear`에 `SOLID_QUEUE_IN_PUMA: "true"`, 머리 주석. `config/puma.rb`는 플러그인 줄이 이미 있어 변경 없음(워커 수 주석만).
- `test/config/deploy_env_test.rb`: 가드 — ① `SOLID_QUEUE_IN_PUMA`이 `"true"` ② `servers`에 `job` role이 없다(공존하면 잡이 두 벌) ③ `config/puma.rb`에 플러그인 줄
- 문서: `AGENTS.md` 87행(운영 토폴로지·발송 시간대 배포 금지) · `docs/OPERATIONS_LOG.md` · `ARCHITECTURE_CONVENTION.md` §11.3에 "Puma 워커 수 2 이상" 조건 한 줄 · 서버 `~/server-ops`(README §5·PORTS §6 행과 변경 이력·`reference/badeuldon/config/deploy.yml`·MANIFEST — 편집 전 서버 pull·diff)
- 경로: `bin/kamal config`(출력 미인쇄)·`bin/ci` → 커밋·push·배포 → **옛 `badeuldon-job-<SHA>` 컨테이너를 직접 중지·삭제**(Kamal은 없어진 role을 안 지움) → 웹 컨테이너 프로세스 트리(Puma + 감독자·디스패처·워커·스케줄러)·`/up` 200·반복 작업 재개·실패 Execution 0·메모리 확인 → 완료 보고

## 리스크

- A: 운영 첫 호출은 잔액 조회뿐(발행 아님). B: 첫 배포 뒤 옛 잡 컨테이너를 지우지 않으면 옛 코드 감독자가 함께 돈다 — 삭제를 검증 목록에 넣었다. 통합 뒤에는 웹 재배포마다 잡이 재시작된다(중단된 잡은 실패로 남고 자동 재시도 없음) → 발송 시간대 배포 금지를 운영 규칙으로 적는다.
