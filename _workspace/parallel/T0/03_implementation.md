# T0 — 공유 결선 구현 결과

배치: 런칭 테스트 결함 일괄 수정(병렬·절약 모드) · 관련 결정: `PRD.md` Q35·Q36·Q40 · Rule ID: PLAN-5, PLAN-9, ADMIN-11, SHARE-4.

## 변경·생성 파일 목록

### 생성
- `db/migrate/20261202063604_add_order_id_to_payment_passes.rb`
- `db/migrate/20261202063605_create_card_registration_tokens.rb`
- `app/models/card_registration_token.rb`
- `app/javascript/controllers/viewer_beacon_controller.js`
- `app/javascript/controllers/card_registration_poll_controller.js`
- `test/models/card_registration_token_test.rb`

### 수정
- `db/schema.rb` (마이그레이션 반영으로 자동 갱신 — version `2026_12_02_063605`)
- `app/models/payment_pass.rb` (`belongs_to :order, optional: true` 추가)
- `config/routes.rb` (라우트 4개 추가)

### 미수정(관례 유지)
- `app/javascript/controllers/index.js`: 이미 `eagerLoadControllersFrom("controllers", application)`으로 `config/importmap.rb`의 `pin_all_from "app/javascript/controllers", under: "controllers"` 하위 `*_controller.js` 전체를 일괄 등록한다. 수동 `application.register`를 중복 추가하면 비동기 일괄 로드와 충돌해 `viewer-beacon` 컨트롤러의 `connect()`가 두 번 실행될 위험이 있어 기존 관례를 그대로 유지했다.

## 작업 항목별 요약

1. **마이그레이션 ① + `PaymentPass` 연관 (Q35 · PLAN-9 · ADMIN-11)**
   - `payment_passes`에 `order_id`(integer, `null: true`) 컬럼 및 일반 인덱스(`index_payment_passes_on_order_id`) 추가. 외래 키 제약 없음.
   - `PaymentPass`에 `belongs_to :order, optional: true` 추가.
2. **마이그레이션 ② + `CardRegistrationToken` 모델 (Q40 · PLAN-5)**
   - `card_registration_tokens` 테이블 생성: `user_id`(integer, `null: false`, 인덱스), `token_digest`(string, `null: false`, 유니크 인덱스), `expires_at`(datetime, `null: false`), `used_at`(datetime, `null: true`), `timestamps`. 외래 키 제약 없음.
   - `CardRegistrationToken`: `belongs_to :user`, `token_digest`(presence·uniqueness), `expires_at`(presence) 검증.
   - `issue_for!(user, ttl: 24.hours)` — `SecureRandom.urlsafe_base64(32)` 원문을 생성하고 `Digest::SHA256.hexdigest`만 DB에 저장한 뒤 원문을 반환.
   - `lookup(plain_token)` — 공백이면 `nil`, `token_digest` 일치 + `used_at` 없음 + `expires_at > Time.current`인 행만 반환.
   - `usable?` / `consume!` — `used_at` 최초 시각 기록, `with_lock` 기반 멱등 처리(재호출 시 기존 `used_at` 유지).
3. **라우트 4개 (`config/routes.rb` — Q36 · Q40)**
   - `POST /b/:token/view` → `viewer#record_view` (`as: :viewer_view`) — 지시서에는 `post "view"`로 표기되었으나 기존 `scope "/b"` 블록이 `/:token` 접두를 각 라우트에 명시하는 구조이고 `01_plan.md`·`T2/spec.md` 모두 `POST /b/:token/view`·`viewer_view_path(invoice.token)`을 계약으로 두므로 `post "/:token/view"`로 반영.
   - `POST /app/subscription/card_registration_tokens` → `app/subscriptions#create_card_registration_token` (`as: :card_registration_tokens_app_subscription`).
   - `GET /card_registrations/:token` → `app/card_registrations#show` (`as: :card_registration`).
   - `GET /card_registrations/:token/callback` → `app/card_registrations#callback` (`as: :card_registration_callback`).
   - 컨트롤러 액션 본문은 미구현(T2·T9 담당).
4. **Stimulus 스텁 2개 (Q36 · Q40)**
   - `viewer_beacon_controller.js`: `@hotwired/stimulus` import, `url`·`token` values 정의, `connect()`에서 `this.sent` 가드로 1회만 `POST` 비콘 전송(`X-CSRF-Token`, `Accept: application/json`, `credentials: "same-origin"`).
   - `card_registration_poll_controller.js`: `@hotwired/stimulus` import, `connect() {}` 빈 스텁.

## 검증 결과

- `bin/rails db:migrate`: 2건 정상 적용 (`20261202063604`, `20261202063605`), `db/schema.rb` 갱신 완료.
- `bin/rails zeitwerk:check`: 통과 (`Otherwise, all is good!`).
- `bin/rubocop` (변경 Ruby 6파일): `6 files inspected, no offenses detected`.
- `bin/rails routes | grep -E "viewer_view|card_registration"`:
  - `card_registration_tokens_app_subscription POST /app/subscription/card_registration_tokens(.:format) app/subscriptions#create_card_registration_token`
  - `viewer_view POST /b/:token/view(.:format) viewer#record_view`
  - `card_registration GET /card_registrations/:token(.:format) app/card_registrations#show`
  - `card_registration_callback GET /card_registrations/:token/callback(.:format) app/card_registrations#callback`
- `bin/rails test test/models/card_registration_token_test.rb test/integration/javascript_importmap_test.rb`: `7 runs, 46 assertions, 0 failures, 0 errors, 0 skips`.

## 막힌 점 · 특이사항

- 없음. 위 `config/routes.rb`의 `/:token/view` 보정 및 `index.js`의 `eagerLoadControllersFrom` 관례 유지 2건은 후속 태스크(T2·T9)와의 계약 정합을 위해 확인 후 반영했다.
