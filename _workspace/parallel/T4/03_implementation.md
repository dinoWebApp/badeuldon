# T4 구현 보고서 — 청구서 폼·티켓·주문 콜백·내용증명 안내

## 변경 파일 목록
- `/Users/gimgeonjun/products/badeuldon/app/views/app/invoices/_form.html.erb`
- `/Users/gimgeonjun/products/badeuldon/app/views/app/invoices/_item_fields.html.erb`
- `/Users/gimgeonjun/products/badeuldon/app/controllers/app/tickets_controller.rb`
- `/Users/gimgeonjun/products/badeuldon/app/views/app/tickets/new.html.erb`
- `/Users/gimgeonjun/products/badeuldon/app/views/app/tickets/show.html.erb`
- `/Users/gimgeonjun/products/badeuldon/app/controllers/app/orders_controller.rb`
- `/Users/gimgeonjun/products/badeuldon/app/controllers/app/legal_documents_controller.rb`
- `/Users/gimgeonjun/products/badeuldon/app/views/app/legal_documents/index.html.erb`
- `/Users/gimgeonjun/products/badeuldon/app/views/app/legal_documents/new.html.erb`
- `/Users/gimgeonjun/products/badeuldon/app/services/legal_documents/content_proof_pdf_service.rb`
- `/Users/gimgeonjun/products/badeuldon/test/controllers/app/invoice_form_markup_test.rb` (신규)
- `/Users/gimgeonjun/products/badeuldon/test/controllers/app/tickets_controller_test.rb`
- `/Users/gimgeonjun/products/badeuldon/test/controllers/app/orders_controller_test.rb`
- `/Users/gimgeonjun/products/badeuldon/test/controllers/app/legal_documents_controller_test.rb`

## 항목별 변경 요약
1. **§7 7 — 청구서 폼 금액 요약 실시간 갱신 (INV-1)**
   - `app/views/app/invoices/_form.html.erb`: `<dl>`에만 붙어 있던 `data-action="input->invoice-form#recalculate change->invoice-form#recalculate"`를 최상위 `<form>`으로 이동해 품목 입력·부가세·원천징수·동적 추가 행의 이벤트가 모두 버블링되어 즉시 계산되도록 수정.
2. **§7 8 — 품목 라이브러리 선택 동작 (CLIENT-2)**
   - `app/views/app/invoices/_item_fields.html.erb`: 품목 설명 입력란(`form.text_field :description`)에 `data: { role: "description" }` 추가.
3. **§7 54 — 티켓 추가 질문 400 해소 (ADMIN-8)**
   - `app/views/app/tickets/show.html.erb`: 추가 질문 `form_with`에 `scope: :ticket` 추가해 `ticket[body]`로 전송되도록 컨트롤러 `params.expect(ticket: [ :body ])`와 정합.
4. **§7 17·18 — 티켓 422 오류 문구·429 안내 (ADMIN-8)**
   - `app/controllers/app/tickets_controller.rb`: `create` 실패 시 `@ticket_errors = result.errors` 전달(헤더·메시지·이미지 검증 오류 포함). `rate_limit`에 `with: -> { render_rate_limited }` 추가해 429 시 폼과 `"1시간에 5건까지 문의를 올릴 수 있습니다. 잠시 뒤 다시 시도해 주세요."` 안내를 함께 렌더.
   - `app/views/app/tickets/new.html.erb`: 오류 문구 영역(`role="alert"`) 추가.
5. **§7 74 — 결제 창 사용자 취소 분기 + 대기 주문 재사용 안내 (PLAN-4/5·LEGAL-2)**
   - `app/controllers/app/orders_controller.rb`: `payment_cancelled?`(`PAY_PROCESS_CANCELED` 또는 `FAILURE_TYPE_PG` + 메시지에 "취소" 포함) 분기 추가, `post_payment_redirect_path`에 `cancelled:` 키워드 추가(내용증명 `?payment_cancelled=1`), 취소 시 `notice: "결제를 취소했습니다. 원할 때 다시 진행할 수 있습니다."`로 리다이렉트.
   - `app/controllers/app/legal_documents_controller.rb`: `set_payment_failure_alert`에 `params[:payment_cancelled]` 분기 추가. `issue_legal_order`에서 기존 대기 주문 재사용 시 `"진행 중인 주문이 있어 이어서 진행합니다."` 안내.
6. **§7 66 — 내용증명 기준 문구 정합 (LEGAL-1)**
   - `app/views/app/legal_documents/index.html.erb`, `new.html.erb`(2곳), `app/services/legal_documents/content_proof_pdf_service.rb`: `"만기일이 30일 이상 지난"`을 `"만기일로부터 30일이 지난(31일째부터)"`로 통일(`legal_target?` 동작 불변).

## 테스트 및 정적 분석 결과
- `bin/rails test test/controllers/app/invoice_form_markup_test.rb test/controllers/app/tickets_controller_test.rb test/controllers/app/orders_controller_test.rb test/controllers/app/legal_documents_controller_test.rb`
  - **49 runs, 302 assertions, 0 failures, 0 errors, 0 skips**
- `bin/rubocop` (변경 Ruby 파일 8개)
  - **8 files inspected, no offenses detected**

## 확인 필요 사항
- **Rails 8.1 `rate_limit` 422 제외 불가**: `rate_limit`은 `before_action`으로 실행되며 검증 통과 시에만 카운트하는 옵션이 없어 지시서대로 기존 `only: :create`를 유지했다.
- **청구서 폼 JS 동작**: 시스템 테스트 없이 컨트롤러 마크업 테스트(`test/controllers/app/invoice_form_markup_test.rb`)로 최상위 `form`의 `data-action`과 `data-role="description"` 표식 존재를 검증했다.
