# T7 구현 기록 — §7 85 콜백 멱등 합류 (PLAN-5)

## 변경 (`app/controllers/app/orders_controller.rb` 유일 파일)
- `callback` 입구: 지시서 문구 그대로 주석 3줄 + `return redirect_paid_order if current_user_order.paid?` 추가.
- `rescue Orders::PurchaseService::PurchaseError` 절 첫 줄: 주석 + `return redirect_paid_order if current_user_order.paid?` 추가(입구 검사 뒤 웹훅 경합용). 기존 failed 리다이렉트 유지.
- private `redirect_paid_order` 추가(`current_user_order` 위): 주석 1줄 + `order = current_user_order; redirect_to post_payment_redirect_path(order: order), status: :see_other, notice: payment_notice(order)`.
- 취소·실패·정상 분기, 서비스, 웹훅 컨트롤러 등 나머지는 미변경.

## 검증
- `bin/rubocop app/controllers/app/orders_controller.rb` — 1 file inspected, no offenses.
- `bin/rails test test/controllers/app/orders_controller_test.rb test/controllers/app/tax_invoice_callback_test.rb test/controllers/app/legal_documents_controller_test.rb` — 44 runs, 309 assertions, 0 failures, 0 errors, 0 skips.

## 우려 사항
없음.
