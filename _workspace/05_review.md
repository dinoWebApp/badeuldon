# 05_review — 전자세금계산서 자기 발행 차단·결제 뒤 발행 실패 표시 (2026-12-11) · Phase 5 리뷰 기록

기준 커밋 `15b72a7` · 리뷰 프로필 reviewer-lite(읽기 전용) · 진입점 `git diff -- app`(9파일) + 1-hop(`Orders::FulfillTaxInvoiceService`·`TaxInvoices::PollStateJob`·`BaroBill::ClientService`·`Invoice`/`User`/`Client`·`new`/`show` 뷰) + PRD 253~254행·513행

## 판정: APPROVED (4줄 체크리스트)

- **Rule ID 정합성**: TAX-1 ⑦ — 4지점(패널 `:self_issued`·`issue_guard_message`·`CreateOrderService#SelfRecipient`·`verify_guards!`)과 pending 주문 결제 화면(`tax_invoice_payment_block_notice(invoice:)`)이 모두 `SELF_ISSUED_NOTICE` 단일 문구로 막힌다. 우선순위 "거래처 사업자번호 없음 > 자기 발행 > ready"가 컨트롤러·게이트·서비스 3곳에서 일치하고 TAX-4 기존 우선순위도 보존됐다. 호출부 전수 검색으로 우회 경로 없음(발행 서비스 호출은 Fulfill 단일, 주문 생성은 create 액션 단일).
- **엣지케이스·에러 처리**: TAX-2 — 기록 생성(with_lock 트랜잭션)이 휴폐업 조회·발행 요청보다 앞서고, 음수 코드·폐업(state 3)·조회 오류 → `mark_failed!`, `code == "SOAP"` → pending 유지 + `PollStateJob` 인큐. 성공·SOAP 경로 모두 폴링 인큐 1회(re-raise로 이중 인큐 없음), 예외 재발생으로 `[TAX-1] 발행 실패` 로그 유지, W-1 구조 불변. `tax_invoice_self_issued?`는 `user.corp_num.present?`로 설정 미완료를 오판하지 않고 정규화도 일치(User `\A\d{10}\z`·`Client#corp_num` 숫자). failed 기록은 기록 카드 분기가 paid_pending보다 우선해 재결제 버튼이 나오지 않는다. 잔여 경로는 create! 직후 프로세스 크래시(변경 전부터 있던 좁은 창).
- **기존 타입·호출부 영향**: `tax_invoice_payment_block_notice`의 `invoice: nil` 기본값으로 기존 시그니처 호환(호출부 show 1곳). `nts_send_key_display`로 패널·주문 상세 2곳의 표기가 모델 단일 출처로 수렴. `SelfRecipient` rescue는 `IneligibleUser` 경로와 동일. 뷰는 `@변수`·상수만 사용, ERB 주석 안에 `<%` 없음, `self_issued` 패널 카드가 `client_missing`과 동일 클래스.
- **판정: APPROVED**

## 비차단 지적 1건 → Phase 6 반영

- WARNING — `TaxInvoice#nts_send_key_display`: `issued?`인데 키가 비면 이전 폴백 없이 빈 값이 렌더된다(스펙상 발생하지 않는 경우). → Developer-lite 후속으로 `return nts_send_key.presence || "-" if issued?` 반영.

## Tester 권고(리뷰)

SOAP 경로(pending 유지·폴링 인큐, 재시도 소진 뒤 failed)와 우선순위(`client_missing` 앞이 아닌 뒤의 `self_issued`) 단언을 추가할 것.
