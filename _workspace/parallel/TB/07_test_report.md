# TB — 테스트 보고서 (내보내기·무료 도구·랜딩·라벨: T0·B·D1 + 랜딩 D2분) · tester-lite · 7-P

일시: 2026-12-07 · 실행: `bin/rails test <자기 파일 11종>` + `bin/rubocop <동일 파일>`

## 결과 요약
- **추가 테스트: 17건 신규** / **갱신 테스트: 6건** (기존 단언을 §7 1·2·5·16·SEC-4·LP-11 새 기준으로 교체)
- **RuboCop: 11파일 0위반**
- 파일별 runs/failures(최종 실행 기준):
  - `test/controllers/app/exports_controller_test.rb` — 5 runs / **1 error (BUG-1)** — 나머지 4건 통과
  - `test/services/exports/csv_service_test.rb` — 7 runs / 0 failures (신규)
  - `test/system/app_data_export_test.rb` — 1 run / 0 failures (신규, 링크 href 단언 방식)
  - `test/services/tools/reminder_text_library_test.rb` — 12 runs / 0 failures (신규 3·갱신 1)
  - `test/services/tools/tax_calculator_service_test.rb` — 7 runs / 0 failures (received_amount 단언 추가·갱신)
  - `test/controllers/tools_controller_test.rb` — 6 runs / 0 failures (신규 4)
  - `test/controllers/landing_controller_test.rb` — 40 runs / 0 failures (갱신 3 + 신규 1)
  - `test/models/message_log_test.rb` — 라벨 3건 신규 포함 전체 통과
  - `test/models/invoice_test.rb` — status_label 1건 신규 포함 전체 통과
  - `test/helpers/app/reminders_helper_test.rb` — 4 runs / 0 failures (신규 2)
  - `test/helpers/app/invoices_helper_test.rb` — 신규 2건 포함 전체 통과
- 통합 실행: 자기 파일 11종 합계 **102 runs / 1 error(BUG-1)·0 failures** → BUG-1 제외 전부 통과.
  시스템 테스트 1회 간헐 실패(로그인 flash 미관측 — 기존 알려진 플레이크) → 단독 재실행 2회 모두 통과.

## BUG 목록
### BUG-1 (CRITICAL — SEC-4) `app/controllers/app/exports_controller.rb:9`
- `rescue Exports::CsvService::UnknownKind`가 존재하지 않는 상수를 참조한다. `UnknownKind`는
  `Exports::CsvService` 내부가 아니라 **`Exports` 모듈**에 정의되어 있고(`app/services/exports/csv_service.rb:2`),
  정식 상수 경로는 `Exports::UnknownKind`다. Ruby의 정규화 상수 조회는 경로 접두 모듈(Exports)을
  검색하지 않으므로, KINDS 밖 kind 요청 시 service의 raise 후 rescue 절 자체가
  `NameError: uninitialized constant Exports::CsvService::UnknownKind`로 터져 **404 대신 500**이 된다.
- 재현: `GET /app/exports/nope.csv`(로그인·프로필 완료 상태) → NameError (test:
  `App::ExportsControllerTest#test_알_수_없는_kind는_404를_반환한다` — 현재 1 error로 남아 실패.
  Developer가 `rescue Exports::UnknownKind`로 수정하면 즉시 통과).
- 참고: `Exports::UnknownKind` 직접 참조는 test 프로세스에서 csv_service.rb 미로드 시 NameError가
  나므로 단위 테스트에서는 `Exports::CsvService::KINDS` 먼저 참조해 로드를 보장했다.

## 기타 판정 기록
- CSV 금액 열은 정수 원문("50000")으로 출력된다(천단위 콤마 없음) — 열 규격 단언은 이 기준으로 고정.
- 수식 의심 문자(`=`·`+`) 시작 거래처명·비고는 선행 `'` 없이 그대로 출력 — 지시서 3-1 판정(가공 없음)을
  csv_service_test의 단언 2건으로 고정.
- MessageLog 미지 사유 폴백 문구는 모델 주석("안내 어휘 유지")과 달리 실제 값이 "발송하지 않았습니다" —
  테스트는 실제 값을 기준으로 고정(앱 문제 아님, 주석·문구 정합은 Reviewer 참고).
- 랜딩 히어로 보조 CTA 갱신(`a[href="#how-it-works"]`)·인페이지 앵커 1→2건·"예정" 배지 제거 단언 모두
  새 구현과 일치 — 랜딩 D2분 변경 사항에 대한 단언 갱신 완료.
