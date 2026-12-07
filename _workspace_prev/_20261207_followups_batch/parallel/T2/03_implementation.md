# T2 구현 보고 — §7 81 첫 발행 보류 반복 청구의 회원 보류 알림톡(NOTI-3·Q42)

## 변경·생성 파일
- `app/models/message_log.rb` — `belongs_to :recurring_invoice, optional: true` 추가, `single_subject`을 3대상 "정확히 하나"로 확장(digest 예외 유지), 클래스 주석 보강
- `app/services/recurring_invoices/issue_service.rb` — 모듈 주석 Q42 갱신, `hold!`가 첫 보류(last_invoice_id nil) 시 같은 트랜잭션에 `MessageLog`(pending, 대상=스케줄) 선기록, `enqueue_notifications`의 `:held`가 `held_log_id`면 `HeldNotifyJob` 인큐(기존 `Reminders::DeliverJob` 경로 유지)
- `app/services/recurring_invoices/held_notify_service.rb` (신규) — 이력 id 스칼라 진입, sent면 `:duplicate`, 스케줄 삭제 `SCHEDULE_REMOVED`·번호없음 `NO_PHONE` skipped, 변수(거래처명·보류사유·url)는 스케줄 기준, `MISSING_TEMPLATE`→`NO_TEMPLATE` skipped, rate_limited면 `Solapi::ApiError::RateLimit` 승격 재상승
- `app/jobs/recurring_invoices/held_notify_job.rb` (신규) — `retry_on RateLimit wait: 70.seconds attempts: 4`, `discard_on RecordNotFound`, 서비스만 호출

## 검증 결과
- `bin/rubocop app/services/recurring_invoices/ app/jobs/recurring_invoices/ app/models/message_log.rb` → 5 files, 0 offenses
- `bin/rails zeitwerk:check` → 통과
- `bin/rails test test/services/recurring_invoices/issue_service_test.rb test/models/message_log_test.rb test/models/message_log_digest_index_test.rb test/models/recurring_invoice_test.rb` → 38 runs, 146 assertions, 0 failures, 0 errors, 0 skips (예상 실패 없음)

## 우려 사항
- HeldNotifyService는 U1 향이라 REM-3 발송 창 가드를 적용하지 않았다(기존 U1 알림 경로와 동일 — 창 무관 즉시).
- 테스트 파일은 작성·수정하지 않음(Parallel 제약). HeldNotifyJob 인큐 단언 등 신규 테스트는 Tester 몫.

## 리뷰 수정(2차 — WARNING 2건 반영)
1. `held_notify_service.rb` — `handle_api_error`의 failed 기록에 `phone`(schedule&.user&.phone, nil 안전)·`variables`(schedule 있으면 build_variables, 없으면 기존 log.variables) 추가 — REM-6·P4, 형제 서비스와 대칭.
2. `issue_service.rb` — `hold!`의 새 이력 생성 template_key를 리터럴 대신 `RecurringInvoices::HeldNotifyService::TEMPLATE_KEY`로 교체(이중 관리 제거). 기존 DeliverJob 경로 리터럴은 유지.
검증: rubocop 4 files 0 offenses / `issue_service_test.rb`+`message_log_test.rb` 27 runs 114 assertions 0 failures 0 errors 0 skips.

## 추가 수정(3차 — T4 리뷰 통일: 모호 실패 재시도 계층)
1. `held_notify_service.rb` — `handle_api_error`의 RateLimit 승격 분기 뒤 `raise if e.retryable?` 추가(모호 실패 TIMEOUT 등을 잡 계층 30초 재시도로 이연, 기록 완료 후 재상승). 재실행 흡수(log.sent? → :duplicate·같은 이력 행 재사용) 주석 명시.
2. `held_notify_job.rb` — `retry_on Solapi::ApiError, wait: 30.seconds, attempts: 4` 추가(RateLimit 선언이 먼저 매칭 — DeliverJob과 같은 배치), 헤더 주석에 70초/30초·총 4회 반영.
검증: rubocop 2 files 0 offenses(1차 시도 Layout/CommentIndentation 1건 → 주석 들여쓰기 수정 후 0).

## 검증 시 관찰된 테스트 결함(구현 무관 — Tester 보고용)
`test/services/recurring_invoices/issue_service_test.rb` 신규 테스트 "Q42 — 보류가 아닌 경우(정상 발행·발행일 전 skip)…" 1건 실패. 원인: `create_schedule` 헬퍼가 `day` 인자와 무관하게 `next_issue_on: Date.new(2026, 11, 10)`으로 고정(18~21행)해 `create_schedule(day: 20)`의 "발행일 전" 전제가 성립하지 않음(`:issued` 반환). T2 구현 변경(hold!·enqueue·HeldNotify* 신규)은 skip 경로와 무관. 테스트 파일 수정 금지 제약에 따라 수정하지 않고 보고만 함 — 헬퍼가 `schedule.update!(next_issue_on: Date.new(2026, 11, day))`처럼 day를 반영하면 해소.
그 외: 같은 명령에서 message_log_test 포함 총 30 runs 중 나머지 29건 전부 통과.

## 앱 결함 수정(4차 — Tester 지적: retry_on 선언 순서)
`held_notify_job.rb` — ActiveJob 규약상 retry_on은 아래 선언이 우선 매칭이므로 순서를 교체: 일반 `Solapi::ApiError`(30초) 위, `Solapi::ApiError::RateLimit`(70초) 아래(DeliverJob과 같은 배치·주석 보강). 이전 순서에서는 RateLimit이 일반 핸들러에 흡수돼 30초 재시도가 됐다(Q38 위반).
검증: rubocop 1 file 0 offenses / `held_notify_job_test.rb` + `test/services/recurring_invoices/` 31 runs 198 assertions 0 failures 0 errors 0 skips.
