# T1 구현 결과 — §7 78 (Q41) 발송 성공 이력 보호·후속 회원 알림 별도 잡·회원 번호 슬롯 예약

## 변경 파일(화이트리스트 3개만)
- `app/services/reminders/send_service.rb`
  - (a) 생성자에 `follow_up_at: nil` 키워드 인자 추가·저장
  - (b) `call` — `deliver!` 결과가 `:sent`일 때만 `after_send_hook`을 rescue 바깥에서 실행
  - (c) `deliver!` — `:sent` 기록 직후의 `after_send_hook` 호출 삭제, 결함 주석 추가
  - (d) `skip!` — `error_message: nil` 명시(잔존 오류 문구 제거)
  - (e) `after_send_hook` promise_overdue 분기 — 회원 알림을 `Reminders::NotifyUserService` 동기 호출(`client:`)에서 `wait: follow_up_wait` 잡 enqueue로 전환, private `follow_up_wait`(예약 슬롯까지 지연, 과거면 0초) 추가
- `app/jobs/reminders/deliver_job.rb` — `perform` 6번째 위치 인자 `follow_up_at = nil`(ISO8601 문자열 파싱) 추가, SendService에 전달, 클래스 주석에 follow_up_at(선택) 설명 추가. 기존 4~5인자 호출부 호환 유지
- `app/services/reminders/dispatch_service.rb` — `FOLLOW_UP_NOTICE_STEP` 상수 추가, `dispatchable_invoices`에 `:user` includes(N+1 방지), `enqueue_send`이 회원 번호 슬롯을 예약해 `follow_up_at&.iso8601`를 잡 인자로 전달, private `reserve_follow_up_slot` 추가(promise_overdue만, delay > 0일 때만 절대 시각 예약)

## 검증 결과
- `bin/rubocop` (3파일): 3 files inspected, no offenses — 통과
- `bin/rails zeitwerk:check`: 통과("all is good")
- 지정 5개 테스트 파일: **97 runs, 550 assertions, 0 failures, 1 errors, 0 skips**
  - 예상 실패 1건(해당): `send_service_test.rb` "auto promise_overdue 성공은 종결과 약속 미이행 U1 통보를 동반한다" — ActiveRecord::RecordNotFound(recipient_role=:user 이력이 즉시 생기지 않음, line 998). 지시서의 예상 실패 목록과 동일한 동작 변화
  - `dispatch_service_test.rb`의 예상 실패 후보("약속 도과 재요청…")는 **통과**했다 — enqueue가 해당 테스트 문맥에서 인라인 수행돼 U1 이력이 생성되는 것으로 보임. 예상 외 실패는 없음
- 테스트 파일은 수정하지 않음. 전체 테스트·실호출 없음

## 우려 사항
- send_service_test 쪽 예상 실패는 enqueue 전환 후 `recipient_role: :user` 이력이 동기 생성되지 않아 생기는 것으로, Tester가 잡 수행(enqueued jobs 수행)을 검증에 반영해야 함
