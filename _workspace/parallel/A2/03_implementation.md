# A2 구현 결과 — 발송 엔진(§7 50) + 알림톡 코드분(§7 39·26)

## 변경 파일 (화이트리스트 5개 전부)
- app/services/reminders/dispatch_service.rb
- app/services/reminders/send_service.rb
- app/controllers/concerns/reminders_context.rb
- app/controllers/app/invoices_controller.rb
- app/views/app/invoices/show.html.erb (309~347행 안내 버튼 행만)

## 핵심 변경
1. §7 50(Q46·REM-8/12/13)
   - DispatchService#last_step_sent? 공개 추가(기본 final_d14 / 약속 트랙은 최신 약속 이후 promise_overdue — §7 58 since 판정 재사용)
   - manual_step_key: 마지막 단계 발송분이면 nil(수동 보낼 단계 없음)
   - dispatch: 미종결 + 마지막 단계 이미 발송 → finish_sequence!로 종결 정합 후 skip(훅 밖 과거 이력 정합)
   - SendService#after_send_hook: debtor 한정으로 완화 — final_d14·promise_overdue는 origin 무관 종결, noti_promise_unkept U1 통보는 origin=auto에서만
   - reminders_context에 @last_step_sent 적재 / remind 액션: manual_template_key nil + last_step_sent → redirect_last_step_sent(303 안내)
   - show.html.erb: @last_step_sent 분기 — "마지막 단계 안내까지 보냈습니다" 한 줄 안내로 버튼 숨김
2. §7 39(Q49·NOTI-1·REM-11): noti_prenotice 변수에 "발송시각"(SendSchedule.send_at_for→hour_label)·"안내종류"(MessageLog.template_label) 추가 — prenotice_step_key는 steps_due_today.first 단일 출처
3. §7 26(Q48·PROMISE-4): promise_label "이번 주 내" 치환 폐기 — 항상 실제 날짜 format_date
   - 선행 T0 산출물(MessageLog.template_label·SendSchedule.hour_label/send_at_for) 확인 후 사용 — 신규 생성 없음

## 검증
- bin/rubocop(대상 4파일) 0건 · zeitwerk:check 통과 · ERB 구문 ok
- 지정 테스트 5파일: 159 runs, 967 assertions, 10 failures(아래 전부 예상 실패·환경 요인), 0 errors

## 예상 실패 (수정하지 않음 — Tester 인계)
- test/services/reminders/send_service_test.rb: "이번 주 내로 치환…" (Q48 치환 폐기 — 실제 날짜 반환)
- test/services/reminders/send_service_test.rb: "auto final_d14 성공 시에만 시퀀스가 종결된다" (Q46 — 수동도 종결로 변경)
- test/services/reminders/send_service_test.rb: "수동 상한 … 6통째 차단" (Q46 — 4번째 수동 final_d14가 시퀀스를 종결해 5번째 promise_d1이 FINISHED skip. 상한 로직 자체는 정상)
- test/system/app_invoice_reminders_test.rb 7건: 로그인 flash 타이밍 실패 — 개별 실행 시 통과 확인(예: "보류하면 재개…" 1 run 0 failures). 병렬 배치 부하로 인한 flaky, 본 태스크 변경과 무관

## 메모
- zeitwerk 1회 실패: app/services/promises/register_service.rb(A1 소유) 편집 중 구문 오류 — 20초 뒤 안정화 확인 후 재검증 통과. A1 파일은 건드리지 않음
- 솔라피 실호출 없음(테스트는 with_solapi_client stub 경로만)
