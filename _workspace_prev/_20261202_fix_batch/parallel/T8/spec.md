# T8 — 구독 선불·환불 정책·주문 화면 (절약 Developer 지시서) ⚠ 결제 도메인

배치: 런칭 테스트 결함 일괄 수정(병렬·절약). 계획 `_workspace/01_plan.md`, 결정 기록 `PRD.md` **Q34·Q35**(필독 — 원문 그대로 구현). 관련 Rule: PLAN-5(결제·갱신·dunning)·PLAN-9(환불 실행)·PLAN-4(수금 패스)·ADMIN-4·ADMIN-11.
목적: ① 유료 주기를 **선불**로 바꾸고 체험 중 해지가 체험 종료일에 끝나게 ② 사용한 수금 패스의 환불을 PG 취소 전에 차단 ③ 환불 소요 기간 안내 ④ 관리자 주문 화면 정비.

## 소유권 화이트리스트(이것만 수정)
`app/models/subscription.rb`, `app/models/payment_pass.rb`(order 연관은 T0이 이미 추가 — 확인만), `app/services/subscriptions/upgrade_service.rb`, `app/jobs/subscription_renewal_job.rb`(대상 쿼리), `app/services/orders/refund_service.rb`·`fulfill_pass_service.rb`, `app/controllers/admin/orders_controller.rb`, `app/views/admin/orders/*`, `app/views/pages/*`(환불 정책 페이지), `test/controllers/pages_policy_test.rb`(문구 단언), `test/models/subscription_test.rb`, `test/services/subscriptions/*`, `test/services/orders/*`, `test/controllers/admin/orders*`·`order_refund*`, `test/jobs/subscription_renewal*`.
**건드리면 안 되는 것**: `app/controllers/app/subscriptions_controller.rb`·`app/views/app/billings/*`·`portone_billing_controller.js`(T9), 관리자 뷰의 orders 밖(T7), routes/db/문서.

## 현황(읽고 시작할 파일)
- `Subscription#activate!(billing_key:, period:)`: `base = [now, trial_ends_at, current_period_end].compact.max` → 주기 = base ~ base+period → **체험 중 등록이면 "체험 종료~+1개월"의 결제 없는 주기**가 생기고, `cancel!`은 상태만 바꿔 그 주기 끝(01-15)까지 Plus 유지(§7 53 — 매출 누수).
- `SubscriptionRenewalJob#due_subscriptions`: `status in [active, cancelled]` & `current_period_end < now` → `UpgradeService(action: :renew)`(활성 → 차감·연장 / 해지 → `expire`).
- `UpgradeService` actions: start_trial / register_card / cancel / expire / renew / retry_charge / settle_renewal / charge_and_extend!.
- `Orders::RefundService`: 사전 가드 → 시도 감사 → PG 취소 → 재조회 확정 → 주문 cancelled + 상품 되돌리기(Plus 즉시 Free / 수금 패스 잔여 차감 10건). 패스는 **주문과 연결이 없어** 쓴 패스도 전액 환불됨(§7 60).
- 관리자 주문 목록·상태: 상태 "Paid" 영문, 결제일 미표시, 메타데이터 원문 노출(§7 55).

## 변경 항목
### 1. 선불 주기 (Q34 — §7 53)
- `activate!`: **체험 중**(`trialing?`이고 `trial_ends_at` 미래)이면 `current_period_start = current_period_end = trial_ends_at`(아직 결제한 기간 없음 — 갱신 잡이 체험 종료 시점에 첫 차감), **체험 없이** 카드 등록하면(체험 없음·만료) `register_card`에서 **즉시 첫 차감**(아래) 후 주기 = now ~ now+1개월.
- `register_card`(UpgradeService): 빌링키 검증·저장 뒤 — 체험 중이면 위대로 활성만, 체험 없으면 바로 `charge_and_extend!` 계열로 **첫 차감**(주문 paid 기록·쿠폰 소비·주기 시작=now). 첫 차감 실패면 주문 failed 기록 + 구독은 활성하지 않은 상태로 두고(Plus 아님) `UpgradeError`("카드 등록은 됐지만 결제에 실패했습니다. 다시 시도해 주세요.") — 재등록 가드(이미 등록된 활성 구독 재호출 거부)는 그대로 두되 이 상태는 재시도할 수 있어야 한다.
- `SubscriptionRenewalJob#due_subscriptions`: `trialing`이면서 `pg_billing_key` 있고 `trial_ends_at <= now`인 구독도 대상 → `renew`에서 첫 차감(성공 시 active·주기 [trial_end, +1개월], 실패 시 기존 dunning 진입 — dunning 3회 소진 시 `expire`로 체험 종료일에 Free). `renewal_due?`도 이 대상을 포함.
- `cancel!`: 체험 중(결제한 기간 없음)에 해지하면 `current_period_end = trial_ends_at`(기존 주기 말까지 규칙은 결제한 주기에만). 갱신 잡은 해지 구독이 `current_period_end < now`면 `expire` — 동일.
- 첫결제 20% 쿠폰(`consume_first_charge_coupon!`)은 첫 차감에서 소비(체험 종료 시점 첫 차감이든 즉시 첫 차감이든).

### 2. 사용한 패스 환불 차단 (Q35 — §7 60)
- `FulfillPassService`: 발급하는 패스에 `order_id`를 넣는다(T0 컬럼).
- `RefundService` 사전 가드에 추가: 수금 패스 주문이면 그 주문의 패스(`PaymentPass.where(order_id: order.id)`, 없으면 회원 패스 중 만료 임박순 — 레거시)가 **1건이라도 사용**(`remaining_uses < total_uses`)했으면 PG 취소 요청 **전에** 차단 — `UpgradeError`류 전용 예외(예: `PassInUse`), 감사 `order_refund_blocked`(사유·잔여 건수), 관리자 화면에 "이미 사용한 수금 패스가 있어 환불할 수 없습니다(잔여 N건)". 관리자 확인창 문구에 잔여 건수를 보여 준다(뷰: `app/views/admin/orders/*`).

### 3. 환불 소요 기간 안내 (§7 61)
- 관리자 환불 확인창(`data-turbo-confirm` 문구)·실행 결과 notice에 "결제일 다음 날 이후의 환불은 카드사를 거쳐 반영되어 체크카드는 2~5 영업일, 신용카드는 2~3 영업일이 걸릴 수 있습니다." 공개 환불 정책 페이지(`app/views/pages/*`)에도 같은 문구. `test/controllers/pages_policy_test.rb`의 단언 갱신(날짜 단언이 있으면 바꾸지 말고 문구만).

### 4. 관리자 주문 화면 (§7 55)
- 상태를 한국어 라벨(대기·결제 완료·취소·환불·실패 — 목록 필터의 표기와 일치)로, 목록·상세에 **결제일** 열/행 추가, 상세의 메타데이터는 `<details><summary>포트원 응답 보기</summary>`로 접고 카드 BIN·승인번호는 그대로 두되 기본 숨김. 금액은 "5,000원" 표기(공백·쉼표 통일).

## 테스트(실행: 해당 파일만 — 포트원은 `with_portone_client` stub, 실호출 절대 금지)
- 체험 중 카드 등록 → 주기 끝 = 체험 종료일·차감 0회 / 해지 → 갱신 잡에 expire / 체험 종료 시점 갱신 잡 → 첫 차감 1회·주기 1개월 / 첫 차감 실패 → dunning 예약·3회 후 expire.
- 체험 없이 카드 등록 → 즉시 첫 차감 1회(쿠폰 소비) / 실패 시 활성 안 됨·재시도 가능.
- 환불: 미사용 패스는 기존대로 전액 환불·10건 차감 / 1건 사용 패스는 PG 취소 호출 **없이** 차단 + 감사 `order_refund_blocked` / 레거시(연결 없음) 판정.
- 관리자 주문 라벨·결제일·메타데이터 details, 확인창 문구, 정책 페이지 문구.

## 검증·산출물
- `bin/rubocop`(변경 파일) 0 에러, `bin/rails test <소유 테스트 파일들>`.
- `_workspace/parallel/T8/03_implementation.md`: 변경 파일·항목별 요약·주기/차감 상태 전이 표·테스트 결과·운영 배포 뒤 실측해야 할 것(첫 실결제·갱신·환불).

## 공통 제약
- git 명령으로 워크트리 파일을 쓰거나 되돌리지 않는다(`git show HEAD:`·`git checkout`·`git restore`·`git stash` 금지). 수정은 Edit/Write 도구만.
- 화이트리스트 밖 수정 금지. 전체 테스트·서버 부트 금지. 픽스처 수정 금지·고정 미래 날짜 금지.
- 돈 경로 불변식 유지: `with_lock` 트랜잭션·멱등키·PG 재조회로만 확정·감사 로그. 들여쓰기 2칸·RuboCop 0 에러. 커밋·푸시 금지.
