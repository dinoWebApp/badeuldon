# T7 리뷰 — §7 85 콜백 멱등 합류 (2026-12-07, 읽기 전용 정적 리뷰)

**판정: APPROVED**

- `Rule ID 정합성(PLAN-5)`: "주문이 paid가 되는 길은 검증을 거친 확정 경로뿐이다"(PRD PLAN-5, 2026-11-25 재리뷰 2회차)에 정합 — `paid`는 `PaymentVerifier` 검증을 통과한 `FulfillPassService` 단일 확정점이 만든 상태이므로, 이미 `paid`인 주문의 콜백을 "이미 처리된 결제입니다" 실패(SEC-5 멱등 원칙과 반대 UX)가 아닌 정상 완료로 합류시키는 것이 옳다. 웹훅 먼저 확정 실측(13:10:56.22 → 콜백 .59)의 결함을 정확히 해소.
- `엣지케이스·에러 처리`: 입구 가드(`orders_controller.rb:28`) → 웹훅 경합 → `PurchaseService`의 with_lock 하 `unless @order.pending?` PurchaseError → `rescue` 절 가드(`:44`)가 완료로 합류 — 경합 창을 닫는다. `current_user_order`(`:98-100`)는 메모이즈 없이 매 호출 `Current.user.orders.find_by!`로 소유권 격리·호출 시점 DB 상태를 보장하며, rescue 절에서의 `RecordNotFound`는 기존대로 404로 전파(지시서 유지 항목 준수).
- `기존 타입·호출부 영향`: 취소 코드(`PAY_PROCESS_CANCELED`·`FAILURE_TYPE_PG`+취소)·실패 코드·정상 확정 분기 미변경. `PendingApprovalError`→PurchaseError(주문 pending 유지 — 웹훅 회복 대기)와 검증 실패(`mark_verification_failed!`→failed)·명확한 거부(`record_failure!`→failed)는 `paid?`가 아니므로 완료로 둔갑하지 않고 기존 failed 리다이렉트 유지. 환불 주문은 `RefundService#apply_refund!`가 `status: :cancelled`까지 설정(PLAN-9 확정 절차)하므로 `paid?` false — 완료 안내 오노출 경로 없음. 수정 파일은 화이트리스트 1개뿐(git status 확인), `PurchaseService`·웹훅 미변경(지시서 준수).
- `Tester 중점 제안`: ① paid 주문 콜백 → 303+완료 notice(failed alert 부재) 회귀 테스트 ② `PurchaseService#call`이 PurchaseError를 던지도록 stub하고 주문을 paid로 바꿔 rescue 절 합류 검증 ③ pending 유지 실패(recovery_message)는 여전히 failed 리다이렉트인지 ④ 취소·실패 코드 콜백·타인 paymentId 404 기존 분기.

## 체크리스트 5줄
1. ① 소유권·상태 판정: 통과 — 가드 판정은 모두 `Current.user.orders.find_by!` 스코프 내에서만 일어나고 타인·미존재 paymentId는 404 유지. `paid?`는 status enum(`Order` `enum :status { pending:0, paid:1, failed:2, cancelled:3 }`)의 paid뿐 — failed(검증 실패·거부)·cancelled(취소·환불) 주문의 완료 안내 오노출 경로 없음. 환불(`refunded_at`)은 항상 `status: cancelled`와 함께 기록됨(`RefundService#apply_refund!` 306-311행, 웹훅 `Transaction.Cancelled`도 cancelled).
2. ② 경합 처리: 통과 — 입구 가드 뒤 웹훅 확정 시 PurchaseError가 rescue 절 가드에서 완료로 합류. `current_user_order` 비메모이즈라 rescue 시점의 최신 DB 상태를 읽고, rescue 절 내 `RecordNotFound`는 404로 전파(기존 동작).
3. ③ 기존 분기 보존: 통과 — 취소·실패·정상 확정 분기 그대로. pending 유지 실패(모호 실패 재조회 실패·ALREADY_PAID 회복 불가 — `keep_pending_for_webhook_recovery!`)는 주문이 `paid`가 아니어도 되므로 rescue 가드에 흡수되지 않고 기존 failed+회복 안내로 간다.
4. ④ 이중 발급 없음: 통과 — 웹훅 `settle_paid`와 콜백 정상 경로가 같은 `Orders::FulfillPassService`(with_lock + `next unless reload.pending?`) 단일 확정점을 쓰고, 콜백은 paid 입구 가드에서 `PurchaseService` 호출 전에 반환. 역경합(콜백이 먼저 잠금) 시 웹훅 `apply_status`는 `order.status == status` no-op — 모든 인터리빙에서 발급 1회.
5. ⑤ 규약: 통과 — 컨트롤러 얇게(가드+303 리다이렉트), 경로 헬퍼·`see_other`·2칸 인덴트, 주석은 실제 구현(웹훅 재조회 확정·`FulfillPassService` 검증)과 일치. 스타일 지적 없음, 더 단순한 구조 제안도 없음(가드+private 헬퍼가 최소 변경).

## 비고(지표 아님)
- `redirect_paid_order`가 `current_user_order`를 다시 조회해 rescue 경로에서 쿼리 2회 — 상태 재확인이라는 의도적 설계(지시서 명시)로 비용도 미미해 지대 아님.
- 입구 가드가 `payment_cancelled?`보다 앞섬: paid 주문의 콜백에 취소 코드가 오는 조합은(서버 검증된 paid vs 브라우저 코드) 결제 성공 시 발생하지 않으며, 주석에 "응답 코드와 무관하게"로 의도 명시 — 정상.

검증 실행 없음(지시 제약 — Developer 기록 기준: rubocop 0 offenses, 지정 3개 테스트 44 runs 0 failures).
