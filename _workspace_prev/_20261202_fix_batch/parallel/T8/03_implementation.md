# T8 구현 보고 — 구독 선불·환불 정책·주문 화면

- 대상 Rule ID: `PLAN-4`, `PLAN-5`, `PLAN-9`, `ADMIN-4`, `ADMIN-11`, 결정 기록 `Q34`·`Q35` (`PRD.md` v0.54)
- 화이트리스트 준수 확인: T8 소유 파일만 수정(T0 `payment_passes.order_id`·`PaymentPass belongs_to :order`는 읽기 전용 사용, `app/helpers/admin/orders_helper.rb`·T7·T9·routes·db·fixtures·문서 3종 미수정).

---

## 1. 변경 파일 목록

### 앱 코드 (9파일)
- `/Users/gimgeonjun/products/badeuldon/app/models/subscription.rb`
  - `in_active_trial?`, `in_cancelled_grace_period?` 판정 추가.
  - `activate!`: 체험 중 등록은 `current_period_start = current_period_end = trial_ends_at`(결제한 기간 없음), 해지 잔여 기간 재등록은 기존 `current_period_end` 유지(무료 1개월 추가 방지), 체험 없음·만료는 `now ~ now + 1개월`.
  - `cancel!`: 체험 중(`trialing?` 또는 `trial_ends_at > now`) 해지 시 `current_period_end = trial_ends_at` 고정.
- `/Users/gimgeonjun/products/badeuldon/app/services/subscriptions/upgrade_service.rb`
  - `register_card`: 빌링키 검증 후 `with_lock` 안에서 재등록 가드 재검사 → 체험 중·해지 잔여 기간이면 즉시 차감 없이 `activate!`, 체험 없음·만료면 `charge_initial_and_activate!`로 즉시 첫 차감(주문 `paid`·쿠폰 소비·`now ~ +1개월`).
  - 첫 차감 명확 실패 시 주문 `failed` + Plus 비활성(`free?`, `pg_billing_key` 미저장) + `UpgradeError`("카드 등록은 됐지만 결제에 실패했습니다. 다시 시도해 주세요.") — 재시도 가능. 모호 실패(TIMEOUT)는 `pending` + `ambiguous` + `order.pg_billing_key` 보존으로 웹훅 `settle_renewal` 회복 경로 유지.
  - `guard_card_registration!`: 이미 등록된 활성 Plus 구독(`plus? && pg_billing_key.present? && (active? || trialing?)`)만 차단.
  - `renew` / `renewal_due?` / `extend_period!` / `advance_dunning!`: `trialing` + 빌링키 보유 + `trial_ends_at <= now` 대상 포함 — 성공 시 `active`·`[trial_ends_at, +1개월]`, 실패 시 `active`·`current_period_end = trial_ends_at`와 함께 dunning 진입(3회 소진 → `cancelled` → 다음 스윕 `expire!`).
- `/Users/gimgeonjun/products/badeuldon/app/jobs/subscription_renewal_job.rb`
  - `due_subscriptions`: `active`/`cancelled` 중 `current_period_end <= now`와 함께 `trialing` + `pg_billing_key` 보유 + `trial_ends_at <= now` 대상 포함.
- `/Users/gimgeonjun/products/badeuldon/app/services/orders/fulfill_pass_service.rb`
  - `issue_pass!`: 발급하는 `PaymentPass`에 `order: @order` 연결(T0 `order_id` 컬럼 사용).
- `/Users/gimgeonjun/products/badeuldon/app/services/orders/refund_service.rb`
  - 전용 예외 `PassInUse`, 상수 `REFUND_SETTLEMENT_NOTICE`·`ORDER_STATUS_LABELS`, 대상 패스 단일 출처 `.target_pass_for(order)`(연결 `order_id` 우선 → 레거시 미연결 패스 만료 임박순, 소진 0건 포함).
  - 사전 가드 직후·PG 시도 감사/취소 호출 전 `verify_pass_unused!`: 수금 패스 1건이라도 사용(`remaining_uses < total_uses`) 시 `order_refund_blocked` 감사 기록(사유·잔여 건수·IP) 후 `PassInUse`("이미 사용한 수금 패스가 있어 환불할 수 없습니다(잔여 N건)") 발생.
  - `revoke_passes!`: `order_id` 연결 패스 존재 시 해당 주문 패스만 `with_lock`으로 직접 차감(타 주문 패스 보호), 레거시는 기존 `PaymentPass.revoke_uses!` 유지.
  - `success_result`·`record_audit!`: 금액 `"4,000원"` 쉼표 통일, 실행 결과 notice에 `REFUND_SETTLEMENT_NOTICE` 포함.
- `/Users/gimgeonjun/products/badeuldon/app/controllers/admin/orders_controller.rb`
  - `refund`: `rescue Orders::RefundService::PassInUse`로 422 재렌더 + 알림 표시.
  - `set_order`: `@refund_target_pass`, `@refund_effect_summary`(잔여 건수 포함), `@refund_confirm_message`(원화 표기·잔여 건수·소요 기간 안내), `@formatted_metadata` 공급.
  - `helper_method :order_status_label, :format_won, :order_product_label` 추가(화이트리스트 외 `orders_helper.rb` 미수정).
- `/Users/gimgeonjun/products/badeuldon/app/views/admin/orders/index.html.erb`
  - 한국어 상태 라벨(대기·결제 완료·취소·환불·결제 실패 — 필터와 일치), `결제일` 열 추가, 금액 `"4,000원"` 통일, 상품명 한국어 표기.
- `/Users/gimgeonjun/products/badeuldon/app/views/admin/orders/show.html.erb`
  - `결제일` 행 추가, 한국어 상태 라벨(상세·환불 불가 문구), 금액·환불 금액 `"4,000원"` 통일, 메타데이터 `<details><summary>포트원 응답 보기</summary>` 기본 접힘(카드 BIN·승인번호 등 원문 보존), 사용 패스 차단 사전 안내·확인창 `@refund_confirm_message` 적용.
- `/Users/gimgeonjun/products/badeuldon/app/views/pages/refund.html.erb`
  - 예외적 환불 절에 카드사 환불 소요 기간 안내 문구 추가(기존 공고·시행일 날짜 표기 무변경).

### 테스트 코드 (7파일)
- `/Users/gimgeonjun/products/badeuldon/test/models/subscription_test.rb`
- `/Users/gimgeonjun/products/badeuldon/test/services/subscriptions/upgrade_service_test.rb`
- `/Users/gimgeonjun/products/badeuldon/test/jobs/subscription_renewal_job_test.rb`
- `/Users/gimgeonjun/products/badeuldon/test/services/orders/purchase_service_test.rb`
- `/Users/gimgeonjun/products/badeuldon/test/services/orders/refund_service_test.rb`
- `/Users/gimgeonjun/products/badeuldon/test/controllers/admin/orders_controller_test.rb`
- `/Users/gimgeonjun/products/badeuldon/test/controllers/pages_policy_test.rb`

---

## 2. 구독 선불 주기·차감 상태 전이 표 (Q34)

| 진입 상태 | 이벤트 | 과금(PG 차감) | 전이 후 상태·주기 | 비고 |
|---|---|---|---|---|
| `free / active` 또는 `free / expired` | `register_card` (성공) | 즉시 첫 차감 1회 (쿠폰 소비) | `plus / active`, `[now, now+1개월]` | 주문 `paid` + `pg_billing_key` 저장 |
| `free / active` 또는 `free / expired` | `register_card` (명확 실패) | 1회 시도 후 실패 | `free` 유지(`pg_billing_key: nil`, 주기 없음) | 주문 `failed`, 재시도 가능 |
| `free / active` 또는 `free / expired` | `register_card` (모호 실패) | 1회 시도 후 TIMEOUT | `free` 유지(`order.pg_billing_key` 보존) | 주문 `pending(ambiguous)` → 웹훅 `settle_renewal` 회복 |
| `plus / trialing` (`trial_ends_at > now`) | `register_card` | 0회 (차감 없음) | `plus / active`, `start = end = trial_ends_at` | 쿠폰 예약 유지(체험 종료 첫 차감 시 소비) |
| `plus / trialing` 또는 체험 중 `active` | `cancel` | 0회 | `plus / cancelled`, `end = trial_ends_at` | 체험 종료 시 갱신/만료 잡에서 `expire!` |
| `plus / cancelled` (`end > now`) | `register_card` | 0회 (이중 과금 방지) | `plus / active`, 기존 `end` 유지 | 무료 1개월 추가 없음, 기존 `end`에 갱신 차감 |
| 체험 종료 도달 (`active` `end <= now` 또는 `trialing`+키 `trial_ends_at <= now`) | `SubscriptionRenewalJob` (`renew` 성공) | 첫 차감 1회 (쿠폰 소비) | `plus / active`, `[trial_ends_at, +1개월]` | 이후 매 주기 시작마다 차감 |
| 체험 종료 도달 | `SubscriptionRenewalJob` (`renew` 실패) | 1회 시도 후 실패 | `plus / active`, `end = trial_ends_at`, dunning stage 1(D+1) | D+1·3·7 소진 시 `cancelled` → 다음 스윕 `expire!` |
| `plus / cancelled` (`end <= now`) | `SubscriptionRenewalJob` (`renew`) | 0회 | `free / expired` (빌링키·주기 폐기) | `used_trial` 유지 |
| `plus / active` + `pg_billing_key` | `register_card` 재호출 | 0회 (API 미호출) | 무변경 (`UpgradeError`) | PLAN-5 C-1 주기 무료 연장 우회 차단 유지 |

---

## 3. 검증 결과

- `bin/rubocop` (T8 변경 Ruby 파일 13개): **13 files inspected, no offenses detected**
- `bin/rails test` (T8 소유 테스트 11파일, 포트원은 전부 `FakePortOneClient` / `with_portone_client` stub):
  - **169 runs, 1389 assertions, 0 failures, 0 errors, 0 skips**
  - 대상: `subscription_test`, `upgrade_service_test`, `upgrade_service_coupon_test`, `dunning_retry_test`, `subscription_renewal_job_test`, `refund_service_test`, `purchase_service_test`, `purchase_service_concurrency_test`, `fulfill_tax_invoice_service_test`, `admin/orders_controller_test`, `pages_policy_test`.
- 3-S 통합 참고:
  - `App::SubscriptionsControllerTest`는 T9 영역이라 실행하지 않았으나 코드 읽기 확인상 `FakePortOneClient` 기본 응답으로 `charge_billing_key`가 통과한다. 3-S 전체 `bin/ci`에서 최종 확인한다.
  - `app/helpers/admin/orders_helper.rb`는 화이트리스트 밖이라 미수정했으며, 관리자 주문 뷰는 컨트롤러에서 준비한 `@refund_effect_summary`·`@refund_confirm_message`·`helper_method`를 사용한다.

---

## 4. 운영 배포 뒤 실측할 것

1. **체험 없이 카드 등록 → 즉시 첫 차감 1회(실결제)**: `POST /payments/{id}/billing-key` 실응답 형태·주문 `paid` 확정·주기 `[now, now+1개월]`·쿠폰 예약 회원일 때 할인가 차감 및 `used_count` 1 증가 확인.
2. **체험 중 카드 등록 → 체험 종료 시점 `SubscriptionRenewalJob` 첫 차감**: 체험 중 `current_period_end == trial_ends_at` 및 해지 시 체험 종료일 `expire!` 확인, 미해지 계정의 체험 종료 다음 날 06:05 KST 첫 차감·주기 연장 확인.
3. **수금 패스 신규 결제 후 `payment_passes.order_id` 연결 및 환불 차단/실행**:
   - 신규 수금 패스 결제 시 `payment_passes.order_id`가 주문 ID로 저장되는지 확인.
   - 1건 사용 후 관리자 콘솔 환불 실행 시 PG 취소 요청 없이 422 차단 + `order_refund_blocked` 감사(CF IP 포함) 확인.
   - 미사용 수금 패스 전액 환불 시 포트원 취소 재조회 응답(`amount.paid`·`CANCELLED`)·해당 주문 패스 10건 차감·실행 결과 notice 소요 기간 안내 표시 확인.
