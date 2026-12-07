# Tester 지시서 — T6(§7 83) 수금 패스 주문 조회 회귀 테스트

## 공통 제약(필수)
- **앱 코드(`app/`·`config/`·`db/`·`lib/`) 수정 금지** — 테스트 파일만 작성·수정한다. 앱 결함으로 보이면 고치지 말고 `BUG(파일:라인·현상)`으로 보고한다.
- 소유권(이 테스트 파일만): `test/controllers/app/orders_controller_test.rb`, `test/controllers/app/billings_controller_test.rb`
- **외부 API 실호출 금지**: 포트원·솔라피 호출 코드를 실행하지 않는다(이 Mac의 test 환경은 운영 credentials를 읽는다). 컨트롤러 테스트만 작성한다 — 결제 위젯·콜백 결제 확정 경로에 실호출이 없는지 기존 테스트 방식을 따른다.
- 테스트 안전 규칙: 전역 카운트 단언 금지(`Order.count` 등 — 반드시 대상 회원으로 한정), 픽스처에 고정 미래 날짜 금지(주문은 테스트 안에서 `users(:gamma).orders.create!`로 만든다 — 기존 테스트의 `pg_order_id: "order-checkout-1"` 방식), 스페이스 2칸.
- git 명령으로 워크트리 파일을 쓰거나 되돌리지 않는다. `git diff` 읽기만.
- `PRD.md` 전문 읽기 금지 — 213행(PLAN-4)만 부분 읽기.
- 구현 참고: `_workspace/parallel/T6/spec.md`·`03_implementation.md`, `app/models/order.rb`(`pass_orders` 스코프), `app/controllers/app/orders_controller.rb#create`, `app/controllers/app/billings_controller.rb`.

## 실행 명령어(이것만 — 전체 테스트·`bin/ci` 금지)
```bash
bin/rubocop test/controllers/app/orders_controller_test.rb test/controllers/app/billings_controller_test.rb
bin/rails test test/controllers/app/orders_controller_test.rb test/controllers/app/billings_controller_test.rb test/controllers/app/legal_documents_controller_test.rb test/controllers/app/tax_invoices_controller_test.rb
```

## 작성할 테스트(회귀 — 수정 전 코드라면 실패해야 한다)
### `orders_controller_test.rb`
1. **다른 품목의 대기 주문이 있어도 수금 패스 주문이 새로 만들어진다(내용증명)**: 회원의 대기 주문으로 `product: :collection_pass, item_type: :legal_doc, amount: 5_000, pg_order_id: "order-legal-pending-1", metadata: { invoice_id: … }`(metadata는 없어도 됨)를 미리 만든다 → `POST /app/orders` → ① 그 회원의 주문 수 **+1** ② 새 주문은 `product collection_pass`·`item_type pass`·금액 **4,000**·대기 중 ③ 리다이렉트가 **새 주문**의 `pg_order_id`를 가진 `app_billing_path(checkout:)` ④ 내용증명 대기 주문은 그대로 대기 중(상태·금액 불변).
2. **같은 경우(세금계산서)**: `item_type: :tax_invoice, amount: 300` 대기 주문 → 같은 단언(새 수금 패스 주문 4,000원).
3. **수금 패스 대기 주문은 계속 재사용된다(멱등 유지)**: `item_type: :pass`(명시하지 않아도 기본값) 대기 주문 → `POST /app/orders` → 주문 수 불변·그 주문의 `pg_order_id`로 리다이렉트.
4. (방어) **결제 완료(`paid`) 내용증명 주문만 있는 회원**은 영향 없음 — 새 수금 패스 주문이 만들어진다(선택).

### `billings_controller_test.rb`
5. **다른 품목의 대기 주문은 수금 패스 결제창으로 열리지 않는다**: 본인의 대기 `legal_doc` 주문(5,000원)·대기 `tax_invoice` 주문(300원)의 `pg_order_id`로 각각 `GET /app/billing?checkout=…` → 200이지만 `[data-controller=portone-payment]` **0건**(결제 버튼 없음).
6. 기존 "본인 대기 주문의 체크아웃은 … 렌더한다" 테스트에 **품목 단언을 보강** — 렌더된 위젯 블록의 금액 데이터 속성이 `4000`(수금 패스 주문)이고, 본인의 대기 수금 패스 주문은 그대로 결제창으로 열린다(기존 통과 유지).

## 반환
압축 보고(같은 내용을 `_workspace/parallel/T6/07_test_report.md`에 기록):
- 작성·갱신 테스트 이름 목록 / 실행 결과(통과·실패 건수 — 실패 시 이름·핵심 스택 30줄 이내) / `BUG` 보고 / 테스트로 확정하지 못한 것
