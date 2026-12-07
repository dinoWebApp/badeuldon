# TA 테스트 보고서(발송·약속·입금: T0 라벨·A1·A2) — 2026-12-07

## 결과 요약

- **추가 테스트 30건 · 갱신 4건 · 삭제 0건**
- **BUG(앱 코드 결함): 없음** — 실패한 기존 단언은 전부 Q45~Q48 기준 변경에 따른 것(아래 갱신 사유)이며, 새로 추가한 테스트는 전부 앱 현재 동작과 일치해 통과했다.
- 외부 API 실호출 0건(FakeSolapiClient 주입·`with_solapi_client` 방어선·`assert_enqueued_with`만 사용). 전역 카운트 단언 없음(자기 레코드 스코프만). 고정 미래 날짜 없음(`travel_to`만).

## 파일별 실행 결과(`bin/rails test <파일>`)

| 파일 | runs | failures |
|:--|:--|:--|
| test/models/promise_test.rb | 25 | 0 |
| test/services/promises/register_service_test.rb | 31 | 0 |
| test/services/payments/record_service_test.rb | 9 | 0 |
| test/controllers/app/payments_reminders_test.rb | 6 | 0 |
| test/controllers/app/dashboards_controller_test.rb | 22 | 0 |
| test/services/reminders/dispatch_service_test.rb | 38 | 0 |
| test/services/reminders/send_service_test.rb | 57 | 0 |
| test/services/reminders/prenotice_service_test.rb | 17 | 0 |
| test/services/reminders/send_schedule_test.rb | 10 | 0 |
| test/controllers/app/invoices_reminders_test.rb | 42 | 0 |
| test/controllers/viewer_promises_test.rb | 18 | 0 |
| test/system/viewer_promise_test.rb | 2 | 0 |

합계 285 runs / 0 failures. 12파일 `bin/rubocop` 0위반.

참고: 12파일 일괄 1회 실행에서 SQLite `BusyException`(동시 실행 부하 플레이크) 93건이 나왔으나, 2분할 재실행에서 전부 통과해 환경 플레이크로 분류(코드 결함 아님).

## 갱신한 기존 단언(사유)

1. `test/models/promise_test.rb` — "금요일 접수는 당일 금요일" → Q48 금·토·일은 다음 주 금요일. 목요일 경계·`this_week_target_date` 요일 매트릭스 신규 추가(아래 추가에 포함).
2. `send_service_test.rb` — "auto final_d14 성공 시에만 종결" → Q46 수동도 같은 훅으로 종결.
3. `send_service_test.rb` — "수동 상한 6통째" 테스트의 5통 조합에서 `final_d14` 제외: Q46 수동 final_d14 발송이 종결을 동반해 이후 단계가 CAP_REACHED가 아닌 FINISHED로 막히므로, 상한 경계 검증은 종결이 일어나지 않는 조합(issue_notice 2·confirm_d1·requeue_d7·promise_d1)으로 교체. 검증 목적(수동 총량 5통 도달 → 6통째 CAP_REACHED)은 유지.
4. `send_service_test.rb` — "noti_promise this_week는 이번 주 내로 치환" → Q48 치환 폐기, U1 향도 실제 날짜(11월 13일(금)).

## 추가한 테스트(Rule ID별)

- **Q45**(register_service_test 7건): paid_report→date_selected 해제+noti_promise 인큐 / →this_week 해제 / 회신 뒤 문의가 있어도 회신 이력 전체 판정으로 해제 / paid_report 2연속 접수(보류 시각 불변) 뒤 해제 / 회신 없던 보류(문의만)는 유지 / U1 직접 보류(REM-7)는 paid_report·약속 후에도 유지·시각 불변 / 거래처 단위 보류 겹침 시 유지. dashboards_controller_test 1건: 마감 대기는 paid_report만 있는 청구만 담고 약속으로 대체된 청구는 제외.
- **Q47**(payments_reminders_test 2건·record_service_test 2건): 과다입금 마감 → paid_thanks 인큐 없음+플래시 "초과분이 있어 이번 마감에서는 감사 안내는 보내지 않습니다" / 정확한 전액 마감 → paid_thanks 인큐(기존 유지) / 부분입금 → partial_paid 인큐(기존 유지).
- **Q48**(promise_test 2건·viewer_promises_test 3건·viewer_promise_test(시스템) 1건): `this_week_target_date` 요일 매트릭스(월~목 이번 주 금·금토일 다음 주 금) / 월요일 뷰어 "이번 주 내에 입금할게요"+"금요일(2026-10-16)까지 입금하기로 약속됩니다" / 금요일 뷰어 "다음 주까지 입금할게요"+"다음 주 금요일(2026-10-23)까지…" / 422 재렌더에서도 라벨·안내 유지 / 시스템: 금요일 무가입 여정 → 약속일 다음 주 금요일 저장.
- **Q46**(send_service_test 1건·dispatch_service_test 5건·invoices_reminders_test 3건): 수동 promise_overdue → 종결·noti_promise_unkept 인큐 없음(자동은 기존 테스트 유지) / `last_step_sent?` 기본·약속 트랙 판정(이전 약속의 도과 발송은 새 약속에 미인정 — §7 58) / `manual_step_key` 마지막 단계 발송 후 nil(자동·수동·약속 트랙) / 스캔이 종결 마킹 누락 청구를 `finish_sequence!`로 맞추고 재발송 0건 / 재약속 청구는 스캔에서 종결되지 않는 역보호 / 종결 청구 재약속 후 재개 스캔 정상 발송 / 상세 화면 버튼 없음·종결 문구, remind 직접 요청 303+안내+발송 0건, 미발송 청구 버튼 유지.
- **Q49**(send_service_test 1건): noti_prenotice 변수 `발송시각`("오후 2시" — SendSchedule 산정)·`안내종류`(template_label) 포함, 대상 단계 없으면 둘 다 "".
- **T0**(send_schedule_test 2건): `hour_label` 오전 9시·오후 2시·오전 9시 30분·오전 12시·오후 12시 경계.

## 보고만 하는 항목

- `dash_action_send_time_label`(base_helper) 기존 커버 테스트가 없어 `test/helpers` 추가는 하지 않았음(지시서 기준). 위임 대상 `SendSchedule.hour_label`은 신규 T0 테스트로 고정 — 위임 출력("오늘 …")은 불변 구조라 회귀 위험 낮음.
- 소유 목록의 `test/queries/dashboards/*`·`test/helpers/app/invoices_helper_test.rb`: 기존 파일이 Q45~Q49와 무관해 무변경(마감 대기 판정은 dashboards_controller_test에서 통합 검증).

## 소유 파일 외 수정

없음. 앱 코드 수정 없음.

## 전체 CI 뒤 추가 갱신 2건·추가 2건(Q48 — 대시보드 쿼리 테스트, 2026-12-07 17:00 bin/ci 반영)

- `test/queries/dashboards/todays_sends_query_test.rb` — "this_week kind 약속도 약속 트랙 후보가 된다" 갱신: 접수일 금요일→목요일 2026-11-12, 단언 `Date.new(2026, 11, 13)`(Q48 — 금·토·일 접수는 다음 주 금요일이라 금요일 당일 접수로 당일 약속 불가). 신규 1건: 금요일 접수 this_week는 약속일 11-20이라 `TodaysSendsQuery` 제외.
- `test/queries/dashboards/promises_due_today_query_test.rb` — "this_week 약속도 약속일(금요일)이 오늘이면 대상…" 갱신: this_week 접수를 월요일 11-09 travel 블록으로 분리(약속일 11-13), 금요일 블록에서 paid_report·inquiry 생성 후 질의. 신규 1건: 금요일 접수 this_week는 약속일 11-20이라 `PromisesDueTodayQuery` 제외.

### 재검증 결과

- `bin/rails test test/queries/dashboards/` — 30 runs / 0 failures
- 소유 나머지 파일 재실행(2분할) — 132 runs / 0 failures, 153 runs / 0 failures (합계 315 runs / 0 failures)
- `bin/rubocop` 갱신 2파일 0위반
