# TA — 테스트 지시서(발송·약속·입금: T0 라벨·A1·A2) · tester-lite · 7-P

## Pipeline: Parallel · 소유권(이 테스트 파일들만 생성·수정)
`test/services/promises/register_service_test.rb`, `test/models/promise_test.rb`, `test/controllers/viewer_promises_test.rb`,
`test/system/viewer_promise_test.rb`, `test/services/payments/*`, `test/controllers/app/payments_reminders_test.rb`,
`test/controllers/app/dashboards_controller_test.rb`, `test/queries/dashboards/*`, `test/services/reminders/dispatch_service_test.rb`,
`test/services/reminders/send_service_test.rb`, `test/services/reminders/prenotice_service_test.rb`,
`test/controllers/app/invoices_reminders_test.rb`, `test/system/app_invoice_reminders_test.rb`,
`test/helpers/app/invoices_helper_test.rb`, `test/services/reminders/send_schedule_test.rb`(신규 또는 기존)

**앱 코드(app/**)는 수정하지 않는다** — 결함을 발견하면 앱 코드를 고치지 말고 `BUG` 항목으로 보고한다(오케스트레이터가 수정을 위임한다).
**다른 Tester(TB·TC)와 테스트 파일이 겹치지 않는다** — 목록 밖 테스트 파일은 손대지 않는다(특히 `landing_controller_test.rb`·`tools`·`exports`·`billings`·`admin/orders`·`layouts`).

## 공통 제약
- git 명령으로 워크트리 파일을 쓰거나 되돌리지 않는다. 문서·`.zcode/progress.json`·`config/credentials.yml.enc` 수정 금지.
- **솔라피 실호출 금지**: 발송 경로 테스트는 반드시 기존 stub(`with_solapi_client(fake)`·`FakeSolapiClient` 등 `test/test_helpers/solapi_stubbing.rb`) 또는 인큐 단언(`assert_enqueued_with`)으로만 한다. 임의의 실 호출 테스트를 만들지 않는다.
- 전역 카운트 단언 금지(동시 실행 커밋 행 혼입) — 자기가 만든 레코드 id 스코프로만 센다. 픽스처에 고정 미래 날짜 금지 — 날짜는 `travel_to`·ERB 상대값. 수신 거부 마킹은 `mark_refused` 헬퍼.
- 자기 테스트 파일만 실행한다(전체 `bin/rails test` 금지). 로그는 통과/실패 건수와 실패 스택 30~50줄만. 같은 오류 2회 연속 실패 시 `BLOCKED`.
- 보고: `_workspace/parallel/TA/07_test_report.md` — 추가·갱신·삭제한 테스트 수, 최종 실행 결과(파일별 runs/failures), 발견한 앱 결함(BUG 목록).

## 1. 기존 단언 갱신(동작이 바뀐 것 — 새 기준으로 재작성)
- `test/models/promise_test.rb:28` 부근 금요일 당일 산정 → Q48 기준.
- `test/services/reminders/send_service_test.rb` 3건: "이번 주 내" 치환(Q48 — 실제 날짜) / "auto final_d14만 종결"(Q46 — 수동도 종결) / "수동 상한 6통째"(Q46 — 수동 final_d14 뒤 종결).
- 그 외 실행해 보고 새 동작과 어긋나는 단언은 같은 파일 안에서 새 기준으로 고친다(고친 이유를 보고서에 한 줄씩).

## 2. 새로 추가할 테스트(Rule ID별 정상·경계·예외)
### Q45 — 새 날짜 약속이 입금 완료 회신을 대체(`register_service_test`·`dashboards_controller_test`)
1. `paid_report` 접수 → 보류됨 → 이어서 `date_selected` 약속 → `reminders_suspended_at` nil(해제)·`noti_promise` 인큐.
2. 같은 흐름을 `this_week` 약속으로도(해제).
3. 직전 응답이 paid_report가 아닌(약속·문의만 있던) 보류 중 청구에 새 약속 → 보류 유지. 단, 과거에 paid_report가 한 번이라도 있고 그 접수로 보류가 생긴 청구라면(이후 다른 응답이 더 왔어도) 해제된다 — 판정은 직전 응답이 아니라 **회신 이력 전체**를 상대로 보류 시각 창(회신 created_at −1초 ~ +5초)을 본다(리뷰 반영).
3-1. paid_report를 두 번 연속 접수(예: `travel_to`로 10초 간격)한 뒤 날짜 약속 → 보류 해제(두 번째 회신은 보류 시각을 다시 새기지 않으므로 종전엔 풀리지 않던 경우).
4. 회원이 직접 보류(`travel_to`로 10분 뒤 `touch(:reminders_suspended_at)`)한 청구에 새 약속 → 보류 유지(REM-7 보호). / 직접 보류 뒤 `paid_report`가 온 뒤(이미 보류라 시각 불변) 새 약속 → 보류 유지.
5. 거래처 단위 보류가 겹친 청구 → 해제 안 함.
6. 대시보드: paid_report만 있는 청구는 마감 대기 포함, paid_report 뒤 날짜 약속이 온 청구는 미포함.
### Q47 — 과다입금 마감은 감사 안내 없음(`payments_reminders_test` 또는 `test/services/payments/*`)
7. 잔액 초과 입금으로 마감 → `paid_thanks` 인큐 없음·플래시에 "감사 안내는 보내지 않습니다". / 정확히 맞는 전액 마감 → `paid_thanks` 인큐(기존 유지). / 부분입금 → `partial_paid`(기존 유지).
### Q48 — "이번 주" 약속 산정·버튼(`promise_test`·`viewer_promises_test`·`viewer_promise_test`)
8. `Promise.this_week_target_date`: 월~목 → 이본 주 금요일, 금·토·일 → 다음 주 금요일(`travel_to`로 요일별).
9. 뷰어 화면: 월요일 → "이번 주 내에 입금할게요" + "금요일(M월 D일)까지 입금하기로 약속됩니다"; 금요일 → "다음 주까지 입금할게요" + "다음 주 금요일(…)까지 …". 422 재렌더(유효하지 않은 응답)에서도 라벨·안내가 빈값이 아니다.
### Q46 — 마지막 단계 1회·발송 시 종결·수동 버튼 제외(`send_service_test`·`dispatch_service_test`·`invoices_reminders_test`)
10. 수동 `final_d14` 발송 성공 → `sequence_finished?` true·`noti_promise_unkept` 인큐 없음. 자동 `final_d14` → 종결(기존). 수동 `promise_overdue` → 종결·회원 알림 없음. 자동 `promise_overdue` → 종결 + 회원 알림 인큐(기존 유지).
11. `manual_step_key`: final_d14를 자동으로 보낸 청구 → nil / 수동으로 보낸 청구 → nil / 최신 약속의 promise_overdue를 보낸 청구 → nil / 미발송 청구 → 기존 키. 이전 약속에서 보낸 promise_overdue는 새 약속에 "보냄"이 아니다(§7 58 유지).
12. `DispatchService#call`: final_d14 발송·미종결 청구 → 스캔 뒤 종결 마킹·새 발송 0건. 최신 약속의 promise_overdue 발송·미종결 → 종결. **역보호**: 재약속 청구(과거에 final_d14를 보냈고 새 약속의 promise_d1·promise_overdue는 미발송)는 스캔에서 종결되지 않는다.
13. 컨트롤러: 마지막 단계를 보낸 청구의 상세 화면에 「지금 1통 보내기」 버튼 없음·"마지막 단계 안내까지 보냈습니다" 문구. 같은 청구에 `POST remind` 직접 요청 → 303 + 안내 문구 + 발송 0건. 미발송 청구는 버튼 있음(기존 유지).
14. 재개 충돌 없음: 종결 청구에 새 약속 → 「안내 다시 보내기」로 재개 → 스캔이 약속 트랙 스텝을 정상 발송(종결 재마킹으로 막히지 않음).
### Q49 — 사전 통보 변수(`send_service_test`·`prenotice_service_test`)
15. `noti_prenotice` 발송 변수에 `발송시각`(예: "오후 2시" — 회원 창·`SendSchedule` 기준)·`안내종류`(예: "입금 확인 안내") 포함. 대상 단계가 없으면 둘 다 빈 문자열.
### T0 라벨
16. `SendSchedule.hour_label`: 오전 9시 / 오후 2시 / 오전 9시 30분 / 오전 12시·오후 12시 경계. 기존 헬퍼(`dash_action_send_time_label`) 출력 불변은 기존 테스트로 확인(없으면 `test/helpers`에 추가하지 말고 보고만).
