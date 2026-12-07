# T1 구현 보고서 — 알림 엔진 (Q37·Q38)

## 변경 파일 (모두 T1 소유권 화이트리스트 내)

### 프로덕션 코드 (8파일)
- `/Users/gimgeonjun/products/badeuldon/app/services/solapi/api_error.rb`
- `/Users/gimgeonjun/products/badeuldon/app/models/message_log.rb`
- `/Users/gimgeonjun/products/badeuldon/app/services/reminders/send_service.rb`
- `/Users/gimgeonjun/products/badeuldon/app/services/reminders/notify_user_service.rb`
- `/Users/gimgeonjun/products/badeuldon/app/services/reminders/dispatch_service.rb`
- `/Users/gimgeonjun/products/badeuldon/app/services/reminders/prenotice_service.rb`
- `/Users/gimgeonjun/products/badeuldon/app/jobs/reminders/deliver_job.rb`
- `/Users/gimgeonjun/products/badeuldon/app/jobs/reminders/prenotice_job.rb`

### 테스트 코드 (6파일 — 수정 4, 신규 2)
- `/Users/gimgeonjun/products/badeuldon/test/services/solapi/api_error_test.rb` (신규)
- `/Users/gimgeonjun/products/badeuldon/test/jobs/reminders/prenotice_job_test.rb` (신규)
- `/Users/gimgeonjun/products/badeuldon/test/jobs/reminders/deliver_job_test.rb`
- `/Users/gimgeonjun/products/badeuldon/test/services/reminders/dispatch_service_test.rb`
- `/Users/gimgeonjun/products/badeuldon/test/services/reminders/prenotice_service_test.rb`
- `/Users/gimgeonjun/products/badeuldon/test/services/reminders/send_service_test.rb`

---

## 항목별 구현 요약 및 Rule ID 매핑

### 1. 같은 번호 발송 유실 (Q38 · §7 38·12·65 · REM-11 · NOTI-1 · SEC-5)
- `Solapi::ApiError`: `rate_limited?` 추가(`(code == "HTTP_400" || status == 400)` && 메시지 `/동일\s*수신번호|rate|too many/i`). `RETRYABLE_CODES = %w[ TIMEOUT CONNECTION ]` 유지. ActiveJob `retry_on` 분기용 서브클래스 `Solapi::ApiError::RateLimit < ApiError` 추가(Rails 8.1 `ActiveJob::Exceptions#determine_delay`의 wait proc은 실행 횟수 Integer만 받으므로 예외 서브클래스로 분기).
- `Reminders::SendService#deliver!`:
  - 발송 성공 시 `error_code: nil, error_message: nil`을 함께 갱신해 이전 실패의 잔존 오류 코드를 제거(§7 65).
  - `Solapi::ApiError` 처리에서 `e.rate_limited?`이면 `Solapi::ApiError::RateLimit`으로 승격해 재상승, `e.retryable?`이면 그대로 재상승.
- `Reminders::DeliverJob`: `retry_on Solapi::ApiError, wait: 30.seconds, attempts: 4` 및 `retry_on Solapi::ApiError::RateLimit, wait: 70.seconds, attempts: 4`(아래 선언이 우선 매칭). 5번째 스칼라 인자 `scheduled_at = nil`(ISO8601 문자열)을 받아 `SendService`에 전달해 `find_existing_log` 당일 멱등을 유지.
- `Reminders::NotifyUserService`: `wait:` 키워드 추가. `wait`가 주어지면 `DeliverJob.set(wait: @wait).perform_later(@invoice.id, @template_key, "user", "auto", @scheduled_at&.iso8601)`로 enqueue(`wait: nil`인 기존 호출은 동기 발송 유지).
- `Reminders::DispatchService#call` · `Reminders::PrenoticeService#call`: 스캔 전체에서 수신 번호(숫자 정규화)별 카운터를 공유해 `n`번째 대상은 `wait: (n * 20).seconds`로 `DeliverJob`에 enqueue(`PrenoticeService`는 `noti_prenotice`와 `noti_due_soon`이 동일 카운터를 공유하며 당일 이미 `sent`인 건은 건너뜀).

### 2. 하루 늦은 D-1·D+1 문구 미발송 (Q37 · §7 77·9 · REM-3 · REM-4 · REM-12)
- `Reminders::DispatchService`:
  - `DATE_BOUND_KEYS = %w[ invoice_notice promise_d1 confirm_d1 confirm_d1_opened ].freeze`, `DATE_BOUND_PASSED = "DATE_BOUND_PASSED"` 상수 추가.
  - 공용 판정 `step_due_today?`: `DATE_BOUND_KEYS`는 `nominal_on == today`일 때만 참, 나머지 단계(`requeue_d7`·`final_d14`·`promise_overdue`)는 기존 소급 창(`nominal_on <= today && today <= window_end(nominal_on)`) 유지. `scheduled_today_keys`·`steps_due_today`·`dispatch_step`이 같은 규칙을 공유.
  - `dispatch_step`에서 `DATE_BOUND_KEYS`가 `nominal_on < today && today <= window_end(nominal_on)`이면 발송하지 않고 `skipped` + `error_code: "DATE_BOUND_PASSED"`를 이력당 1회 기록(`PAST_WINDOW`와 동일한 `record_skip_once` 공유).
  - `manual_step_key`는 기존 Q11 전날 한정 규칙과 충돌 없음을 확인하고 변경하지 않음.

### 3. 09:00 사전통보 잡 중단 (Q38 · §7 64 · REM-11 · NOTI-1)
- `Reminders::PrenoticeService`: 전용 오류 `PartialFailureError < RuntimeError` 정의. 각 대상의 `NotifyUserService` 호출을 `rescue Solapi::ApiError => e`로 감싸 `Rails.logger.warn("[PrenoticeService] invoice=#{invoice.id} #{e.code}")` 기록 후 다음 대상으로 계속 진행하고, 전체 순회 후 실패가 1건 이상이면 `PartialFailureError`를 raise.
- `Reminders::PrenoticeJob`: `retry_on Solapi::ApiError, wait: 5.minutes, attempts: 3` 및 `retry_on Reminders::PrenoticeService::PartialFailureError, wait: 5.minutes, attempts: 3` 추가.

### 4. 재약속 뒤 재개 불가 (§7 58 · PROMISE-3 · REM-12 · REM-13)
- `MessageLog`: `PROMISE_TEMPLATE_KEYS = %w[ promise_d1 promise_overdue ].freeze` 상수와 `scope :created_since, ->(time) { time ? where(created_at: time..) : all }` 추가.
- `Reminders::DispatchService`:
  - `step_sent?(invoice, template_key, since: nil)` 및 `step_logged?`에 `created_since(since)` 적용. 약속 트랙 키는 `latest_promise(invoice)&.created_at` 이후 이력만 인정.
  - `restartable?(invoice)`: 상한 도달은 false; `sequence_finished_at < latest_promise.created_at`(종결 뒤 재약속)이면 종결 마킹을 무시하고 새 약속 트랙에 미발송 단계(오늘 창 안 또는 미래)가 남아 있으면 true; 그 외에는 `!scheduled_today_keys(invoice).empty?`.
- `Reminders::SendService`: `step_sent?`·`find_existing_log`도 약속 트랙 키에 `latest_promise&.created_at` 이후 필터를 적용해 재약속 후 실제 발송 시 이전 약속 `sent` 이력에 `:duplicate`로 흡수되지 않게 정합화.

---

## 기존 테스트 중 갱신한 항목

1. `test/services/reminders/dispatch_service_test.rb`
   - `dispatched_logs_for`: `DispatchService#call`이 `DeliverJob`으로 enqueue하므로 `perform_enqueued_jobs` 래핑 추가.
   - `주말 nominal 스텝은 소급 창에서 월요일로 자연 이연된다`: `confirm_d1`이 Q37 `DATE_BOUND_KEYS`로 이동함에 따라 소급 창 대상인 `requeue_d7`(만기 2026-11-01 → D+7 일요일 → 월요일 소급)으로 대상을 교체.
   - `scheduled_today_keys는 약속 전날 안내를 포함하고 steps_due_today는 제외한다`: 기존은 당일 약속(`promise_d1` 어제 소급)이었으나 Q37에 따라 기준일 당일(`promised_on: 2026-11-11`)로 갱신.
2. `test/services/reminders/prenotice_service_test.rb`
   - `run_prenotice`: `DeliverJob` enqueue 전환에 따라 `perform_enqueued_jobs` + `with_solapi_client(@fake)` 래핑 추가.
   - `주말 소급분 — 창 밖 회원은 월요일에 통보하지 않고...`: `confirm_d1` 대신 Q37 소급 대상인 `requeue_d7`(만기 2026-11-01)으로 교체.
3. `test/services/reminders/send_service_test.rb`
   - `창 밖 수동 5번째는 다음 평일 09시로 예약되고...`: 11-11 14시 스캔이 `confirm_d1` 기준일 당일이 되도록 `due_on`을 `2026-11-10`으로 조정하고 `DispatchService.new.call`을 `perform_enqueued_jobs`로 래핑.

---

## 검증 결과

- 소유 테스트 11개 파일: **155 runs, 802 assertions, 0 failures, 0 errors, 0 skips**
- `bin/rubocop` (변경·신규 14파일): **14 files inspected, no offenses detected**
- `bin/rails zeitwerk:check`: **all is good**

---

## 확인 필요 사항 (3-S 통합 · 다른 태스크 인터페이스)

1. **외부 테스트 2개(`DispatchService.new.call` 비동기 전환 영향 — T1 화이트리스트 밖)**
   - `/Users/gimgeonjun/products/badeuldon/test/controllers/app/invoices_reminders_test.rb` (299행·326행): `Reminders::DispatchService.new.call`을 `perform_enqueued_jobs` 없이 호출한 뒤 `MessageLog` 생성을 단언하고 있어 3-S 통합(또는 T2)에서 `perform_enqueued_jobs`로 감싸야 함.
   - `/Users/gimgeonjun/products/badeuldon/test/services/dashboards/reminder_actions_service_test.rb` (311행·332행): 동일하게 `Reminders::DispatchService.new.call` 호출을 `perform_enqueued_jobs`로 감싸야 함(`include ActiveJob::TestHelper` 필요 여부 확인).
2. **`DATE_BOUND_PASSED` 화면 표시 라벨 (`app/helpers/app/reminders_helper.rb` — T1 화이트리스트 밖)**
   - `App::RemindersHelper::SKIP_REASON_LABELS`에 `"DATE_BOUND_PASSED"` 항목이 없으면 기본 폴백 `"발송하지 않았습니다"`로 안전 표시됨. 더 명확한 안내를 원하면 3-S 통합(또는 T2)에서 `"DATE_BOUND_PASSED" => "기준일 당일 발송 단계의 날짜가 지나 발송하지 않았습니다"` 추가 권장.
