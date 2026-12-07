# D1 구현 결과

## 변경 파일
- `app/services/tools/reminder_text_library.rb`: 토큰을 구절 단위 8종(client/amount/amount_j/due/due_m/due_pass/due_paren/due_after)으로 교체, 치환 정규식 확장, TEXTS 12종을 지시서 문장 그대로 교체("접어봅니다"→"여쭤봅니다" 포함), 주석 변수 설명 갱신.
- `app/services/tools/tax_calculator_service.rb`: `Result`에 `received_amount` 추가(= total_amount − withholding_amount, 입금 기준). 기존 `net_amount`(공급가액 − 원천징수) 의미 유지.
- `app/views/tools/tax_calculator.html.erb`: 결과 행 순서 공급가액→부가세→청구 총액(data-role="total")→원천징수→실수령액(data-role="net", 강조 유지), 실수령액 아래 보조 줄 "부가세 제외 공급가액 기준 순액"(data-role="net-supply") + "실수령액 = 청구 총액 − 원천징수(실제 입금 기준)" 안내 추가, 결과 복사 문구에 청구 총액·실수령액·보조값 반영, 인라인 JS `Math.floor(raw/1.1)`→`Math.round` 및 청구 총액·실수령액·보조값 갱신 추가.
- `app/views/tools/reminder_generator.html.erb`: 미수정(옛 변수명 화면 문구 없음 — 폼 필드명 `due_date`만 존재, 서버 치환이라 불필요).

## 검증
- `bin/rubocop` 대상 2파일: 0 offenses. `bin/rails zeitwerk:check`: 통과. ERB 구문 체크: ok.
- runner 확인: 4톤 × (전부 비움 / 전부 입력) 문장 자연스러움 확인 완료.
- 계산기: 부가세 포함 100만 원 → 909,091 / 90,909 / 1,000,000 / 30,000 / 970,000. 미포함 → 1,000,000 / 100,000 / 1,100,000 / 33,000 / 1,067,000.
- `bin/rails test test/services/tools test/controllers/tools_controller_test.rb`: 21 runs, 0 failures, 0 errors.

## 메모 (지시서와의 수치 불일치 — 임의 수정하지 않고 보고)
- 지시서 예시(원천징수 29,999 · 실수령액 970,001)는 산술상 도달 불가: 33,000 ÷ 1.1 = 30,000(정확히), 즉 반올림 공급가액 909,091의 3.3% floor는 30,000이며 실수령액은 970,000이 된다. 명시된 산식을 우선해 유지함 — 원 값 확정은 오케스트레이터 판단 필요.

## 예상 실패
- 없음(기존 21건 전부 통과).
