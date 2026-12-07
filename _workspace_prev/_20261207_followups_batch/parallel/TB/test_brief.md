# Tester B 지시서 — T2(§7 81·Q42) 테스트

## 공통 제약(필수)
- **앱 코드(`app/`·`config/`·`db/`·`lib/`) 수정 금지** — 테스트 파일만 작성·수정한다. 앱 결함으로 보이면 고치지 말고 `BUG(파일:라인·현상)`으로 보고한다.
- 소유권(이 테스트 파일만): `test/services/recurring_invoices/issue_service_test.rb`, 신규 `test/services/recurring_invoices/held_notify_service_test.rb`, 신규 `test/jobs/recurring_invoices/held_notify_job_test.rb`, `test/models/message_log_test.rb`
- 다른 Tester 2명이 `test/services/reminders/*`·`test/jobs/reminders/*`(A), `test/services/tickets/*`·`test/controllers/app/*`·`test/models/ticket*`·`test/services/noti/*`·`test/jobs/noti/*`(C)를 동시에 작업 중 — 그 파일은 손대지 않는다.
- **외부 API 실호출 금지**: 솔라피 호출은 반드시 기존 대역(`FakeSolapiClient` + `with_solapi_client(@fake)`)으로 감싼다. 이 Mac의 test 환경은 운영 credentials를 읽으므로 stub 없는 발송 경로 테스트는 절대 실행하지 않는다(잡 `perform_now`도 `with_solapi_client` 안에서만).
- 테스트 안전 규칙: 전역 카운트 단언 금지(`MessageLog.count` 등 — 반드시 대상 스케줄·회원으로 한정), 픽스처에 고정 미래 날짜 금지(날짜는 `travel_to` 블록 안에서 상대로 만든다 — 기존 `issue_service_test.rb`의 `travel_to(Time.zone.parse("2026-11-10 06:30"))` 패턴 참고), 스페이스 2칸.
- git 명령으로 워크트리 파일을 쓰거나 되돌리지 않는다(`git checkout`·`restore`·`stash` 금지). `git diff` 읽기만.
- `PRD.md` 전문 읽기 금지 — 137행(INV-7)·235행(NOTI-3)·487행(Q15)·488행(Q16)·505행(Q42)만 부분 읽기.
- 구현 참고: `_workspace/parallel/T2/spec.md`·`03_implementation.md`, 구현 파일 `app/services/recurring_invoices/issue_service.rb`(`hold!`·`enqueue_notifications`)·`held_notify_service.rb`·`app/jobs/recurring_invoices/held_notify_job.rb`·`app/models/message_log.rb`(`single_subject`).

## 실행 명령어(이것만 — 전체 테스트·`bin/ci` 금지)
```bash
bin/rubocop test/services/recurring_invoices/ test/jobs/recurring_invoices/ test/models/message_log_test.rb
bin/rails test test/services/recurring_invoices/ test/jobs/recurring_invoices/ test/models/message_log_test.rb test/models/message_log_digest_index_test.rb
```

## 작성·갱신할 테스트

### IssueService(§7 81 핵심)
1. **직전 발행 청구가 없는 보류(월 한도)**: Free 회원이 당월 3건을 발행한 상태에서 `last_invoice` 없는 스케줄로 `IssueService.new.call(schedule)` → `result[:result] == :held`이고 ① 발송 이력이 **정확히 1행**(user_id = 회원·`recurring_invoice_id` = 스케줄·`recipient_role` user·`template_key` `noti_recurring_held`·`status` pending·`variables["보류사유"]`에 보류 사유) ② `RecurringInvoices::HeldNotifyJob`이 그 이력 id 1개로 enqueue ③ 기존 `Reminders::DeliverJob`(noti_recurring_held)은 enqueue되지 않는다.
2. **직전 발행 청구가 있는 보류(직전 미수금)**: 기존 경로 그대로 — `Reminders::DeliverJob`(직전 청구 id, `noti_recurring_held`, "user")가 enqueue되고 스케줄 대상 이력은 만들어지지 않는다(기존 W-2 테스트 유지·보강).
3. **보류가 아닌 경우 이력 없음**: 정상 발행(`:issued`)·발행일 전(`:skipped`)에는 스케줄 대상 이력이 만들어지지 않는다(대상 스케줄로 한정해 0건 단언).
4. **원자성**: 보류 트랜잭션이 롤백되면 이력도 남지 않는다 — 예: `schedule.hold!`가 실패하도록 준비(예: `schedule`에 `next_issue_on`을 nil로 두거나 `RecurringInvoice` 인스턴스의 `hold!`를 raise하도록 싱글턴 메서드로 덮는 등 테스트 안에서만)한 뒤 `call`이 예외를 내면 대상 스케줄의 이력은 0건.

### HeldNotifyService
5. **정상 발송**: pending 이력으로 `call` → `:sent`, 이력이 `sent`·`sent_at`·`phone`·`provider_message_id`·오류 필드 nil, 대역 호출 인자가 `template_key: "noti_recurring_held"`·`to: 회원 번호`·변수 `{"거래처명" => 스케줄 거래처명, "보류사유" => 이력에 남긴 사유, "url" => "badeuldon.kr/app/recurring_invoices/<id>"}`.
6. **이미 sent인 이력** → `:duplicate`(대역 호출 0건).
7. **스케줄 삭제됨**(이력의 `recurring_invoice_id`가 가리키는 행 삭제 — 외래 키 없음) → `:skipped`·`error_code "SCHEDULE_REMOVED"`(호출 0건).
8. **번호 없음**(회원 `phone` nil) → `:skipped`·`"NO_PHONE"`.
9. **템플릿 미등록**: `FakeSolapiClient.new(raise_on: { "noti_recurring_held" => Solapi::ApiError.new(status: nil, code: "MISSING_TEMPLATE", message: "…") })` → `:skipped`·`"NO_TEMPLATE"`.
10. **같은 번호 거부**: `raise_on`에 RateLimit용 `Solapi::ApiError`(status 400·`rate_limited?`가 true가 되는 코드 — `app/services/solapi/api_error.rb`의 조건을 읽고 기존 테스트의 RateLimit 만드는 방식을 따른다) → 이력이 `failed`+오류 코드로 기록되고 `Solapi::ApiError::RateLimit`이 재상승 → 대역을 성공으로 바꿔 다시 `call` → **같은 행**이 `sent`·오류 필드 nil(대상 이력 1행 불변).
11. **확정 실패(거부 아님)** → `:failed`(예외 재상승 없음)·이력 `failed`.

### HeldNotifyJob
12. 재시도 선언을 **동작으로** 확인한다 — RateLimit(`rate_limited?` true)을 던지는 대역으로 `perform_now` → 재시도가 `wait: 70.seconds`로 enqueue, TIMEOUT(`retryable?` true·`rate_limited?` false) → `wait: 30.seconds`로 enqueue(각 attempts 4). ActiveJob은 **나중(아래)에 선언된 `retry_on`이 먼저 매칭**되므로 선언은 일반 30초가 위·RateLimit 70초가 아래여야 한다(`Reminders::DeliverJob`과 같은 배치 — 초안 지시서는 순서를 반대로 적어 Tester B가 앱 결함으로 잡았고 정정됨). `discard_on ActiveRecord::RecordNotFound` 확인·서비스만 호출(대역으로 발송 성공·이력 sent).

### MessageLog 모델
13. `single_subject`: ① invoice만·ticket만·recurring_invoice만 유효 ② 둘 이상 동시 지정 무효 ③ 셋 다 비워도 무효 ④ `digest: true`는 셋 다 비어도 유효 ⑤ 기존 청구·티켓·다이제스트 행 회귀 없음(기존 `message_log_test.rb`·`message_log_digest_index_test.rb` 통과 유지).

## 반환
압축 보고(같은 내용을 `_workspace/parallel/T2/07_test_report.md`에 기록):
- 작성·갱신 테스트 이름 목록 / 실행 결과(통과·실패 건수 — 실패 시 이름·핵심 스택 30줄 이내) / `BUG` 보고 / 테스트로 확정하지 못한 것
