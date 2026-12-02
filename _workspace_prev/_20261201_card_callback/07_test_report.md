# 07_test_report.md — 카드 등록(빌링키 발급) 결과 확정(PLAN-5 — 2026-12-01) 테스트 보고

- 실행: Tester (2026-12-01) · 기준: 지시서 7항목 + `_workspace/01_plan.md` §5·`03_implementation.md`·`05_review.md`(Tester 중점 제안)
- 원칙 준수: 포트원 실호출 0건(전부 `with_portone_client`/FakePortOneClient + `with_portone_channel_keys` 밀봉), 전역 카운트 단언 없음(범위 한정), 고정 미래 날짜 없음, `travel_to` KST 고정.

## 1. 기존 테스트와의 중복 대조 결과 (생략한 항목)

- **항목 5(쿠폰 예약 회원의 카드 등록 → coupon_redeemed 감사)**: `test/controllers/app/subscriptions_coupon_test.rb`가 2차 구현에서 검증 통과형 조회 응답+밀봉으로 갱신되어 감사 기록·IP 기록·비예약 미기록까지 전부 커버 — 생략.
- **항목 2의 검증기 변형(channels 문자열·customer 문자열·문자열 키 Hash·channels 빈 배열)**: `test/services/port_one/billing_key_verifier_test.rb`가 단위 레벨로 전부 커버 — 서비스 레벨 재시험은 생략(서비스는 `verify_billing_key!`에서 검증기를 그대로 통과시키는 얇은 호출).
- **항목 1의 서비스 레벨 재등록 가드(billingKey 경로)**: `upgrade_service_test.rb` "이미 카드가 등록된 활성 Plus 구독의 재등록은 거부…"에 존재 — 중복이므로 컨트롤러 토큰 경로만 추가.

## 2. 추가한 테스트 (7건)

### `test/controllers/app/subscriptions_controller_test.rb` (5건)
1. `활성 Plus의 토큰 경로(billingIssueToken 쿼리) 재호출도 거부되고 포트원을 호출하지 않는다 (PLAN-5 C-1)` — 항목 1(b): NEEDS_CONFIRMATION+토큰 재호출 → "이미 등록된 카드가 있습니다" alert·주기 불변·API 호출 0.
2. `공백만 있는 billingKey 쿼리는 빈 요청 안내로 흡수되고 API를 호출하지 않는다` — 항목 4 경계(`billingKey=%20` → presence로 빈 값 처리).
3. `구 쿼리명 issue_token으로 온 카드 등록 콜백도 호환 수용된다` — 항목 4: GET 콜백 + `issue_token` 쿼리 → 저장·활성화·confirm 인자 전달 확인.
4. `조회(get_billing_key) 실패(404)도 303 알림으로 흡수되고 구독이 유지된다` — 항목 3: API 오류의 컨트롤러 표면 + 안내 문구에 키 값 비노출 단언.
5. `타 회원의 빌링키 콜백은 타 회원 구독에 어떤 영향도 남기지 않는다 (PLAN-5 fail-closed)` — 항목 4: gamma가 epsilon의 실제 키로 콜백 → customer_mismatch로 거부되고 **epsilon 구독(주기·키·active) 불변**까지 단언.

### `test/services/subscriptions/upgrade_service_test.rb` (2건)
6. `토큰 경로에서 발급은 성공해도 재조회 검증 실패면 저장하지 않는다 (confirm 후 우회 차단)` — 항목 2: 토큰(confirm 성공)+다른 회원 고객의 키 재조회 → UpgradeError·구독 불변·get_billing_key 호출 확인 + **Rails.logger를 StringIO로 교체해 warn 로그에 `reason=customer_mismatch`·`user_id`만 있고 키·토큰 값이 없음을 단언**(P4).
7. `토큰 경로에서 발급 성공 뒤 재조회가 ApiError면 거부되고 구독이 유지된다` — 항목 3(b): confirm은 성공, get_billing_key TIMEOUT → UpgradeError·구독 불변.

## 3. 실행 결과

- `bin/rubocop` (변경 2파일): **no offenses**
- `bin/rails test test/services/subscriptions/upgrade_service_test.rb test/controllers/app/subscriptions_controller_test.rb test/services/port_one/billing_key_verifier_test.rb` → **63 runs, 494 assertions, 0 failures, 0 errors**
- 회귀 3회 연속(`test/system/javascript_controllers_load_test.rb` + `test/integration/javascript_importmap_test.rb` + `test/system/app_billing_channel_key_notice_test.rb`): **3회 모두 4 runs, 0 failures** (2회차 18 assertions, 3회차 18 assertions — 시스템 테스트 assertion 수의 미세 변동은 브라우저 로드 순서 단언 특성, 실패 없음)
- `test/fixtures_no_future_date_test.rb` → 8 runs, 0 failures (날짜 폭탄 가드)
- `bin/ci`·전체 테스트는 실행하지 않음 — 오케스트레이터 Phase 8 몫.

## 4. 발견한 코드 버그

**없음.** 추가한 7건 전부 최초 실행에서 통과 — 구현이 지시서·리뷰 반영 사양과 일치.

## 5. 확인된 현재 동작 (의도대로인 것)

- 재등록 가드는 `pg_billing_key.present? && (active? || trialing?)`로 토큰·키 양 경로에서 포트원 호출 전에 차단되고, cancelled(해지 잔여 기간)·키 없는 Free·expired는 허용된다(기존 테스트 + 신규 컨트롤러 토큰 경로 회귀).
- 토큰 경로에서 confirm 성공 후에도 재조회 검증이 실패하면 저장되지 않는다(confirm-only 우회 불가).
- API 오류(404·TIMEOUT)는 `카드 등록에 실패했습니다` 안내로 흡수되고 키 값은 안내·로그 어디에도 노출되지 않는다.
- 검증 실패 로그는 사유 라벨·user_id만 기록한다.
- 컨트롤러는 `NEEDS_CONFIRMATION` 단독·`code`+`billingKey=undefined`·공백 키를 포트원 호출 없이 흡수하고, 구 `issue_token` 쿼리도 수용한다.
- 한 회원의 콜백 실패가 제3자 구독에 영향을 남기지 않는다.

## 6. 우려사항 (코드 변경 권고 아님 — 관리 대상)

1. **테스트 채널 `channels[].type == "TEST"` 미실측**(plan §6·review O-2 유지) — 검증기가 `live_channel? == false` 기대값 TEST로 고정돼 있어, 실제 테스트 채널 응답의 type이 다르면 정상 등록이 env_mismatch로 막힌다. 배포 뒤 사용자 휴대폰 실등록(J-04-1~3)으로 확인 필요.
2. 검증기는 `status` 값을 보지 않는다(deletedAt·키·채널·고객 대조로 커버 — fail-closed 쪽이므로 안전).
3. 컨트롤러 `update`의 조기 리다이렉트 조건(`issue_token.blank? && (billing_key.blank? || code.present?)`) 덕에 `code`+유효 키 조합도 서비스에 도달하지 않는다 — SDK가 실패 리디렉트에 키를 실지 않음이 확인된 현 스펙 기준으로는 정합. 포트원이 실패 시에도 `billingKey`(실제 값)를 실어 보내는 변형이 나오면 이 조합이 저장 없이 취소 안내로 흡수되는지 재확인 필요(현 스펙·실측과 어긋나는 가정이므로 현시점 결함 아님).

## 날짜 폭탄 수정(2026-12-01 bin/ci)

`bin/ci`에서 오늘 날짜(2026-12-01)에만 실패하는 테스트 1건 — 코드 버그가 아닌 테스트의 날짜 의존.

- **대상**: `test/models/recurring_invoice_test.rb` — "advance! — last_issued_on·last_invoice를 남기고 다음 달 N일로 이동한다(월 경계)"
- **원인**: `schedule.save!`를 `travel_to` 바깥(실제 오늘)에서 실행해 `initialize_next_issue_on!`이 실제 오늘 기준 커서를 만들었다. 작성일(11-27)에는 구값이 2026-11-28이라 통과했으나 11-29부터는 구값이 그 달의 28일이라 `advance!` 뒤 기대값(2026-12-28)과 어긋났다. 모델 `advance!`(`next_issue_on.next_month.change(day:)`)는 설계대로 정상.
- **수정**: 같은 파일 `hold!`·`due_or_overdue` 테스트의 관례대로 `travel_to` 블록 안에서 `schedule.update!(next_issue_on: Date.current)`로 당일 발행 상태를 명시한 뒤 `advance!`를 호출(주석 1줄 추가). 기대값은 고정 시각 기준 명시 날짜 그대로.
- **같은 패턴 점검(정적)**: 발견 **없음**. 확인한 파일 —
  - `test/models/recurring_invoice_test.rb` 전체(나머지 테스트는 travel 안 생성·명시 커서 관례 준수)
  - `test/services/recurring_invoices/issue_service_test.rb` — `create_schedule` 헬퍼가 저장 뒤 `next_issue_on: Date.new(2026, 11, 10)`으로 항상 고정(안전)
  - `test/controllers/app/recurring_invoices_controller_test.rb` — `next_issue_on`은 `assert_not_nil`만 사용(날짜 값 의존 없음)
  - `test/jobs/sales_recurring_test.rb` — `Date.current`를 전부 travel 블록 안에서 사용(안전)
  - `test/system/` — 반복 청구 시스템 테스트 없음(`app_invoice_*` 3종은 반복 청구와 무관)
- **실행 결과**:
  - `bin/rails test test/models/recurring_invoice_test.rb test/services/recurring_invoices` — **22 runs, 106 assertions, 0 failures, 0 errors**
  - `bin/rails test test/jobs/sales_recurring_test.rb test/controllers/app/recurring_invoices_controller_test.rb` — 10 runs, 47 assertions, 0 failures
  - `bin/rubocop test/models/recurring_invoice_test.rb` — 1 file inspected, no offenses
- 전체 `bin/ci`는 오케스트레이터 몫으로 미실행.
