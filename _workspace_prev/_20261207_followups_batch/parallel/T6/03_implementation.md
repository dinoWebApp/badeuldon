# T6 구현 결과 — §7 83 수금 패스 대기 주문 오재사용 수정 (PLAN-4·LEGAL-2·TAX-1)

## 변경 파일 (3)
- `app/models/order.rb` — `scope :pass_orders, -> { where(product: :collection_pass, item_type: :pass) }` 추가(spec 주석 그대로, `legal_docs` 스코프 앞).
- `app/controllers/app/orders_controller.rb` — `create` 재사용 조회를 `pending.pass_orders.first`로 변경, 주석 보강("수금 패스 대기 주문" 명시 + 내용증명·세금계산서 미재사용 문구).
- `app/controllers/app/billings_controller.rb` — `load_billing_view_context` 체크아웃 조회를 `pending.pass_orders.find_by(...)`로 변경, 주석 보강.

## 검증
- `bin/rubocop` 대상 3파일: 3 files inspected, no offenses.
- 지정 테스트 5파일: 84 runs, 495 assertions, 0 failures, 0 errors, 0 skips (수정 전후 회귀 없음 — 이전 실패 없음 확인).

## 우려 사항
- 기존 테스트는 결함을 다루지 않아 회귀 테스트는 Tester가 작성할 것(spec 명시). 없음 이외 우려 없음.
