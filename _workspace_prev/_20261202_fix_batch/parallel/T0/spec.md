# T0 — 공유 결선(선행·직렬 1개) 지시서

배치: 런칭 테스트 결함 일괄 수정(병렬·절약 모드). 계획은 `_workspace/01_plan.md`, 결정 기록은 `PRD.md` §Q34~Q40.
목적: 뒤에서 병렬로 들어갈 9개 태스크가 공유하는 **라우트·마이그레이션 체인·Stimulus 등록**을 한 번에 반영해, 병렬 Developer들이 공유 파일을 건드리지 않게 한다.

## 소유권 화이트리스트(이것만 수정·생성)
- `db/migrate/` 신규 2개(UTC 접두 자동 생성명 — `bin/rails generate migration` 사용), `db/schema.rb`(마이그레이션 반영으로 갱신)
- `config/routes.rb`
- `app/models/payment_pass.rb`(연관 1줄), `app/models/card_registration_token.rb`(신규)
- `app/javascript/controllers/index.js`, `app/javascript/controllers/viewer_beacon_controller.js`(신규 스텁), `app/javascript/controllers/card_registration_poll_controller.js`(신규 스텁)
- 테스트: `test/models/card_registration_token_test.rb`(신규)

그 밖의 파일(PRD.md·AGENTS.md·LAUNCH_TEST_CHECKLIST.md·`.zcode/progress.json`·다른 app/ 파일)는 수정하지 않는다.

## 작업 항목
1. **마이그레이션 ①** `payment_passes`에 `order_id`(integer, `null: true` — 기존 행은 연결 없음) 컬럼 + 인덱스. 외래 키 제약은 걸지 않는다(주문은 회원 삭제 때 연쇄 삭제되고 패스도 함께 삭제되므로 모델 연관으로만 잇는다 — Q35 구현 메모). `PaymentPass`에 `belongs_to :order, optional: true` 추가.
2. **마이그레이션 ②** `card_registration_tokens` 테이블(Q40): `user_id`(integer, null: false)·`token_digest`(string, null: false — 유니크 인덱스)·`expires_at`(datetime, null: false)·`used_at`(datetime, null: true)·timestamps. 외래 키 없음(기존 표 관례대로 모델 연관).
3. **모델** `CardRegistrationToken`(Q40): `belongs_to :user`. 토큰은 평문을 저장하지 않는다 — 원문 `SecureRandom.urlsafe_base64(32)`, 저장은 `Digest::SHA256.hexdigest`. 클래스 메서드 `issue_for!(user, ttl: 24.hours)`(원문을 반환), `lookup(plain_token)`(digest로 찾고 `used_at`이 없고 `expires_at`이 미래인 행만 — 만료·사용 완료는 nil), 인스턴스 `usable?`, `consume!`(used_at 기록, 멱등). 검증: user·token_digest·expires_at 존재. 주석으로 "비로그인 카드 등록 전용 페이지(PLAN-5·Q40) — 24시간·1회용"을 적는다.
4. **라우트**(`config/routes.rb`):
   - 뷰어 블록(`scope "/b"`) 안에 `post "view", to: "viewer#record_view", as: :viewer_view` — 열람 기록 JS 비콘(Q36). 컨트롤러 액션 구현은 T2가 한다(라우트만 먼저).
   - `/app` 네임스페이스 안(로그인 필요)에 `POST /app/subscription/card_registration_tokens` → `app/subscriptions#create_card_registration_token`(커스텀 액션은 `resource :subscription`의 member/collection 블록으로 정의 — URL에 동사 금지 규칙에 맞춰 자원명으로).
   - 최상위(비로그인)에 `GET /card_registrations/:token` → `app/card_registrations#show`(as `card_registration`), `GET /card_registrations/:token/callback` → `app/card_registrations#callback`(as `card_registration_callback`). 두 컨트롤러 액션 구현은 T9가 한다.
5. **Stimulus 스텁**: `viewer_beacon_controller.js` — `import { Controller } from "@hotwired/stimulus"`; `connect()`에서 요소의 `data-viewer-beacon-url-value`·`data-viewer-beacon-token-value`를 읽어 `fetch(url, { method: "POST", headers: { "X-CSRF-Token": document.querySelector("meta[name=csrf-token]")?.content, "Accept": "application/json" }, credentials: "same-origin" })`를 한 번만 보내는 최소 구현(T2가 다듬는다). `card_registration_poll_controller.js` — `connect()`만 있는 빈 스텁(T9가 채운다). `index.js`에 두 컨트롤러를 `controllers/…` importmap 이름으로 등록(상대 경로 금지 — 기존 줄 관례 그대로).
6. **검증**: `bin/rails db:migrate` → `bin/rails zeitwerk:check` → `bin/rubocop`(변경 파일) → `bin/rails routes | grep -E "viewer_view|card_registration"` 로 4개 라우트 확인 → `bin/rails test test/models/card_registration_token_test.rb`(정상 발급·조회, 만료·사용 완료 조회 nil, consume! 멱동 — 고정 미래 날짜 대신 `travel_to` 사용) → `test/integration/javascript_importmap_test.rb`(importmap 등록 정합 가드).

## 공통 제약(모든 서브에이전트 공통)
- git 명령으로 워크트리 파일을 쓰거나 되돌리지 않는다(`git show HEAD:`·`git checkout`·`git restore`·`git stash` 금지). 원본 확인은 `git diff`·`git status` 읽기만. 파일 수정은 Edit/Write 도구만.
- 소유권 화이트리스트 밖 파일은 수정·생성하지 않는다.
- 전체 테스트(`bin/rails test`·`bin/ci`)·서버 부트는 실행하지 않는다 — 자기 파일 범위 테스트만.
- 테스트에서 솔라피·포트원·바로빌·메일 API를 실제 호출하지 않는다(stub/래퍼 주입). 이 Mac의 test 환경은 운영 credentials를 로드한다(실호출 시 TEST_GUARD로 실패).
- 테스트 픽스처에 고정 미래 날짜를 넣지 않는다. `travel_to` 바깥에서 "오늘 기준"으로 초기화되는 레코드를 만들지 않는다.
- 들여쓰기 2칸·RuboCop(omakase) 0 에러. JS import는 importmap 이름만. 컨트롤러 액션 10줄 이내·뷰에서 쿼리 금지·사용자 입력은 `<%= %>` 이스케이프(`raw`·`html_safe` 금지).
- 커밋·푸시·배포를 하지 않는다.
- 완료 뒤 `_workspace/parallel/T0/03_implementation.md`에 변경 파일 목록·요약·검증 결과를 적는다. 막히면 추측으로 넘기지 말고 그 상태를 그대로 적는다.
