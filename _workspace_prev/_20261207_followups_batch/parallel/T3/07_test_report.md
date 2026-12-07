# T3 테스트 보고 — §7 79 문의 폼·반복 청구 폼 오류 문구 (Tester C, 2026-12-07)

## 결과
- `bin/rubocop` (소유 10파일): 0 offenses
- `bin/rails test`(소유 범위): **86 runs, 408 assertions, 0 failures, 0 errors**

## 작성·갱신 테스트
- `test/services/tickets/create_service_test.rb` — 신규 5건: 제목만 비움(정확히 `["제목을 입력해 주세요."]`·"올바르지 않은 값입니다" 부재) / 본문만 비움(`["문의 내용을 입력해 주세요."]`) / 둘 다 비움(2줄·중복 없음·연관 :invalid 제거) / PDF 첨부 형식 문구 / 5MB 초과 용량 문구
- `test/controllers/app/tickets_controller_test.rb` — 신규 1건: 제목 오류 422의 role=alert에 "제목을 입력해 주세요."만 존재("올바르지 않은 값입니다"·"내용을 입력해 주세요" 부재)
- `test/controllers/app/recurring_invoices_controller_test.rb` — 신규 4건: 거래처 미선택 "거래처를 선택해 주세요." / 발행일 29 "발행일은 1~28일 중에서 선택해 주세요." / 품목명 비움(수량·단가 정상) → "품목명을 입력해 주세요." 1줄·"올바르지 않은 값입니다" 부재 / 품목명 비움+수량 0 → "수량은 1 이상의 정수로 입력해 주세요."
- `test/services/tickets/follow_up_service_test.rb` — 갱신 1건: 본문 blank 시 errors가 정확히 `["문의 내용을 입력해 주세요."]`임을 단정(T3-4 확인용·기대동작 변경 없음)

## 확인 결과(T3-4 — FollowUpService 본문 비움 문구)
`Tickets::FollowUpService`는 `TicketMessage` 검증 실패 full_messages를 그대로 반환 → ko.yml의 `ticket_message.attributes.body.blank` 문구 **"문의 내용을 입력해 주세요."** 1줄. 컨트롤러는 `alert: errors.to_sentence`로 플래시 전달. 기대동작 변경 없음.

## BUG 보고
없음. 구현(app 코드)이 §7 79 지시대로 동작함을 테스트로 확인.

## 테스트로 확정하지 못한 것
- 실제 브라우저 렌더링(시스템 테스트 범위 밖) — HTML 응답 본문·assert_select 기준으로만 확인.
- 429 rate limit 경로와 문구 회귀의 조합은 기존 테스트가 담당(소유 범위 유지).
