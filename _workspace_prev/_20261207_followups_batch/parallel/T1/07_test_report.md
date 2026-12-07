# Tester A — T1 테스트 보고 (§7 78·Q41 발송 성공 이력 보호)

날짜: 2026-12-07 · 실행: `bin/rails test test/services/reminders/ test/jobs/reminders/` + `bin/rubocop` (지시서 명령어 준수 — 전체 테스트·bin/ci 미실행)

## 결과
- 153 runs, 853 assertions, **0 failures, 0 errors** (reminders 전체 — 기존 테스트 회귀 포함). 헬퍼 테스트 별도 2 runs 0 failures. rubocop 위반 0.

## 작성·갱신 테스트
- 갱신 `test/services/reminders/send_service_test.rb`
  - "auto promise_overdue 성공은 종결과 약속 미이행 U1 통보 잡 enqueue를 동반한다 (REM-13·NOTI-1·Q41)" — 985행 기존 테스트를 별도 잡 enqueue 동작으로 갱신(assert_enqueued_with args `[id, "noti_promise_unkept", "user", "auto", nil]`, 채무자 sent·provider id 유지, 이 시점 회원 이력 0행)
  - "뒤따르는 회원 알림 거부에도 채무자 sent 이력은 유지되고 거부 잡 재수행 시 회원 이력은 sent로 갱신된다 (§7 78·Q41)" — 신규 `OnceFailingFakeSolapiClient`(첫 noti_promise_unkept 호출만 RateLimit)로 ①채무자 sent 불변(id·sent_at·provider id) ②종결 유지 ③회원 failed+HTTP_400 ④재수행 시 sent 행 추가(총 2행 — failed는 시도 기록으로 잔존, sent 행 오류 필드 nil), promise_overdue 발송 호출 1회(재전송 없음). 조정자 회신(2026-12-07)에 따라 ④는 "시도마다 별도 행" 설계로 단언
  - "가드 skip은 앞서 남은 error_message를 비운다 (Q41)" — failed+error_message 행이 종결 skip 경로에서 skipped+FINISHED+error_message nil
- 갱신 `test/services/reminders/dispatch_service_test.rb`
  - "약속 도과 재요청 발송 성공 시 종결과 U1 통보가 동반된다 (REM-13·NOTI-1·Q41)" — 우연 통과를 enqueue 인자 단언으로 다짐(스캔 잡 args 6요소·회원 통보 잡 wait 0 별도 drain·u1 origin auto·scheduled_at nil)
  - 신규 "promise_overdue 스캔은 뒤따르는 회원 알림의 번호 슬롯을 6번째 인자로 예약한다 (Q41·Q38)" — 번호 같음 [채무자 0초·회원 20초]/[채무자 40초·회원 60초], 번호 다름 회원 슬롯 80초(ISO8601 6번째 인자)
  - 신규 "promise_overdue 외 단계의 enqueue에는 follow_up_at 인자가 없다 (Q41)"
- 갱신 `test/jobs/reminders/deliver_job_test.rb` — 신규 2건: 6번째 follow_up_at 문자열 인자 파싱→회원 알림 잡 wait≈20초 / Time·nil 인자 무오류(주의: promise_overdue 성공이 종결을 동반하므로 confirm_d1을 먼저 수행)

## BUG 보고
- 없음(조정자 회신으로 claim_log의 U1 이벤트 알림 "시도마다 별도 행"이 의도 설계임이 확정 — 지시서 ④ 오기, 테스트를 설계에 맞춤). DueSoonGroupJob retry_on 선언 순서 결함(T2 보고분)은 수정 후 70초/30초 동작 단언으로 통과 확인.

## 테스트로 확정하지 못한 것
- 운영 credentials의 solapi.template_ids에 "noti_due_soon_group" 실등록 시점(대역 template_ids로만 검증)
- Solid Queue 실제 70초 재시도 스케줄(테스트는 retry enqueue 지연까지만 검증)
