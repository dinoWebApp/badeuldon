# 05_review.md — T8 구독 선불·환불 정책·주문 화면 (결제 도메인 최중점)

- **status: APPROVED** (BLOCKER 0 · CRITICAL 0 · WARNING 2 — 모두 관찰·경계 사항, 수정 강제 없음)
- 리뷰어: badeuldon-reviewer-lite (절약 모드) · 읽기 전용 검증 · 파일 수정 없음
- 검증 방법: PRD Q34·Q35 원문·지시서·구현 보고 대조 + 전체 소스 코드 라인 단위 검증 + 소유 테스트 재실행

## 1. Q34 정합 검증 (선불 주기) — 전 항목 통과

| 요구(Q34 원문/지시서) | 구현 근거 | 판정 |
|---|---|---|
| 체험 중 카드 등록 → 주기 끝 = 체험 종료일·차감 0회 | `Subscription#activate!` `in_active_trial?` 분기 — `current_period_start = current_period_end = trial_ends_at`, 차감 없음 | ✅ |
| 체험 중 해지 → `current_period_end = trial_ends_at` | `Subscription#cancel!` — `trial_ends_at.present? && (trialing? \|\| trial_ends_at > now)`일 때만 고정. 결제한 주기(trial 종료 뒤)는 덮지 않음을 시간 축으로 대조 확인(첫 차감 성공 뒤 주기는 항상 trial_end+1개월이라 trial_end가 미래인 동안 주기 == trial_end — 덮어쓰기 손실 없음) | ✅ |
| 갱신 잡이 trialing+빌링키+기간 지난 구독의 첫 차감 | `SubscriptionRenewalJob#due_subscriptions` `trialing_with_card` 스코프 + `UpgradeService#renewal_due?` 2번째 조건. 성공 시 `[trial_ends_at, +1개월]`, `extend_period!` 베이스 정합 | ✅ |
| 체험 없이 등록 → 즉시 첫 차감(쿠폰 소비·주기 now~+1개월) | `register_card` → `charge_initial_and_activate!` — 주문 paid·`consume_first_charge_coupon!`·`activate!`(else 분기 now~+1개월) 한 트랜잭션 | ✅ |
| 첫 차감 명확 실패 → Plus 비활성 유지·재시도 가능 | `record_initial_charge_failure!` — 주문 failed + `expire! if plus?`(free는 무변경), `guard_card_registration!`는 `plus? && key && (active?\|\|trialing?)`만 차단하므로 재시도 통과. 실패 주문은 pending이 아니라 `failed`라 `prepare_renewal_order!` 재사용 안 함(새 결제 ID) | ✅ |
| 모호 실패 → pending 회복(webhook settle) 기존과 동일 | 주문 pending + `pg_billing_key` 주문행 보존 → `Webhooks::PortoneController#settle_paid` → `settle_renewal`(plus_monthly 분기) — 기존 경로 그대로. 쿠폰 소비·`subscription.pg_billing_key` 복원·`extend_period!` 수렴 포함 | ✅ |
| dunning 3회 소진 → 체험 종료일에 Free | `advance_dunning!` trial_attrs(status: active·주기 trial_end 고정) → D+1·3·7 → `cancel!`(주기 보존) → 다음 스윕 `expire!` | ✅ |
| 재등록 가드(PLAN-5 C-1) 유지 | `plus? && pg_billing_key && (active?\|\|trialing?)` 재호출 차단 — API 호출 전 차단 유지 | ✅ |

**잡 상호작용 검증(중요)**: `SubscriptionTrialExpiryJob`(매일 06:00)이 갱신 잡(06:05)보다 먼저 돌지만 대상 쿼리가 `pg_billing_key: nil` 한정이라 빌링키 보유 trialing 구독을 선(先)강등하지 않는다 — 첫 차감 경합 없음. `SubscriptionTrialExpiryJob`은 T8 변경 없음(git diff 0) — 기존 쿼리가 Q34와 우연히 아닌 구조적으로 정합. 첫 차감 실패 뒤(active 전환·주기 trial_end)에도 TrialExpiryJob은 status active라 개입하지 않고 DunningRetryJob이 인수인계한다.

**멱등성**: 첫 차감 성공 후 재스윕은 active+미래 주기라 비대상. 모호 실패 재시도는 같은 pending 주문(같은 paymentId) 재사용 → 포트원 중복 거부 → ambiguous 흡수(기존 설계와 동일).

## 2. Q35 정합 검증 (환불 차단) — 전 항목 통과

| 요구 | 구현 근거 | 판정 |
|---|---|---|
| PG 취소 요청 **전에** 차단 | `RefundService#call` — `precheck_error` 직후 `verify_pass_unused!`가 `record_attempt_audit!`(PG 직전 감사)·`confirm_cancellation!`(PG 취소)보다 선행. 테스트가 `raise_on: { cancel_payment: ... }` + `assert_empty fake.calls`로 "PG 호출 0건"을 증명 | ✅ |
| 차단 감사 사유·잔여·IP | `order_refund_blocked` — detail `"#{@reason} — 수금 패스 사용 이력 차단(잔여 X/Y건)"` + `ip: @ip`(컨트롤러가 `ClientIp.of(request)` 전달 — ADMIN-2·Q32 정합). 감사 기록 실패 시에도 차단은 유지(돈이 안 움직이는 경로라 허용) | ✅ |
| 패스 연결(order_id) 신규 저장 | `FulfillPassService#issue_pass!` — `order: @order`. 테스트 `assert_equal @order.id, pass.order_id` | ✅ |
| 레거시 판정 오탐 | `target_pass_for` — 연결 패스 우선, 없으면 미연결 패스 만료 임박순(지시서 그대로). 연결 패스가 있으면 회원의 다른 패스를 보지 않으므로 신규 결제 오탐 없음. 차감도 연결 패스 한정(`revoke_linked_passes!`) — 타 주문 패스 보호 테스트 존재("다른 주문의 사용 중 패스는 건드리지 않는다") | ✅ |
| 확인창 잔여 건수·소요 기간 | `@refund_confirm_message`에 `잔여 X/Y건`·`REFUND_SETTLEMENT_NOTICE` 포함 — 컨트롤러 테스트가 `data-turbo-confirm` 속성값 단언. 성공 notice·공개 환불 정책 페이지 동일 문구(단일 출처 상수) | ✅ |
| 차단 사전 안내 | 상세 화면이 서비스와 동일 판정(`target_pass_for` + remaining < total)으로 주황 안내 표시 — 서비스 차단과 뷰 안내가 같은 단일 출처 참조 | ✅ |

## 3. 기존 불변식·PLAN-5 — 훼손 없음

- `with_lock` 트랜잭션·pending 주문 선기록 멱등(SEC-5)·PG **재조회로만** 확정(`ensure_full_cancellation` — id 일치·amount.paid·CANCELLED/취소 합계)·dunning 3회 소진 cancelled→스윕 expire·환불 실패 감사(`order_refund_failed`) — 전부 기존 그대로.
- 채널 키 단일 출처: `portone_channel_key_billing` = `@channel_key \|\| PortOne::ChannelKey.billing` — `credentials.dig` 직접 우회 없음. 빌링키 저장 전 `PortOne::BillingKeyVerifier` fail-closed 검증 유지.
- `config.x.portone_live_channel == true` 판정은 `PortOne::ChannelKey.live_channel?` 경유 — 우회 없음.
- 웹훅 R2-1(검증 실패 주문의 paid 역전 차단) 영향 없음 — settle_renewal은 pending 주문만, FulfillPassService는 pending 재판정 유지.

## 4. 보안·아키텍처·뷰 — 통과

- 메타데이터 `<details>`(open 속성 없음 = 기본 접힘) + `<%= %>` 이스케이프 + `JSON.pretty_generate` — 테스트가 `details:not([open])`으로 기본 숨김 단언. `format_won`은 `number_with_delimiter`(이스케이프 유지). `data-turbo-confirm` 문구는 속성값 자동 이스케이프 대상. 시크릿·키 값 노출 없음(빌링키 검증 실패 로그도 라벨만 — 기존 유지).
- 컨트롤러 액션 ≤ 10줄(`index` 7·`refund` 본문 5+rescue 2), `helper_method`로 뷰에 문자열 공급(뷰→모델 클래스 호출·쿼리 없음 — `@refund_target_pass` 속성 읽기는 허용 범위), 감사는 `AuditLogs::RecordService` 경유, 잡 인자 스칼라(`subscription_id`)·`discard_on` 유지.
- 화이트리스트 준수: T8 소유 16파일만. `subscription_trial_expiry_job`·`payment_pass.rb`(T0 소유 +1줄 belongs_to)·`app/subscriptions_controller.rb`(T9 소유 — Q40) 등 타 태스크 파일 미수정(git diff로 T8 귀속 분만 대조).
- RuboCop(T8 Ruby 6파일 재실행): no offenses.

## 5. 테스트 재실행 (검증자 직접 실행)

- `bin/rails test` 소유 11파일: **169 runs, 1389 assertions, 0 failures, 0 errors, 0 skips** — 구현 보고 수치와 정확히 일치. 전부 `FakePortOneClient` 주입 또는 `with_portone_client` — 실호출 0(차단 테스트는 `raise_on: cancel_payment`으로 호출 자체를 금지).
- 주의(환경): 병렬 배치의 다른 태스크(T7)가 같은 SQLite 테스트 DB에서 동시 실행 중일 때는 `SQLite3::BusyException`으로 대량 오류가 난다(리뷰 중 2회 재현) — 코드 결함이 아니라 경합이므로 배치 통합 시 전체 테스트는 직렬로 돌려야 한다(3-S 담당 참고).
- 지시서 테스트 목록 8종 전부 커버 확인(체험 중 등록·해지·첫 차감 성공/실패→dunning→expire·즉시 차감+쿠폰 7,920원·재시도·환불 3분기·관리자 UI·정책 문구). 정책 페이지 테스트는 문구만 추가하고 기존 날짜 단언(2026-11-20) 유지 — 지시서 준수.

## 6. 이슈 목록

### BLOCKER — 없음

### CRITICAL — 없음

### WARNING

- **W-1 (경계 관찰·수정 강제 없음)** `settle_renewal` 웹훅 회복의 주기 기준일 — `app/services/subscriptions/upgrade_service.rb:367`(`extend_period!` — `base = current_period_end \|\| trial_ends_at \|\| now`). 신규 "즉시 첫 차감"이 모호 실패 뒤 웹훅으로 회복될 때 base가 과거 `current_period_end`라 회복 시점 기준 1개월이 아니라 "구주기 끝+1개월"이 된다. 해지 구독은 일간 스윕이 하루 안에 expire!하므로 실제 도달 가능한 최대 어긋남은 **1일 미만의 서비스 절단**(과과금 아님·매출 누수 아님)이고, 이 경로는 지시서가 "기존과 동일"로 고정한 기존 로직이라 T8 결함이 아니다. 근거: Q34 원문("주기 시작마다 차감")과 직접 성공 경로(`activate!` else 분기 now~+1개월)와의 미세 비대칭. 권고: 후속 배치에서 settle_renewal이 첫 차감 주문(이전 paid plus 주문 부재)을 판별해 주기 시작을 회복 시점으로 두는 정합화 검토. Tester: 회귀 대상 아님 — 운영 첫 모호 실패 실측 시 주기 시작일만 확인.
- **W-2 (레거시 다중 패스 판정의 본질적 한계·스펙 준수)** `RefundService.target_pass_for`(`app/services/orders/refund_service.rb:54`) — order_id 없는 레거시 주문은 회원 미연결 패스 중 **만료 임박순 첫 행만** 검사한다. 미연결 패스가 2개 이상이면 (a) 첫 행이 사용됐는데 실제 해당 주문 패스는 미사용일 수 있어 보수적 차단(안내문에 잔여 표시 — 관리자 판단 가능), (b) 첫 행이 미사용인데 다른 패스가 사용됐으면 차단 누락 후 차감은 usable 패스에서 10건 — 레거시 데이터로는 어느 쪽도 판별 불가. 지시서가 명시한 판정식 그대로라 정합이며, 운영 영향은 0(레거시 환불 0건·2026-12-01 실측 패스 1건이 유일한 미연결 행). 권고: 레거시 주문 환불 시 관리자가 회원 패스 사용 이력을 함께 보도록 안내 문구 1줄 검토(후속), 첫 실환불 실측 항목에 추가.

## 7. Rule ID 준수 매핑

| Rule | 판정 | 비고 |
|---|---|---|
| Q34 / PLAN-5 | ✅ | §2 표 전 행 코드·테스트 대조 완료 — 매출 누수 경로(체험 중 등록→해지 무료 1개월) 봉쇄 확인 |
| Q35 / PLAN-9 | ✅ | PG 선(先)차단·감사·연결·레거시·안내 5요소 전부 |
| PLAN-4 | ✅ | 발급 시 order_id 연결, 기존 수량·유효기간 불변 |
| ADMIN-4 | ✅ | 한국어 라벨(필터 표기 일치)·결제일·원화 표기 |
| ADMIN-11 | ✅ | owner 전용·422 수렴·확인창 문구·감사 |
| ADMIN-2 | ✅ | 차단 감사에 ClientIp 전달 |
| SEC-5 / P4 | ✅ | 멱등·선기록 재사용·발신/기록 원칙 훼손 없음 |
| §4.2/§4.3 | ✅ | 의존 방향·진입점 규약 위반 없음 |

## 8. Tester 중점 제안

1. **운영 실측(배포 뒤)** — ① 체험 중 카드 등록 계정의 `current_period_end == trial_ends_at`·해지 시 체험 종료 다음 날 06:05 스윕에서 `expired` 전환 ② 체험 없이 등록한 계정의 즉시 차감 1회·쿠폰 예약자는 7,920원 실차감 ③ 신규 패스 결제의 `payment_passes.order_id` 저장 ④ 2026-12-01 실측 미연결 패스 주문의 환불 시 레거시 경로(W-2) 동작.
2. **동시성** — 체험 종료일에 갱신 잡 재실행 2회 → 차감 1회(pending 주문 재사용·주기 미래화). 병렬 테스트 실행 시 SQLite BUSY는 환경 경합이므로 전체 테스트는 직렬 실행.
3. **경계** — 체험 종료 당일에 등록→해지 반복(재등록이 grace 분기로 빨려 들어가 0회 차감 유지되는지), 명확 실패 뒤 재등록 성공 시 `used_trial` 유지·새 주문 생성 확인.
