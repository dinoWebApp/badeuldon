# T3 구현 기록 (§7 79 문의 폼·반복 청구 폼 오류 문구)

## 변경 파일 (4/4 화이트리스트)
- `config/locales/ko.yml`: `activerecord.errors.models` 끝에 `ticket`·`ticket_message`·`recurring_invoice`·`recurring_invoice_item` 블록 추가(칸 이름 포함 문구).
- `app/models/ticket_message.rb`: image 오류 2건에 주어("이미지는 …") 추가.
- `app/services/tickets/create_service.rb`: rescue에서 연관 `:ticket_messages` `:invalid` 줄 제외 + uniq (주석 보강).
- `app/views/app/recurring_invoices/new.html.erb`: `error_messages` 계산 추가 — 연관 `:items` `:invalid` 제외, 품목별 실제 오류 합침.

## spec 대비 수정 1건
- spec의 ERB 스니펫 `@schedule.items.flat_map(&:errors).map(&:full_message)`는 Rails 8.1에서 ArgumentError(`Errors#full_message`는 2인자 — Array#flat_map은 Enumerable인 Errors를 요소로 평탄화하지 않음). `flat_map { |item| item.errors.map(&:full_message) }`로 교체 → 컨트롤러 테스트 재현 오류 해소.

## 검증
1. `bin/rubocop app/models/ticket_message.rb app/services/tickets/create_service.rb` — 2 files, no offenses.
2. runner(ticket) — 원문: `["올바르지 않은 값입니다", "제목을 입력해 주세요."]` (spec 기대치와 일치, 첫 줄은 서비스가 걸러냄).
3. 지정 테스트 6파일 — **58 runs, 231 assertions, 0 failures, 0 errors** (기존 테스트 예상 실패 없음).

## 우려 사항
- runner에서 `recurring_invoice`의 belongs_to(`client`·`user`) required 문구는 rails-i18n 기본("값이 반드시 필요합니다")로 남음 — spec 범위 밖(속성이 연관이라 별도 처리 필요 시 후속).

## 후속(같은 결함군) — recurring_invoice 거래처 문구
- `config/locales/ko.yml` `recurring_invoice.attributes`에 `client.required`·`client_id.blank` = "거래처를 선택해 주세요." 추가(`invoice` 블록 선례와 동일, 주석 포함).
- runner 원문: `[[:client, :blank], [:base, "품목 행을 1개 이상 입력해 주세요"]]` / `["거래처를 선택해 주세요.", "품목 행을 1개 이상 입력해 주세요"]` — "값이 반드시 필요합니다" 해소.
- 검증: rubocop 해당 없음(yaml만). 테스트 2파일 — **17 runs, 74 assertions, 0 failures, 0 errors**.
