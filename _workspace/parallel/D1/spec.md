# D1 — 무료 도구(§7 2 독촉 문구 생성기 · §7 5 3.3% 계산기) · developer-lite 지시서 · W2

## Pipeline: **Parallel**(병렬 배치) · 테스트 파일 작성·수정 **금지**
소유권 화이트리스트(이 목록만 수정): `app/services/tools/reminder_text_library.rb`, `app/services/tools/tax_calculator_service.rb`,
`app/views/tools/tax_calculator.html.erb`, `app/views/tools/reminder_generator.html.erb`(필요할 때만)

## 공통 제약
- 화이트리스트 밖 파일이 필요하면 멈추고 보고한다(BLOCKED). git 명령으로 워크트리 파일을 쓰거나 되돌리지 않는다(읽기는 `git diff`만, 수정은 Edit/Write만).
- 문서·`.zcode/progress.json`·`config/credentials.yml.enc` 수정 금지. PRD는 아래 행만 읽는다.
- 자기 파일·경로 범위만 검증(전체 `bin/rails test` 금지). 로그는 건수와 실패 스택 30~50줄만. 임시 테스트 파일 생성 금지.
- 기존 테스트가 기대와 다르게 실패하면 고치지 말고 `03_implementation.md`의 "예상 실패"에 적는다(문구·`net_amount` 단언은 예상 실패). 같은 오류 2회 연속 실패 시 `BLOCKED`.
- 완료 보고: `_workspace/parallel/D1/03_implementation.md`(불릿 위주 40줄 이내).

## 작업
### 1. §7 2 — 독촉 문구 생성기 12종 재작성 (LP-11)
`app/services/tools/reminder_text_library.rb`:
- **토큰을 구절 단위로 바꾼다**(선택 입력이 비어도 문장이 자연스럽고 조사가 어느 치환값에나 맞도록). `messages`의 치환 정규식을 `/\{(client|amount|amount_j|due|due_m|due_pass|due_paren|due_after)\}/`로 바꾸고, `vars`를 아래로 교체:
  - `client`: 입력 "OOO 담당자님" / 비움 "담당자님"
  - `amount`: "1,000,000원" / "금액"
  - `amount_j`: "1,000,000원 청구 건" / "청구 건"
  - `due`: "12월 1일 안내드린" / "앞서 안내드린"
  - `due_m`: "12월 1일 만기의" / "이번"
  - `due_pass`: "만기(12월 1일)를 지나" / "만기를 지나"
  - `due_paren`: "(12월 1일 만기)" / ""
  - `due_after`: "12월 1일 이후" / "여전히"
  (날짜 꼴은 기존 `format_due_date`의 "M월 D일" 그대로)
- `TEXTS` 12종을 아래 **그대로** 교체한다(문구·조사 임의 변경 금지):
  - soft: ① "안녕하세요, {client}. {due} {amount}이 아직 입금 확인 전이라 여쭤봅니다. 혹시 일정에 차질이 있으시면 편하게 알려주세요." ② "{client}, 바쁘신 와중에 죄송합니다. 청구한 {amount_j}이 확인 대기 중이라 가볍게 여쭤봅니다. 처리 일정만 한 줄 공유 주시면 감사하겠습니다." ③ "안녕하세요. {amount_j}을 잊고 계실까 봐 다시 안내드립니다. 여유 되시는 때 입금 부탁드리며, 문의 사항이 있으면 언제든 말씀해 주세요."
  - polite: ① "{client}, {due_m} {amount_j}이 아직 입금 전입니다. 사정이 있으시다면 입금 예정일을 알려주시면 그에 맞춰 진행하겠습니다." ② "안녕하세요, {client}. 청구드린 {amount}이 {due_pass} 확인 대기 중입니다. 입금 예정일을 회신 주시면 대단히 감사하겠습니다." ③ "{client}, {amount_j}의 입금이 확인되지 않아 안내드립니다. 예정일 공유 부탁드리며, 영수증이 필요하시면 말씀해 주세요."
  - factual: ① "{client}, {due_m} {amount_j}이 만기일을 경과했습니다. 현재 상태를 확인 부탁드리며, 입금 예정일을 회신 주시면 일정을 갱신하겠습니다." ② "안내드립니다 — {client}. {amount_j}{due_paren}이 미입금 상태입니다. 처리 현황과 입금 예정일 확인 요청드립니다." ③ "{client}, {amount_j}이 {due_after} 미입금으로 남아 있습니다. 입금 예정일을 알려주시면 회계 정리에 반영하겠습니다."
  - firm: ① "{client}, {due_m} {amount_j}이 상당 기간 미입금 중입니다. 금주 내 입금 또는 입금 예정일 회신 부탁드립니다." ② "{client}, {amount_j}{due_paren}이 계속 미입금 상태입니다. 이번 주까지 입금 여부를 명확히 알려주시기 바랍니다." ③ "{client}, {amount_j}의 입금이 장기 지연되고 있습니다. 구체적인 입금 예정일을 회신 주시지 않으면 후속 조치 일정을 다시 안내드리게 됩니다."
- 주석의 변수 설명을 갱신한다. (종전 오타 "접어봅니다"는 ②에서 "여쭤봅니다"로 바뀐다. "{amount}가" 조사 문제는 토큰 뒤 고정 조사 "이"로 해소된다.)
- `app/views/tools/reminder_generator.html.erb`는 치환 로직이 서버에만 있어 보통 수정이 불필요하다 — 화면의 변수 안내 문구가 옛 변수명을 그대로 쓰고 있을 때만 고친다.

### 2. §7 5 — 계산기 실수령액을 입금 기준으로 (LP-11·INV-2)
`app/services/tools/tax_calculator_service.rb`:
- `Result`에 `received_amount` 추가(기존 `net_amount`의 의미는 유지 = 공급가액 − 원천징수). `received_amount = total_amount - withholding_amount`(청구 총액 − 원천징수 — 앱 `Invoice#compute_amounts`의 `net_amount`와 같은 기준).
`app/views/tools/tax_calculator.html.erb`:
- 결과 행 순서: 공급가액 / 부가세 (10%) / **청구 총액**(`@result.total_amount`, `data-role="total"`) / 원천징수 (3.3%) / **실수령액**(`@result.received_amount`, `data-role="net"` — 강조 행 그대로).
- 실수령액 행 아래 보조 줄(`text-xs text-stone-500`): "부가세 제외 공급가액 기준 순액: N원"(`@result.net_amount`, `data-role="net-supply"`). 안내 문장에 "실수령액 = 청구 총액 − 원천징수(실제 입금 기준)" 한 줄을 넣는다.
- 결과 복사 문구에 청구 총액·실수령액·보조 값을 반영한다.
- 인라인 JS의 `calc`: `supply = vatIncluded.checked ? Math.round(raw / 1.1) : raw`(서버의 반올림과 맞춘다 — 종전 `Math.floor`는 서버와 1원 어긋났다), 청구 총액·실수령액(`supply - withholding + tax`)·보조 값을 함께 갱신한다. (인라인 JS — importmap 규칙과 무관.)

## Rule ID·PRD 범위(이 행만 읽기)
LP-11(358행 — "계산기·문구 생성기 기준(2026-12-07)" 문단 포함).

## 검증(자기 파일 범위만)
- `bin/rubocop app/services/tools/reminder_text_library.rb app/services/tools/tax_calculator_service.rb` 0건, `bin/rails zeitwerk:check`
- ERB 구문: `ruby -e 'require "erb"; ERB.new(File.read("app/views/tools/tax_calculator.html.erb"), trim_mode: "-").src; puts "erb ok"'`
- 임시 테스트 없이 확인: `bin/rails runner`로 `Tools::ReminderTextLibrary.messages(tone: "soft", client_name: nil, amount: nil, due_date: nil)` 등 4톤 × (전부 비움·전부 입력) 출력을 눈으로 확인하고, `Tools::TaxCalculatorService.call(amount_raw: "1,000,000", vat_included: true)`·`"1,000,000", false`의 다섯 값을 확인한다(부가세 포함 100만 원: 공급가액 909,091·부가세 90,909·청구 총액 1,000,000·원천징수 29,999·실수령액 970,001 / 미포함: 1,000,000·100,000·1,100,000·33,000·1,067,000).
- `bin/rails test test/services/tools test/controllers/tools_controller_test.rb` — 옛 문구·`net_amount` 단언은 고치지 말고 예상 실패로 기록한다.
