# Tester 지시서 — T7(§7 85) 결제 콜백 멱등 완료 처리 회귀 테스트

## 공통 제약(필수)
- **앱 코드(`app/`·`config/`·`db/`·`lib/`) 수정 금지** — 테스트 파일만 작성·수정한다. 앱 결함으로 보이면 고치지 말고 `BUG(파일:라인·현상)`으로 보고한다.
- 소유권(이 테스트 파일만): `test/controllers/app/orders_controller_test.rb`
- **외부 API 실호출 금지**: 포트원·솔라피를 호출하지 않는다(이 Mac의 test 환경은 운영 credentials를 읽는다). 기존 테스트의 대역(`FakePortOneClient` 등) 방식을 따른다 — 콜백이 대기 주문에 대해 결제 확정 경로에 들어가는 테스트는 반드시 대역으로 감싼다.
- 테스트 안전 규칙: 전역 카운트 단언 금지(대상 회원·주문으로 한정), 픽스처 고정 미래 날짜 금지, 스페이스 2칸. git 명령으로 워크트리 파일을 쓰거나 되돌리지 않는다.
- `PRD.md` 전문 읽기 금지(PLAN-5만).
- 구현 참고: `_workspace/parallel/T7/spec.md`·`03_implementation.md`, `app/controllers/app/orders_controller.rb`(`callback`·`redirect_paid_order`), `app/services/orders/purchase_service.rb` 55~57행.

## 실행 명령어(이것만 — 전체 테스트·`bin/ci` 금지)
```bash
bin/rubocop test/controllers/app/orders_controller_test.rb
bin/rails test test/controllers/app/orders_controller_test.rb test/controllers/app/tax_invoice_callback_test.rb test/controllers/app/legal_documents_controller_test.rb
```

## 작성할 테스트(회귀 — 수정 전 코드라면 1~5번은 실패해야 한다)
콜백 경로는 `GET callback_app_orders_path`(기존 테스트의 호출 방식 그대로 — `paymentId`는 주문의 `pg_order_id`). "이미 결제 완료" 주문은 테스트 안에서 `update!(status: :paid, paid_at: Time.current)`로 만든다(발급물은 만들지 않아도 됨 — 콜백이 확정 경로에 들어가지 않는지가 핵심).

1. **수금 패스 주문이 웹훅으로 이미 결제 완료된 뒤 콜백**(code 없음) → `assert_redirected_to app_billing_path`, `flash[:notice]`가 "수금 패스(10건)가 발급되었습니다.", `flash[:alert]`는 nil. 포트원 대역 호출 0회(또는 `Orders::PurchaseService`가 호출되지 않음을 단언)·주문은 `paid` 그대로·그 회원의 패스 수 불변.
2. **내용증명 주문이 이미 결제 완료** → `assert_redirected_to app_legal_document_path(order)`, notice "결제가 완료되었습니다. 내용증명 양식을 내려받을 수 있습니다."
3. **세금계산서 주문이 이미 결제 완료** → `assert_redirected_to app_tax_invoice_path(order)`, notice "전자세금계산서 발행 결제가 완료되었습니다. 발행 상태를 확인해 주세요."
4. **이미 결제 완료인 주문에 취소 코드가 섞여 옴**(`code: "PAY_PROCESS_CANCELED"`) → 취소 안내(`payment_cancelled`)가 아니라 완료 안내로 리다이렉트(alert 없음).
5. **경합**: 콜백 진입 시점엔 `pending`인데 `Orders::PurchaseService#call`이 실행되기 전에 웹훅이 확정하는 경우 — 테스트 안에서 `Orders::PurchaseService#call`을 싱글턴 메서드로 덮어 "주문을 `paid`로 바꾸고 `PurchaseError.new('이미 처리된 결제입니다')`를 던지게" 한 뒤 콜백 → 완료 안내로 리다이렉트(`app_billing_path`·notice·alert 없음). (덮은 메서드는 테스트 뒤 원복 — 기존 테스트의 방식이 있으면 그것을 따른다.)
6. **회귀 유지(기존 테스트 통과 확인)**: 대기 주문 + 확정 실패(`PurchaseError`) → 여전히 `failed: true` alert 리다이렉트 / 대기 주문 + 취소 코드 → 취소 notice / 타인 주문 콜백 404.

## 반환
압축 보고(같은 내용을 `_workspace/parallel/T7/07_test_report.md`에 기록):
- 작성·갱신 테스트 이름 목록 / 실행 결과(통과·실패 건수 — 실패 시 이름·핵심 스택 30줄 이내) / `BUG` 보고 / 테스트로 확정하지 못한 것
