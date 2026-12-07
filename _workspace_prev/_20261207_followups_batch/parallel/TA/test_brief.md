# Tester A 지시서 — T1(§7 78·Q41) + T4(§7 82·Q43) 테스트

## 공통 제약(필수)
- **앱 코드(`app/`·`config/`·`db/`·`lib/`) 수정 금지** — 테스트 파일만 작성·수정한다. 앱 결함으로 보이면 고치지 말고 `BUG(파일:라인·현상)`으로 보고한다.
- 소유권(이 테스트 파일만): `test/services/reminders/send_service_test.rb`, `test/services/reminders/dispatch_service_test.rb`, `test/jobs/reminders/deliver_job_test.rb`, `test/services/reminders/prenotice_service_test.rb`, `test/jobs/reminders/prenotice_job_test.rb`, 신규 `test/services/reminders/due_soon_group_service_test.rb`, 신규 `test/jobs/reminders/due_soon_group_job_test.rb`, 신규 `test/helpers/app/reminders_helper_test.rb`(헬퍼 테스트 디렉터리 관례가 없으면 `test/services/reminders/due_soon_group_service_test.rb` 안에서 `App::RemindersHelper::TEMPLATE_LABELS`를 직접 단언)
- 다른 Tester 2명이 `test/services/recurring_invoices/*`·`test/jobs/recurring_invoices/*`·`test/models/message_log_test.rb`(B), `test/services/tickets/*`·`test/controllers/app/*tickets*`·`test/controllers/app/recurring_invoices_controller_test.rb`·`test/models/ticket*_test.rb`·`test/services/noti/*`·`test/jobs/noti/*`·`test/parallel_batch_3s_regression_test.rb`(C)을 동시에 작업 중 — 그 파일은 손대지 않는다.
- **외부 API 실호출 금지**: 솔라피 호출은 반드시 기존 대역(`FakeSolapiClient` + `with_solapi_client(@fake)`)으로 감싼다. 이 Mac의 test 환경은 운영 credentials를 읽으므로 stub 없는 발송 경로 테스트는 절대 실행하지 않는다. 임시 `perform_now` 디버깅도 `with_solapi_client` 안에서만.
- 테스트 안전 규칙: 전역 카운트 단언 금지(`MessageLog.count` 등 — 반드시 대상 청구·회원으로 한정), 픽스처에 고정 미래 날짜 금지(날짜는 `travel_to` 블록 안에서 상대로 만든다), 시각은 기존 상수(`TUESDAY_2PM` 등)·`travel_to` 사용, 스페이스 2칸.
- git 명령으로 워크트리 파일을 쓰거나 되돌리지 않는다(`git checkout`·`restore`·`stash` 금지). `git diff` 읽기만.
- `PRD.md` 전문 읽기 금지 — 233행(NOTI-1)·501행(Q38)·504행(Q41)·506행(Q43)만 부분 읽기.
- 구현 참고: `_workspace/parallel/T1/spec.md`·`03_implementation.md`, `_workspace/parallel/T4/spec.md`·`03_implementation.md`. 리뷰 노트: T1은 후속 회원 알림이 **별도 잡 enqueue**(`NotifyUserService(wait:)` → `DeliverJob.set(wait:)`)로 바뀌었다 — 같은 자리에서 `recipient_role: :user` 이력이 바로 생기지 않는다.

## 실행 명령어(이것만 — 전체 테스트·`bin/ci` 금지)
```bash
bin/rubocop test/services/reminders/ test/jobs/reminders/
bin/rails test test/services/reminders/ test/jobs/reminders/
```

## 작성·갱신할 테스트

### T1 — 발송 성공 이력 보호(Q41)
1. **핵심 회귀(§7 78)**: 자동 `promise_overdue` 채무자 발송은 성공하고, 뒤따르는 회원 알림(`noti_promise_unkept`)이 같은 번호 한도로 거부(RateLimit `Solapi::ApiError`, `rate_limited?` true)되는 경우 → ① 채무자 이력(`promise_overdue`, recipient_role debtor)이 **`sent`로 남는다**(`sent_at`·`provider_message_id` 유지) ② 청구의 시퀀스 종결(`sequence_finished?`)은 유지 ③ 회원 알림 이력은 `failed`+오류 코드로 남고 ④ 거부된 회원 알림 잡을 다시 수행하면(대역이 성공 응답) 같은 키(청구·`noti_promise_unkept`·user)의 **`sent` 행이 1행 추가**된다(총 2행 — 앞선 `failed` 행은 시도 기록으로 그대로, 새 `sent` 행의 `error_code`·`error_message`는 nil). 회원 이벤트 알림은 `SendService#claim_log`·`NotifyUserService` 주석의 기존 규칙("이벤트마다 새 이력", PRD Q41)대로 시도마다 새 행이고, 행 재사용은 채무자 향 예정 슬롯 경로에만 적용된다 — 초안의 "같은 행이 sent로 바뀌고"는 오기였다(Tester A 지적으로 정정). ⑤ 그동안 채무자 이력(`promise_overdue`·debtor·`sent`)은 처음부터 끝까지 불변(`sent_at`·`provider_message_id`)이고 대역의 `promise_overdue` 호출은 정확히 1회.
   - 방법: 대역을 템플릿 키별로 동작을 바꾸는 익명 클래스/오브젝트로 만들어 `with_solapi_client`에 넣는다(예: `noti_promise_unkept`만 첫 호출에 RateLimit을 던지고 이후엔 성공). 후속 잡은 `perform_enqueued_jobs`(인자 없이 — `wait: 0` 잡은 수행된다) 또는 `assert_enqueued_with(job: DeliverJob, args: [ invoice.id, "noti_promise_unkept", "user", "auto", nil ])` 뒤 직접 수행.
   - 기존 실패 테스트 `send_service_test.rb` "auto promise_overdue 성공은 종결과 약속 미이행 U1 통보를 동반한다 (REM-13·NOTI-1)"(985행 부근)를 이 동작(잡 enqueue → 수행 뒤 이력)에 맞게 갱신한다. `dispatch_service_test.rb` "약속 도과 재요청 발송 성공 시 종결과 U1 통보가 동반된다"는 현재 통과하지만 우연히 통과하는지 확인해 의미 있는 단언(enqueue된 잡 인자까지)으로 다진다.
2. `skip!`이 앞서 남은 `error_message`를 비운다: 같은 단계 이력을 `failed`+`error_message`로 만들어 둔 뒤 가드에 걸리는 실행(예: 상한 도달·종결 상태에서 `skip!` 경로) → `skipped`·`error_code`는 사유·`error_message`는 nil.
3. 간격 예약(Q41 ③): `DispatchService.new.call`에서 같은 회원의 `promise_overdue` 청구 2건(회원 번호 = 거래처 번호 조건 1건, 다른 번호 조건 1건) → enqueue되는 `DeliverJob`의 6번째 인자(`follow_up_at`, ISO8601 문자열)가 `promise_overdue`에만 있고(다른 템플릿은 nil) 회원·채무자 번호가 같으면 [채무자 슬롯, 회원 슬롯] 순서로 20초 간격, 다르면 회원 번호 카운터 기준 0·20초.
4. `DeliverJob`이 6번째 인자(ISO8601 문자열)를 파싱해 전달한다(문자열·Time·nil 3가지 모두 깨지지 않음).

### T4 — 만기 임박 묶음(Q43)
대역 `FakeSolapiClient.new(template_ids: { "noti_due_soon_group" => "KA_TEST_GROUP" })`가 "등록됨"을 뜻한다(기본 `{}` = 미등록). `PrenoticeService.new(client: @fake)` + `with_solapi_client(@fake)`로 돌린다.
1. **미등록**: 같은 회원·같은 만기일 청구 2건 → 기존처럼 `noti_due_soon` 청구별 2통(묶음 잡 없음).
2. **등록 + 2건 이상**: 같은 회원·같은 만기일 2건 → `Reminders::DueSoonGroupJob`이 **1건만** enqueue되고(`perform_enqueued_jobs` 뒤) 묶음 서비스가 호출된다 — 청구별 `noti_due_soon`은 발송되지 않는다. 같은 회원의 다른 만기일 1건은 기존 청구별 1통.
3. **서비스 변수·이력**: 변수가 정확히 `{"만기일" => "12월 8일(화)" 식(M월 D일(요)), "건수" => "2", "거래처수" => 거래처 수, "금액" => 두 청구 총액 합계(천단위 쉼표), "url" => "badeuldon.kr/app"}`이고, 이력이 **기준 청구(id가 가장 작은 청구)에 1행**(recipient_role user·template_key `noti_due_soon_group`·scheduled_at = 당일 09시·`sent`)으로 남는다.
4. **회원 간 간섭 없음(치명 결함 회귀)**: 다른 회원·다른 청구에 같은 날짜 키의 `noti_due_soon_group` `sent` 이력을 미리 만들어 둔 뒤 이 회원의 묶음을 발송 → `:sent`(발송 호출 1회). 같은 묶음을 다시 실행하면 `:duplicate`(추가 발송 호출 없음).
5. **거부 뒤 재시도**: RateLimit을 던지는 대역 → 같은 이력 행이 `failed`+오류로 기록되고 `Solapi::ApiError::RateLimit`이 재상승한다 → 대역을 성공으로 바꿔 다시 실행 → 같은 행이 `sent`로 바뀌고 오류 필드가 nil(행 수 불변).
5b. **모호 실패 뒤 재시도(리뷰 반영)**: TIMEOUT 등 `retryable?`가 true인 `Solapi::ApiError`(`app/services/solapi/api_error.rb`의 조건을 읽고 기존 reminders 테스트의 TIMEOUT 만드는 방식을 따른다) → 같은 행이 `failed`로 기록된 뒤 예외가 재상승하고, 대역을 성공으로 바꿔 다시 실행 → 같은 행이 `sent`·오류 필드 nil(이중 발송 없음·행 수 불변). `retryable?` false인 확정 실패(HTTP_400 등)는 재상승 없이 `:failed`.
6. `NO_PHONE`(번호 없는 회원) → `skipped`+`NO_PHONE`. 템플릿 키가 대역에서 사라진 채 실행 → `skipped`+`NO_TEMPLATE`.
7. 잡: **동작으로** 확인한다 — RateLimit(`rate_limited?` true)을 던지는 대역으로 `perform_now` → 재시도가 `wait: 70.seconds`로 enqueue, TIMEOUT(`retryable?` true·`rate_limited?` false) → `wait: 30.seconds`로 enqueue(각 attempts 4). ActiveJob은 **나중(아래)에 선언된 `retry_on`이 먼저 매칭**되므로 선언은 일반 30초가 위·RateLimit 70초가 아래여야 한다(`Reminders::DeliverJob`과 같은 배치 — 초안 지시서의 순서 설명은 틀렸었고 정정됨). 서비스만 호출·`discard_on ActiveRecord::RecordNotFound`도 확인.
8. 헬퍼: `message_template_label("noti_due_soon_group")` == "만기 임박 알림(묶음)".

## 반환
압축 보고(같은 내용을 `_workspace/parallel/T1/07_test_report.md`·`_workspace/parallel/T4/07_test_report.md`에 기록):
- 작성·갱신 테스트 이름 목록 / 실행 결과(통과·실패 건수 — 실패 시 이름·핵심 스택 30줄 이내) / `BUG` 보고 / 테스트로 확정하지 못한 것
