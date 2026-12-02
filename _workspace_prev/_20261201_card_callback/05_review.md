# 05_review.md — 코드 리뷰 (Phase 5, 1차)

- 리뷰어: badeuldon-reviewer-lite (위임 실측 GLM-5.3-Flash/high 일치 — 00_delegation_log.md #2)
- 일시: 2026-12-01 16:1x · 방식: 읽기 전용 정적 리뷰 + 지정 테스트 실행 (파일 수정 없음 — 오케스트레이터가 전문을 기록)
- 대상: `app/controllers/app/subscriptions_controller.rb`, `app/services/subscriptions/upgrade_service.rb`, `app/services/port_one/billing_key_verifier.rb`(신설), `app/services/port_one/client_service.rb`, `app/javascript/controllers/portone_billing_controller.js`, `app/views/app/billings/show.html.erb`, 테스트 7파일

## status: CHANGES_REQUESTED

**요약**: SDK 기본 응답 billingKey 수용과 저장 전 포트원 재조회 검증(BillingKeyVerifier 6조건)은 01_plan §2 실측 사실과 PLAN-5 신규 문단에 정확히 정합하고, fail-closed 구조·예외 변환·키/토큰 비노출·아키텍처(의존 방향·10줄·importmap)·대역의 비관대함까지 모두 기준을 충족한다. 토큰 우선 재확정(NEEDS_CONFIRMATION 동시 전달)도 올바르다. 다만 이번 변경이 만든 billingKey 경로는 "이미 활성화된 Plus 구독이 자기 빌링키로 콜백을 재호출하면 activate!가 주기를 무료로 +1개월씩 누적 연장"하는 우회 경로를 연다(토큰 경로에도 이론상 있었으나 UI·토큰 1회성으로 사실상 막혀 있었다 — 이번부터는 브라우저 이력의 키로 GET 한 줄이면 된다). 저장 전 검증 자체는 완벽하므로 register_card에 '이미 등록된 구독' 가드 한 줄만 보강하면 APPROVED 수준이다.

## 이슈

- **[CRITICAL] C-1** `app/services/subscriptions/upgrade_service.rb:57-66` — register_card에 재등록 가드가 없다. 활성 Plus(pg_billing_key 보유) 구독이 `GET /app/subscription/card_callback?billingKey=<자기 키>`를 반복 호출하면 검증은 통과(자기 고객·채널·환경·미삭제)하고 `activate!`(subscription.rb:94-98)가 current_period_end를 매 호출마다 +1개월 연장한다 — **차감 없이 Plus를 무기한 유지 가능(9,900원/월 회피)**. 토큰 경로에도 같은 공백이 있었으나 토큰은 위젯 재상호작용이 필요해 실질 차단돼 있었고, 이번 billingKey 경로는 리디렉트 URL(브라우저 이력)에 남은 키로 즉시 재사용이 가능해졌다. 뷰는 pg_billing_key.blank?일 때만 등록 섹션을 보이므로(billings/show.html.erb:98) 서비스 가드가 의도된 조건이다. / 권고: register_card 선두에 "subscription.plus? && subscription.active? && subscription.pg_billing_key.present? → UpgradeError('이미 등록된 카드가 있습니다')" 가드 추가(체험 중·Free·만료는 키가 없어 통과 — PLAN-9 환불 후 재등록 흐름 유지). 테스트: 활성 Plus+기존 키 상태에서 콜백 재호출 → 303 alert·주기 불변.
- **[WARNING] W-1** `app/controllers/app/subscriptions_controller.rb:71-77` — card_callback_alert이 쿼리 `params[:message]`를 길이·내용 제한 없이 안내에 넣는다. `<%= %>` 이스케이프로 XSS는 없고 로그인 사용자 본인 화면에만 렌더되지만, 공격자 링크로 피해자의 요금제 화면에 임의 문장을 안내문으로 표시할 수 있다(피싱성 텍스트 주입). / 권고: message를 100자 내외로 절단하거나 고정 문구로 통일하고 원문은 로그로만. PC 취소 문구 "…(사용자가 빌링키 발급을 취소하였습니다)" 자체의 톤은 적절하다.
- **[WARNING] W-2** `app/javascript/controllers/portone_billing_controller.js:63-69` — 토큰 없는 `billingKey=NEEDS_CONFIRMATION`(및 SDK 조립 코드상 실패 리디렉트에 `billingKey=undefined` 문자열이 실릴 가능성 — `searchParams.set("billingKey", f.billingKey)`에서 f.billingKey가 undefined면 "undefined")이 서버로 가면 `GET /billing-keys/…` 404 → "카드 등록에 실패했습니다 (포트원 404 메시지)"로 안내된다. 저장은 없어 안전하지만 취소·이상 상태를 "실패"로 표현하는 품질 저하다. / 권고: JS 폴백에서 `billingKey === "NEEDS_CONFIRMATION"`(및 "undefined")은 서버로 보내지 말고 "카드 등록 결과를 확인할 수 없습니다" 안내로 흡수.
- **[관찰] O-1** `billing_key_verifier.rb:79-85` — verify_customer!의 nil == nil 통과(의심점 A). subscription.rb:34 before_create가 pg_customer_key를 항상 채우고 위젯·issue_billing_key!이 항상 customer.id를 실어 보내므로 도달 불가한 이론 공백. 고객이 통과해도 채널·환경·삭제·키 대조는 남는다. 한 줄 방어(customer_id.blank? → mismatch)는 저비용이니 다음 손질 때 함께.
- **[관찰] O-2** 의심점 E — 검증기 구조는 PaymentVerifier 선례와 동일(== true 판정·EXPECTED_CHANNEL_TYPES 공유)해 적절하고, 테스트는 with_sealed_billing_channel으로 밀봉돼 CI·로컬에 영향 없다. 테스트 채널 type "TEST" 미실측은 plan §6 리스크로 유지 — 배포 뒤 휴대폰 실등록(J-04-1~3)에서 확인.
- **[관찰] O-3** 의심점 F — activate! 후 record_coupon_redeemed_audit 실패 시 키는 저장된 채 500이 될 수 있으나, coupon has_many :subscriptions dependent: :nullify라 coupon.code의 NoMethodError 경로는 없고 AuditLog.create! 실패는 DB 장애뿐이다. 기존 모양 유지(이번 변경과 무관).
- **[관찰] O-4** 의심점 B — VerificationError의 detail(고객 id·채널 키·type)은 verify_billing_key!가 유일 호출처로 e.reason(로그)·e.label(안내)만 쓰고 message가 밖으로 나갈 경로가 없다. ApiError.message는 parse()가 포트원 본문의 message 필드만 사용해 키·경로를 담지 않는다. 채널 키는 애초 뷰 데이터 속성으로 브라우저에 노출되는 값이라 민감도 없음. 불성립.

## 의심점 A~F 판정
- A: 불성립(이론 공백 — before_create로 pg_customer_key 항상 존재, O-1)
- B: 불성립(예외 message가 밖으로 새는 경로 없음 — O-4)
- C: 성립(WARNING — 이스케이프 확인됨, 길이 제한·텍스트 주입 관점 — W-1)
- D: 부분 성립(WARNING — fail-closed는 정상, 안내 품질·JS 필터 — W-2)
- E: 불성립(판정 구조 적절, 실측 리스크는 기존 plan §6 관리 대상 — O-2)
- F: 불성립(nullify로 실질 경로 없음 — O-3)

## 실행한 테스트 (Reviewer)
- `bin/rails test test/services/port_one/billing_key_verifier_test.rb test/services/port_one/client_service_test.rb test/services/subscriptions/upgrade_service_test.rb` → 52 runs, 341 assertions, 0 failures
- `bin/rails test test/controllers/app/subscriptions_controller_test.rb test/controllers/app/subscriptions_coupon_test.rb test/f_plan_review_fix_test.rb` → 29 runs, 217 assertions, 0 failures
- `bin/rails test test/integration/javascript_importmap_test.rb test/system/javascript_controllers_load_test.rb` → 3 runs, 14 assertions, 0 failures (JS 회귀 없음)

## Tester 중점 제안
- C-1 재현(수정 후 회귀): 활성 Plus + pg_billing_key 보유 상태에서 GET card_callback?billingKey=<자기 키> → 주기 불변·alert 확인. 체험 중(trialing, 키 없음)·Free·만료·취소 상태는 정상 등록되는지도 함께(PLAN-9 환불 후 재등록·해지 잔여 기간 재등록 흐름).
- 실등록 E2E(운영, 휴대폰): 성공(billingKey 리디렉트)·사용자 취소(code·message) 각 1회 — 취소 시 실제 쿼리 형태 확인(billingKey=undefined·NEEDS_CONFIRMATION 동반 여부)과 테스트 채널 type="TEST" 실측(로컬에서는 실호출 금지 — 운영 실측만).
- 쿠폰 예약 회원의 카드 등록 → coupon_redeemed 감사 기록과 첫 차감 할인 정합(기존 회귀).
- 악의적 message 쿼리(긴 문자열·HTML)로 실패 안내가 이스케이프·(W-1 반영 시) 절단되는지.

## 오케스트레이터 판정
- CRITICAL·WARNING → Phase 6 수정 뒤 Phase 7로 간다(재리뷰 불필요). O-1(한 줄 방어)은 같은 수정에 포함(저비용). C-1의 가드 조건은 "키가 이미 있고 상태가 active 또는 trialing이면 거부, **취소(cancelled) 상태는 재등록 허용**"(해지 잔여 기간 재등록 — `activate!` 주석의 기존 의도 유지)로 확정한다.
