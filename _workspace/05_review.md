# 05_review — 세금계산서 공급받는자 필수 정보 결제 전 차단·공급받는자 관리번호 제거 (2026-12-15) · Phase 5 리뷰 기록

기준 커밋 `a92e611` · 리뷰 프로필 reviewer-lite(읽기 전용) · 진입점 `git diff -- app`(9파일, +44/−8) + 1-hop(`redirect_guard_message`·`Orders::FulfillTaxInvoiceService`·`show.html.erb` 결제 화면·`PollStateJob`·`CancelService`) + PRD 253행 ⑪·513행(Q50)·518행(Q55)

## 판정: CHANGES_REQUESTED → 2건 수정으로 해소 (BLOCKER·CRITICAL 0건, WARNING 2건)

- **Rule ID 정합성**: TAX-1 ⑪(Q55) — 6지점(컨텍스트 `:client_info_incomplete`·패널 카드·`issue_guard_message`·`CreateOrderService#ClientInfoIncomplete`·`TaxInvoiceGate`·`verify_guards!`)이 모두 `Invoice#tax_invoice_client_info_incomplete?`·`TaxInvoice::CLIENT_INFO_INCOMPLETE_NOTICE` 단일 출처. 본문은 공급자 `MgtNum` 유지·공급받는자 제거. PRD ⑪·Q55·AGENTS.md TAX 행과 일치.
- **엣지케이스·에러 처리**: 판정식은 `corp_num.present?` 전제로 사업자번호 없음과 안 겹치고 `Client` normalizes(strip)라 nil·공백 모두 `blank?`로 잡힌다. `name`·`contact_name`은 모델 presence 검증으로 항상 있어 제외가 맞다. `create`의 rescue → `redirect_guard_message`로 청구 상세 수렴. `verify_guards!`의 신규 가드도 `FulfillTaxInvoiceService`가 Q50 구조 그대로 GuardFailed로 처리한다. pending 주문 결제 화면은 요청마다 재판정이라 거래처 정보를 고치면 위젯이 돌아온다(Q50·Q53과 동등, 막다른 길 없음).
- **기존 타입·호출부 영향**: `mgt_num`의 외부 의존은 전부 공급자 레코드(`tax_invoice.mgt_num` — 폴링·취소)라 공급받는자 `MgtNum` 제거의 영향이 없다. `TaxInvoiceGate`에 사업자번호 검사가 없는 것은 기존 구조(Q50·Q53 선례)이고 신규 판정식과 겹치지 않는다. 뷰 카드는 인접 카드와 class·이스케이프·링크 경로가 같고 ERB 주석 조기 종료 없음.
- **지적 2건(WARNING — Phase 6에서 Developer-lite가 수정)**: ① `create_order_service.rb` — `SelfRecipient`가 `ClientInfoIncomplete`보다 앞에 있어 PRD ⑪ 우선순위와 달랐다 → 두 raise의 순서를 맞춤(자격 > 대표자명·주소 없음 > 자기 발행 > 예치금). ② `issue_service.rb` `verify_guards!` 머리 번호 주석이 코드(8단계)와 불일치 → 실제 순서로 갱신. 수정 뒤 rubocop 0위반·zeitwerk OK.

## Tester 중점 제안(반영됨)
- 복합 조건: 사업자번호 없음 + 정보 미입력(사업자번호 문구가 먼저)·정보 미입력 + 자기 발행(정보 미입력이 먼저)·pending 주문 보유 중 거래처 정보 수정 → 결제 위젯 복귀.
- 대역: 공급받는자 대표자명·주소가 비면 거절하는 `FakeBaroBillClient`(-11203/-11204) + 공급받는자 `MgtNum` 없음 단언.
