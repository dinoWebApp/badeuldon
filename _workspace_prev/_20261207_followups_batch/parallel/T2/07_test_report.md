# T2 Tester B 테스트 보고 — §7 81(Q42) 첫 발행 보류 회원 알림톡 (사양 변경 반영: retryable 재상승·ApiError 30s retry_on 포함)

## 작성·갱신 테스트 파일
- 갱신 `test/services/recurring_invoices/issue_service_test.rb` — 신규 3건 + W-2 보강(스케줄 대상 이력 0건 단언 추가)
  1. Q42 — 첫 발행 보류(월 한도·last_invoice 없음)는 스케줄 대상 pending 이력 1행(user·noti_recurring_held·보류사유 변수)과 HeldNotifyJob(log.id) 1건만 인큐, DeliverJob(noti_recurring_held) 미인큐
  2. Q42 — 보류가 아닌 경우(정상 발행·발행일 전 skip)는 스케줄 대상 이력 0건
  3. Q42 — hold! 실패 주입(싱글턴)으로 보류 트랜잭션 롤백 시 이력 0건·인큐 0건(원자성)
- 신규 `test/services/recurring_invoices/held_notify_service_test.rb` — 10건
  5. 정상 발송(:sent·sent·sent_at·phone·provider_message_id·오류 nil·대역 인자 template_key/to/변수 3종·url `badeuldon.kr/app/recurring_invoices/<id>`)
  5b. 보류사유 변수 폴백(이력 variables nil → last_skip_reason)
  6. 이미 sent → :duplicate(호출 0건·행 1건)
  7. 스케줄 삭제 → :skipped·SCHEDULE_REMOVED(호출 0건)
  8. 번호 없음 → :skipped·NO_PHONE
  9. MISSING_TEMPLATE → :skipped·NO_TEMPLATE(error_message 기록)
  10. 동일 번호 거부(rate_limited?) → failed 기록 후 Solapi::ApiError::RateLimit 재상승, 재시도로 같은 행 sent·오류 nil(행 1건 불변)
  11. 확정 실패(HTTP_400·거부 아님, retryable? false) → :failed·재상승 없음
  11b. 모호 실패(TIMEOUT, retryable? true) → failed 기록 후 ApiError 재상승, 재시도로 같은 행 sent(행 1건 불변)
- 신규 `test/jobs/recurring_invoices/held_notify_job_test.rb` — 5건
  12a. rescue_handlers에 RateLimit·ApiError·RecordNotFound 선언 확인
  12b. perform_now 성공 → 이력 sent(서비스만 호출·with_solapi_client 대역)
  12c. 존재하지 않는 이력 id → discard_on 흡수(호출 0건)
  12d. RateLimit 재시도 enqueue — exception_executions `[Solapi::ApiError::RateLimit]`·delay 70~81초
  12e. TIMEOUT 재시도 enqueue — `[Solapi::ApiError]`·delay 30~35초
- 갱신 `test/models/message_log_test.rb` — 4건 추가
  13a. recurring_invoice만 지정 유효 / 13b. invoice+recurring_invoice 무효 / 13c. 대상 0개 무효 / 13d. digest=true 대상 0개 유효

## 실행 결과
- `bin/rubocop test/services/recurring_invoices/ test/jobs/recurring_invoices/ test/models/message_log_test.rb` — 4 files, 0 offenses
- `bin/rails test test/services/recurring_invoices/ test/jobs/recurring_invoices/ test/models/message_log_test.rb test/models/message_log_digest_index_test.rb`
  → **51 runs, 243 assertions, 1 failures, 0 errors**
  - 유일한 실패 = 아래 BUG(앱 결함 확정, 테스트 오류 아님 — 기존 `deliver_job_test.rb`의 동일 패턴이 통과하는 것과 대비)

## BUG 보고
- `BUG(app/jobs/recurring_invoices/held_notify_job.rb:9-10 — retry_on 선언 순서 역전)`: `retry_on Solapi::ApiError, wait: 30.seconds`(10행)가 `retry_on Solapi::ApiError::RateLimit, wait: 70.seconds`(9행)보다 **나중에** 선언돼 있어, ActiveJob의 "나중 선언 우선 매칭" 규약(app/jobs/reminders/deliver_job.rb:20 주석·23-24행이 의도적으로 역순 배치된 이유)에 따라 RateLimit 예외가 일반 ApiError 핸들러에 흡수된다. 결과: 동일 번호 거부 재시도가 70초(Q38)가 아니라 30초에 실행된다. 검증: 12d 테스트가 `exception_executions`가 `[Solapi::ApiError::RateLimit]`(기대)이 아니라 `[Solapi::ApiError]`(실제)로 기록됨을 확인 — deliver_job_test의 동일 시나리오는 통과. 수정은 Developer 몫(9행과 10행 교체).

## 테스트 오류 수정 이력(자체 해결)
- rescue_handlers는 Array(키 추출 map(&:first) 필요)
- create_schedule 헬퍼가 next_issue_on을 시나리오일(11-10)로 고정하므로 "발행일 전" 케이스는 11-20 재지정 필요

## 테스트로 확정하지 못한 것
- HeldNotifyJob 실제 재시도 실행(perform_later→Solid Queue 소비)은 검증 밖 — enqueue 지연 값까지만 확인
- 솔라피 실제 템플릿 변수명 일치(ALIMTALK_TEMPLATES.md 21번)는 문서 미열람 지시로 변수 키 3종(거래처명·보류사유·url) 구현 일치만 확인
- 전체 회귀(다른 Tester 소유 파일 포함)는 미실행 — 지시 명령어 범위만
