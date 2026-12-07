# T1 리뷰 — 알림 엔진 (Q37·Q38)

- Reviewer: badeuldon-reviewer-lite (읽기 전용 — 파일 수정 없음)
- 리뷰 범위: `_workspace/parallel/T1/03_implementation.md`의 8개 프로덕션 파일 + 6개 테스트 파일 + `git status` T1 범위 대조
- 검증: 소유 테스트 실행(`bin/rails test test/services/reminders test/jobs/reminders test/services/solapi`) — **155 runs, 802 assertions, 0 failures, 0 errors** (stub 경로만 — 솔라피 실호출 없음)
- 외부 정합 확인: `DATE_BOUND_PASSED` 라벨이 `App::RemindersHelper::SKIP_REASON_LABELS`에 이미 존재(구현 보고서 확인 필요 사항 2 해소), `invoices_reminders_test.rb`·`reminder_actions_service_test.rb`는 이미 `perform_enqueued_jobs`로 감싸짐(확인 필요 사항 1 해소)

## status: CHANGES_REQUESTED

BLOCKER 0 · CRITICAL 2 · WARNING 3

두 CRITICAL은 공통 원인이 하나다 — **DATE_BOUND_KEYS의 기준일 판정이 DispatchService(스캔·산정)에만 존재하고 실제 발송 실행기인 SendService에는 없다**. 스캔이 enqueue한 발송은 (a) REM-3 창 밖 재예약 슬롯, (b) 재약속으로 갈라진 이전 트랙의 예약 슬롯으로 실행될 수 있고, 두 경로 모두 기준일과 어긋난 날에 "(내일)"/"어제가" 문구를 내보낸다. Q37이 오늘(2026-12-02) 결정된 이유 자체가 이 거짓 문구 운영 사고(11-30·12-02)라서 CRITICAL로 분류한다.

---

## CRITICAL

### C-1. Q37 우회 — 창 밖 재예약 경로로 DATE_BOUND 단계가 하루 늦게 거짓 문구로 발송된다
- 위치: `/Users/gimgeonjun/products/badeuldon/app/services/reminders/send_service.rb:45`(`return reschedule! if debtor? && outside_window?`) 및 동 파일 전체 — `DATE_BOUND`·nominal 참조 0건(grep 확인)
- 재현 경로: 14시 스캔이 nominal 당일(invoice_notice = due-1 등)의 단계를 정상 enqueue → 실행 시점(14:00+지연)에 회원 허용 창이 닫혀 있으면(`remind_end_hour ≤ 14`·비허용 요일 — REM-3 세부 지정 UI 사용자, 11-26 운영 노트의 "시작 09시 좁은 창 회원") `reschedule!`가 다음 허용 슬롯(보통 다음 날 09:00)에 pending 슬롯+잡을 남긴다 → 다음 날 09시 `DeliverJob` → `SendService#call`은 기준일 검증 없이 `deliver!` → "(내일)" 문구가 만기 당일·그 이후에 나간다. `DATE_BOUND_PASSED` 기록도 없다(P4 이력과 Q37 "사유를 이력에 남긴다" 모두 미충족).
- 근거: PRD Q37 — "기준일(전날·다음 날) 문구가 박힌 단계(invoice_notice·promise_d1·confirm_d1)는 기준일 당일에만 발송하고, 한 번이라도 늦으면 보내지 않고 사유를 이력에 남긴다". T1 구현은 스캔 레벨(`dispatch_step`·`step_due_today?`)만 막았을 뿐 실행 레벨은 막지 않았다. 대시보드·사전통보는 `SendSchedule`로 이 이월을 알고 카드·통보에서 빼므로, "화면은 안내하는데 발송은 늦게 나가는" 모순 상태가 된다. 수동 재예약 경로도 동일(Q11 전날만 선택으로 버튼을 걸어도 20시 접수분이 다음 날 09시에 발송되면 같은 거짓 문구).
- 권고 수정: `SendService`가 `DATE_BOUND_KEYS`(auto 시퀀스 한정) 발송·재예약 직전에 nominal 정합을 재검증한다 — invoice_notice → `invoice.due_on - 1 == Date.current`, confirm 계열 → `invoice.due_on + 1 == Date.current`, promise_d1 → `latest_promise.promised_on - 1 == Date.current`. 어긋나면 `reschedule!`/`deliver!` 대신 `skip!(log, "DATE_BOUND_PASSED")`. DispatchService에 상수가 이미 있으니 그 키 집합을 단일 출처로 쓴다. 이 가드는 C-2의 두 증상도 함께 제거한다(아래 참조).

### C-2. 재약속 × 이전 트랙 예약 슬롯 — promise 단계 이중 발송 + 거짓 문구 + 상한 2통 소진
- 위치: `/Users/gimgeonjun/products/badeuldon/app/services/reminders/send_service.rb:97-115`(`find_existing_log`은 `created_since` 필터, `find_pending_slot`은 필터 없음), `:121-128`(`step_sent?`의 since가 `created_at` 기준), `/Users/gimgeonjun/products/badeuldon/app/services/reminders/dispatch_service.rb:221-232`
- 재현 경로: ① 약속 P1(수요일 예정)의 promise_d1이 화 14시 스캔에서 창 밖 재예약 → pending 슬롯(화 14:00 생성·수 09:00 예약). ② 수 07:00 채무자가 재약속 P2(금요일 예정). ③ 수 09:00 옛 슬롯 실행: `find_existing_log`은 `created_since(P2.created_at)`이라 옛 슬롯을 못 보지만 `find_pending_slot`은 필터가 없어 옛 슬롯을 그대로 실행 → 약속일 변수는 P2 기준이라 "내일 금요일" 문구가 수요일에 나간다(거짓). ④ 발송 행의 `created_at`은 화요일이라 `step_sent?(since: P2.created_at)`가 false로 남음 → 목 14시 스캔이 promise_d1을 다시 발송(이중). promise_d1은 `SEQUENCE_TEMPLATE_KEYS`라 PLAN-3 상한 5통 중 2통 소진.
- 근거: §7 58·spec 항목 4의 "최신 약속 created_at 이후 이력만 인정"은 구현대로 따랐지만, created_at 기준 필터와 무필터 슬롯 재사용의 조합이 새로운 구멍을 만들었다. 재약속이 재예약 슬롯 실행 창(14시~다음 09시) 안에 들어오면 발동한다 — 좁은 창 회원에게 실제로 일어나는 조합이다.
- 권고 수정: C-1의 nominal 가드만으로 ③이 `DATE_BOUND_PASSED` skip으로 바뀌어 이중·거짓이 모두 제거된다(목요일 정상 1통만 발송). 보완 대안 — `step_sent?`/`find_existing_log`의 since 기준을 `created_at` 대신 `sent_at`으로, 또는 `find_pending_slot`이 최신 약속 이전에 생성된 약속 트랙 슬롯을 재사용하지 않고 skipped 마킹 후 새 이력으로 진행.

---

## WARNING

### W-1. PrenoticeService의 부분 실패 격리 경로가 도달 불가능한 죽은 코드다 (지시서 §7 64 패턴 미작동 — 동작 목적은 우회 달성)
- 위치: `/Users/gimgeonjun/products/badeuldon/app/services/reminders/prenotice_service.rb:74-84`(`deliver_notice`의 `rescue Solapi::ApiError` → `failures` → `PartialFailureError`), `:37`(raise), `/Users/gimgeonjun/products/badeuldon/app/jobs/reminders/prenotice_job.rb:9-10`(retry_on 2종), `/Users/gimgeonjun/products/badeuldon/test/services/reminders/prenotice_service_test.rb:405-444`
- 내용: `deliver_notice`가 `wait:`에 항상 Duration(최소 `0.seconds`)을 넘기므로 `NotifyUserService#call`은 항상 enqueue 경로를 타고(프로세스 내 API 호출 없음) `rescue`·`failures`·`PartialFailureError`·PrenoticeJob의 retry_on 2종은 프로덕션에서 절대 실행되지 않는다. 테스트는 `NotifyUserService` 싱글턴을 몽키 패치해야만 이 경로에 도달한다 — 실제 불가능한 실패를 검증하는 테스트다. Q38의 목적("대상별 오류 격리로 잡이 끝까지 돈다")은 대상별 DeliverJob이 각자 `retry_on`으로 재시도하는 구조로 사실상 달성됐고(격리는 오히려 촘촘해짐), 무한 재시도·이중 발송 위험은 없다(초점 ④의 답: 없음 — 경로 자체가 작동하지 않음). 다만 지시서가 명시한 패턴과의 이탈이 구현 보고서에 "도달 불가"로 기록되지 않았고 죽은 코드·죽은 retry_on·몽키패치 테스트가 남는다.
- 권고: 둘 중 하나로 정리 — (a) 권장: enqueue 전용 구조를 확정하고 `rescue`·`failures`·`PartialFailureError`·PrenoticeJob retry_on 2종·몽키패치 테스트를 삭제, "격리는 DeliverJob 단위"를 헤더 주석·보고서에 명기. (b) 지시서 패턴(동기 발송+rescue+raise)으로 되돌림 — 이 경우 20초 분산 enqueue와 상충하므로 비권장. 오케스트레이터 확인 후 (a)로 진행.

### W-2. 수동 발송 선택이 Q37 DATE_BOUND 키(confirm 계열)를 기준일 외(due+2~+6)에 계속 선택한다 — 확인 요청
- 위치: `/Users/gimgeonjun/products/badeuldon/app/services/reminders/dispatch_service.rb:128-129`(`if due + 6 >= today then confirm_template_key(invoice)`)
- 내용: `confirm_d1` 문구는 "어제가 결제 예정일이었던"(ALIMTALK_TEMPLATES.md §2)로 날짜 고정인데, 수동 "지금 1통 보내기"는 due+2~+6에도 confirm 계열을 선택해 발송한다. Q11(11-10)은 invoice_notice·promise_d1만 전날 한정으로 고치고 confirm을 그대로 뒀고, Q37(12-02)은 confirm 계열을 DATE_BOUND에 넣었지만 수동 선택 규칙은 갱신하지 않았다. 지시서는 "충돌하지 않게 확인만 한다"였고 개발자는 "충돌 없음"으로 판정했으나 실제로는 정합 간격이 있다. 사용자가 능동적으로 누르는 발송이라 CRITICAL이 아닌 확인 요청으로 분류한다.
- 권고: 오케스트레이터 판단 — ① manual confirm 선택을 due+1 당일로 한정, due+2~+6은 nil(안내 flash)로(약속 트랙 "참인 템플릿 부재 창" 선례 준용) 또는 ② Q37을 자동 트랙 한정으로 PRD에 명시. 어느 쪽이든 PRD 기록이 먼저다.

### W-3. `today_at_9`이 초·마이크로초를 절단하지 않아 당일 재실행 멱등 주장이 실제로는 성립하지 않는다 (기존 결함 — T1 주석이 재진술)
- 위치: `/Users/gimgeonjun/products/badeuldon/app/services/reminders/prenotice_service.rb:115-117`(`Time.current.change(hour: ..., min: 0)` — sec/usec 유지). T1 변경분은 아니나(11-26 배치 산출), T1이 추가한 헤더 주석("재실행은 당일 09시(scheduled_at) 기준 멱등 흡수된다")와 Q38 지시서 전제("재실행은 scheduled_at(당일 09시) 기준으로 멱등")이 이 동작을 근거로 한다.
- 내용: 09:00:03 실행분의 scheduled_at은 09:00:03 — 몇 분 뒤 재실행( Solid Queue recurring 재기동 이중 발화 등)은 `today_at_9`이 달라져 `already_sent_today?`·`find_existing_log(scheduled_at:)` 모두 빗나가고, 앞 실행이 이미 sent면 U1 사전통보가 이중 발송될 수 있다. 테스트가 `travel_to` 정각으로만 돌아 드러나지 않는다.
- 권고: `today_at_9`을 `Time.current.change(hour: WINDOW_START_HOUR, min: 0, sec: 0, usec: 0)`로 절단(당일 어느 시점 재실행이든 같은 scheduled_at). T1 소유 파일 안의 한 줄 수정이라 이 배치에서 처리 가능.

---

## Rule ID 준수 매핑

| 규칙 | 판정 | 근거 |
|:---|:---|:---|
| Q38·NOTI-1 (같은 번호 20초 분산) | 준수 | DispatchService·PrenoticeService가 번호별 카운터 공유(숫자 정규화), `wait: 0·20·40초` enqueue 테스트 2종(dispatch 524행·prenotice 382행). 이미 sent인 대상은 카운터 소비 전 제외 — 정합 |
| Q38 (동일 번호 거부 70초·최대 3회 재시도) | 준수 | `rate_limited?` → `RateLimit` 서브클래스 승격 → `retry_on ... attempts: 4`(최초 1+재시도 3). wait proc이 실행 횟수 Integer만 받는 Rails 8.1 제약을 서브클래스 분기로 해결한 것은 정당한 판단(지시서의 람다 예시는 그대로면 동작하지 않았을 것). 70s/30s 분기·exception_executions를 잡 테스트가 직접 단언 |
| SEC-5 (pending 슬롯 유니크·claim 멱등) | 대체로 준수 — C-2가 예외 경로 | `wait:`·retry·RateLimit 재시도 아래에서도 claim→in_flight?→슬롯 우선 경로는 불변. scheduled_at 스칼라 전달(ISO8601)로 U1 당일 멱등 유지(deliver_job_test 171행). 유일한 구멍이 C-2(재약속 트랙) |
| Q37·REM-3 (DATE_BOUND 당일 한정) | 부분 준수 — C-1 | 스캔·`scheduled_today_keys`·`steps_due_today`·`restartable?`·대시보드 카드·사전통보가 같은 `step_due_today?`를 공유(이원화 없음·빠진 호출처 없음). `DATE_BOUND_PASSED` 이력당 1회·재실행 비중복 기록 테스트 확인. 실행 계층(SendService) 미검증이 C-1 |
| PLAN-3·Q28 (상한·수동 합산 우회 금지) | 준수 | 재약속 재발송분도 `SEQUENCE_TEMPLATE_KEYS`로 집계, `restartable?`·`scheduled_today_keys` 모두 cap 선행 검사. 우회 경로 없음 |
| §7 58 (재약속 재개) | 부분 준수 — C-2 | DispatchService·SendService의 since 판정·`restartable?` 종결 무시·테스트 3종(605·625·send_service 1154행)까지 지시서대로. created_at 기준의 슬롯 상호작용이 C-2 |
| 규약 §4 (의존 방향·잡 인자) | 준수 | 잡 인자 스칼라 5개(id·문자열·nil), Service→Job enqueue는 `reschedule!` 선례와 동일 패턴, Model 추가는 scope·상수(단일 출처). View·컨트롤러 미변경 |
| P4 (모든 발신은 기록) | 준수 — C-1에서만 미충족 | sent 시 잔존 error_code 비움(§7 65·테스트 1123행), DATE_BOUND_PASSED 1회 기록. C-1 경로(재예약 후 늦은 발송)만 사유 없이 발송 |

## Tester 중점 테스트 제안 (수정 후)

1. **C-1 회귀**: `remind_end_hour: 13` 회원의 invoice_notice nominal 당일 14시 스캔 → 다음 날 09시 슬롯 실행 단언은 `skipped DATE_BOUND_PASSED`이고 `@fake.calls`는 0이어야 한다. promise_d1·수동 재예약(20시 접수) 변형도 1건씩.
2. **C-2 회귀**: promise_d1 재예약 슬롯 존재 + 슬롯 실행 전 재약속 → 슬롯 실행은 skip, 새 트랙 nominal 당일에 정확히 1통. 이중 발송이면 실패해야 한다.
3. **W-3**: `travel_to("09:00:03")` 실행 → `travel_to("09:05:00")` 재실행 → U1 이력 1건(현재는 2건).
4. 기존 Q38 커버리지(간격 분산·RateLimit 재시도·error_code 비움·DATE_BOUND_PASSED 1회)는 유지된 채로.
