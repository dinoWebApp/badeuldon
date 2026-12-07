# T6 spec — §7 83 수금 패스 구매가 다른 품목의 대기 주문을 재사용한다 (PLAN-4·LEGAL-2·TAX-1)

> 상태: **사용자 승인 대기**(2026-12-07 §7 60 운영 실측 중 발견). 승인 전에는 실행하지 않는다.

## 공통 제약(필수)
- **테스트 파일 작성·수정 금지**(신규·기존 모두 — Tester 전담). 임시 테스트 파일도 금지.
- 소유권 화이트리스트의 파일만 수정한다. 그 밖의 파일(특히 `app/controllers/app/legal_documents_controller.rb`·`app/services/tax_invoices/create_order_service.rb`·`app/services/orders/*`·`app/views/*`·문서(PRD·AGENTS·체크리스트)·라우트·credentials)는 손대지 않는다.
- git 명령으로 워크트리 파일을 쓰거나 되돌리지 않는다(`git show HEAD:`·`checkout`·`restore`·`stash` 금지 — 원본 확인은 `git diff` 읽기만, 수정은 Edit/Write만).
- **외부 실호출 금지**: runner·콘솔에서 포트원·솔라피를 호출하지 않는다. 검증은 **아래 지정한 기존 테스트 파일만** 실행한다(이 Mac의 test 환경은 운영 credentials를 읽는다). 전체 테스트·`bin/ci`·`bin/rails test` 무인자 실행 금지.
- `PRD.md` 전문 읽기 금지 — 213행(PLAN-4 수금 패스)만 부분 읽기.
- 같은 실패가 2회 연속이면 `BLOCKED`(에러 핵심·시도 2건·파일 경로)를 반환한다.

## 소유권 화이트리스트
- `app/models/order.rb`
- `app/controllers/app/orders_controller.rb`
- `app/controllers/app/billings_controller.rb`

## 배경(운영 실측 — 2026-12-07 11:5x, 운영 이미지 ae8e85b)
- 단건 결제 주문(수금 패스·내용증명 양식·전자세금계산서 발행)은 `orders` 레코드 하나로 흐르고 `product`가 전부 `collection_pass`다(`Order` 주석 — `product` 컬럼이 `null: false`라 채워지는 동작상 값). **품목은 `item_type`(pass / legal_doc / tax_invoice)으로만 구분된다.**
- 내용증명(`LegalDocumentsController#find_pending_legal_order` — `orders.pending.legal_docs`)과 세금계산서(`TaxInvoices::CreateOrderService` — `orders.pending.tax_invoices`)는 품목으로 좁혀 대기 주문을 재사용한다. **수금 패스 쪽 두 곳만 `product`값으로 찾는다**:
  - `App::OrdersController#create` — `Current.user.orders.pending.collection_pass.first || create!(…)`
  - `App::BillingsController#load_billing_view_context` — `Current.user.orders.pending.collection_pass.find_by(pg_order_id: params[:checkout])`
- 결과: 내용증명 결제를 시작했다가 끝내지 않은 회원(대기 `legal_doc` 주문 보유)이 「수금 패스 구매」를 누르면 **수금 패스 주문이 새로 만들어지지 않고 그 내용증명 대기 주문의 결제창**이 "수금 패스 10건권 · 5,000원"으로 뜬다. 그대로 결제하면 내용증명 주문이 결제되고(콜백 분기·승인 확정은 `item_type` 기준) **수금 패스는 발급되지 않는다**(세금계산서 대기 주문이면 "300원"으로 뜬다). 실측: 테스트 회원(user 3)의 11-27자 대기 주문 #4(`legal_doc`·5,000원)가 수금 패스 결제창에 올라왔다 — 결제는 실행하지 않았다.
- 대기 주문에는 만료·정리가 없어 조건은 계속 유지된다(내용증명 결제를 한 번이라도 중단한 회원은 이후 수금 패스를 살 수 없다).

## 변경 지시

### 1. `app/models/order.rb` — 수금 패스 주문 스코프 단일 출처
`scope :legal_docs`·`scope :tax_invoices` 바로 위(또는 사이)에 추가한다:
```ruby
  # 수금 패스 주문(단건 결제·품목 pass). product만으로는 내용증명·세금계산서 주문과 구분되지
  # 않고(전부 collection_pass — 위 주석), item_type만으로는 구독 월 주문(pass 기본값)과 섞이므로
  # 두 조건을 함께 건다. 수금 패스 대기 주문 재사용·체크아웃 조회는 반드시 이 스코프를 쓴다(§7 83).
  scope :pass_orders, -> { where(product: :collection_pass, item_type: :pass) }
```

### 2. `app/controllers/app/orders_controller.rb#create`
- 앞 주문 주석의 "대기 주문이 이미 있으면 재사용해 …" 문장을 "**수금 패스** 대기 주문이 이미 있으면 재사용해"로 고치고 끝에 한 문장을 더한다: "내용증명·세금계산서 대기 주문은 품목이 다르므로 재사용하지 않는다(§7 83 — `Order.pass_orders`)."
- 코드 14행:
```ruby
    @order = Current.user.orders.pending.pass_orders.first ||
             Current.user.orders.create!(product: :collection_pass,
                                         amount: Order.amount_for(:collection_pass),
                                         pg_order_id: SecureRandom.uuid)
```
(나머지 줄 불변.)

### 3. `app/controllers/app/billings_controller.rb`
- 주석 19행 "수금 패스 결제 대기 주문(…)" 뒤에 "— 품목이 다른 대기 주문(내용증명·세금계산서)은 결제창으로 열리지 않는다(§7 83)"를 덧붙인다.
- 코드:
```ruby
    @checkout_order = Current.user.orders.pending.pass_orders
                                .find_by(pg_order_id: params[:checkout]) if params[:checkout].present?
```

## 검증(이 명령어만)
```bash
bin/rubocop app/models/order.rb app/controllers/app/orders_controller.rb app/controllers/app/billings_controller.rb
bin/rails test test/controllers/app/orders_controller_test.rb test/controllers/app/billings_controller_test.rb test/controllers/app/legal_documents_controller_test.rb test/controllers/app/tax_invoices_controller_test.rb test/controllers/app/tax_invoice_callback_test.rb
```
- 기존 테스트는 이 결함을 다루지 않아 수정 전후 모두 통과해야 한다(회귀 없음 확인). 결함 자체의 회귀 테스트는 Tester가 작성한다 — 이 단계에서 새 테스트를 만들지 않는다.

## 반환
압축 보고(같은 내용을 `_workspace/parallel/T6/03_implementation.md`에 기록):
- 변경 파일 / 검증 명령별 결과(통과·실패 건수, 실패 스택 30줄 이내) / 우려 사항
