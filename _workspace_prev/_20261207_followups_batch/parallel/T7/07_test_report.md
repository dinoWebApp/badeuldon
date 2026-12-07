# T7 테스트 보고 — §7 85 콜백 멱등 합류 회귀 테스트 (PLAN-5)

## 변경 파일
- `test/controllers/app/orders_controller_test.rb` (유일 — 앱 코드 미변경)

## 추가 테스트 (5건 — 수정 전 코드라면 1~5 실패 대상)
1. `웹훅이 먼저 확정한 수금 패스 주문의 콜백(code 없음)은 완료 안내로 합류하고 확정 경로에 들어가지 않는다 (§7 85)` — `app_billing_path` + notice "수금 패스(10건)가 발급되었습니다.", alert nil, `fake.calls` 비어 있음(포트원 0회), 주문 paid 유지, 회원 패스 사용 수 불변.
2. `웹훅이 먼저 확정한 내용증명 주문의 콜백은 주문 상세로 완료 안내를 내보낸다 (§7 85)` — `app_legal_document_path(order)` + notice.
3. `웹훅이 먼저 확정한 세금계산서 주문의 콜백은 발행 주문 show로 완료 안내를 내보낸다 (§7 85)` — `app_tax_invoice_path(order)` + notice.
4. `이미 결제 완료된 주문에 취소 코드가 섞여 온 콜백도 완료 안내로 합류한다 (§7 85)` — `PAY_PROCESS_CANCELED` 코드와 무관하게 완료 notice·alert nil.
5. `콜백 진입 뒤 PurchaseService 실행 전에 웹훅이 확정하는 경합도 완료 안내로 합류한다 (§7 85)` — `Orders::PurchaseService#call`을 "주문 paid 전환 후 `PurchaseError('이미 처리된 결제입니다')` 던지기"로 덮어 경합 재현, rescue 절 가드로 완료 합류 확인(ensure에서 원복).

## 회귀 유지 (기존 6건 — 전부 통과)
- 실패 확정 alert 리다이렉트 / 취소 notice / FAILURE_TYPE_PG 취소·실패 / 타인 주문 404 / 승인 성공·즉시 승인 경로 등.

## 실행 결과 (지시 명령어만 수행 — 전체 테스트·bin/ci 미실행)
- `bin/rubocop test/controllers/app/orders_controller_test.rb` — no offenses.
- `bin/rails test test/controllers/app/orders_controller_test.rb test/controllers/app/tax_invoice_callback_test.rb test/controllers/app/legal_documents_controller_test.rb` — **49 runs, 360 assertions, 0 failures, 0 errors, 0 skips**.

## BUG 보고
없음 (앱 코드 결함 미발견).

## 테스트로 확정하지 못한 것
- 수정 전 코드에서 신규 5건이 실제로 실패하는지는 확인하지 못했다(앱 코드 되돌림·git 쓰기 금지). 논리상 입구·rescue 가드 없으면 1~4는 failed alert로, 5는 alert 리다이렉트가 되어 실패한다.
- 실제 포트원 웹훅 컨트롤러와의 실시간 경합(스레드 타이밍)은 싱글턴 덮어쓰기로 순차 재현한 것으로, 진짜 동시성은 미검증.
