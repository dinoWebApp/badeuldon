# T6 리뷰 — §7 83 수금 패스 대기 주문 오재사용 수정 (2026-12-07, 읽기 전용 정적 리뷰)

- `Rule ID 정합성`: PLAN-4(213행, 2026-12-07 §7 83 문구)와 정확히 일치 — 대기 주문 재사용·체크아웃 조회 모두 품목 pass로 좁힘. `Order.pass_orders` = `where(product: :collection_pass, item_type: :pass)` 이중 조건이 정확하다(item_type enum 기본값 pass라 단독 조건이면 구독 월 주문이 섞임 → product 조건이 이를 배제, legal_doc·tax_invoice는 item_type 조건이 배제).
- `엣지케이스·에러 처리`: 같은 성격 조회 전수 확인(`grep collection_pass|.pending` app/) — 웹훅 `locate_order`(pg_order_id/pg_payment_id 식별자 조회)·`PurchaseService`(컨트롤러 주입 order, 소유권 격리 `current_user_order`)·`RefundService.target_pass_for`/`revert_product!`(`collection_pass? && pass?`)·내용증명(`pending.legal_docs`+metadata.invoice_id)·세금계산서(`pending.tax_invoices`+metadata.invoice_id)·관리자 헬퍼/컨트롤러(인스턴스 predicate `collection_pass? && pass?`)는 모두 이미 품목 기준 — 잔존 결로 없음. `verification_failed_for(item_type: :pass)`는 plus_monthly와 겹치나, 검증 실패 코드는 FulfillPassService 확정 경로(단건 결제)에서만 기록되므로 plus_monthly 주문은 실제로 매치될 수 없어 과차단 없음.
- `기존 타입·호출부 영향`: 버튼 연타 멱등 보존(2회째 create가 `pass_orders.first` 재사용). 기존 데이터(대기 legal_doc 주문 보유 회원)에서 수금 패스 구매 시 신규 pass 주문 생성 → 올바른 4,000원 결제창. 남은 대기 legal_doc 주문은 내용증명 재개 경로(`find_pending_legal_order`)가 invoice_id로 여전히 조회해 부작용 없음. `@checkout_order`가 nil이면 뷰가 partial을 렌더링하지 않음(show.html.erb:233 — find_by 미일치 nil 경로는 수정 전부터 존재).
- `판정: APPROVED`

규약: 스코프는 Model에 두고 컨트롤러는 체인만 — §4 의존 방향 준수, 2칸 들여쓰기·주석 내용 정확(Order 헤더 주석의 product 채움 사유와 정합). rubocop 0·지정 5파일 테스트 84 runs 0 failures(03_implementation.md 기록 기준 — 리뷰어는 테스트 미실행).

Tester 중점 제안: ① 대기 legal_doc(5,000원) 주문 보유 회원의 수금 패스 구매 → 신규 pass 주문 4,000원 결제창 노출·재사용 없음 회귀 테스트 ② 대기 pass 주문 보유 상태에서 create 연타 → pg_order_id 불변(주문 1건) ③ 대기 tax_invoice 주문 보유 회원 동일 시나리오.
