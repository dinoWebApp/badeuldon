# T1 — 알림 엔진 (절약 Developer 지시서)

배치: 런칭 테스트 결함 일괄 수정(병렬·절약). 계획 `_workspace/01_plan.md`, 결정 기록 `PRD.md` **Q37·Q38**(필독). 관련 Rule: REM-3·REM-4·REM-11·REM-12·REM-13·NOTI-1·SEC-5.
목적: 런칭 테스트에서 3일 연속 재현된 **같은 번호 알림 유실**과 **하루 늦은 안내의 거짓 문구**, **09:00 잡 중단**, **재약속 뒤 재개 불가**를 고친다.

## 소유권 화이트리스트(이것만 수정)
`app/services/reminders/*`, `app/jobs/reminders/*`, `app/services/solapi/api_error.rb`·`client_service.rb`, `app/models/message_log.rb`(메서드 추가만), `test/services/reminders/*`, `test/jobs/reminders*`(해당 잡 테스트 파일), 신규 테스트 파일.
**건드리면 안 되는 것**: `app/models/invoice.rb`·`app/controllers/**`·`app/views/**`(T2 소유), `config/routes.rb`·`db/**`(T0 소유), 문서 3종.

## 현황(읽고 시작할 파일)
- `Reminders::DispatchService#scan`(161행 `DeliverJob.perform_later(invoice.id, template_key, "debtor")`)이 청구별로 같은 초에 발송 잡을 넣는다. `Reminders::PrenoticeService`도 `NotifyUserService`를 대상별로 바로 부른다.
- `Reminders::SendService#deliver!`(249~270행)는 `Solapi::ApiError`를 failed+error_code로 기록 후 `raise if e.retryable?`. `Solapi::ApiError::RETRYABLE_CODES = %w[TIMEOUT CONNECTION]`.
- `Reminders::DeliverJob`: `retry_on Solapi::ApiError, wait: 30.seconds, attempts: 3`.
- `Reminders::PrenoticeJob`: `retry_on` 없음.
- `DispatchService#steps_for`·`promise_steps`·`window_end(nominal_on) = nominal_on + 1일(주말 건너뜀)`·`step_sent?(invoice, key)`(청구+템플릿 키로 발송 이력 판정)·`restartable?`.

## 변경 항목
### 1. 같은 번호 발송 유실 (Q38 — §7 38·12·65)
- `Solapi::ApiError`에 `rate_limited?` 추가: HTTP_400이면서 메시지가 "동일 수신번호"(대소문자 무관 "rate"/"too many" 포함)로 **같은 번호 반복 거부**일 때 참. `RETRYABLE_CODES`는 그대로.
- `SendService#deliver!`: `raise if e.retryable? || e.rate_limited?` — 같은 번호 거부는 잡 계층에서 재시도한다(멱등은 이미 `claim_log`·pending 슬롯 유니크로 보장됨 — SEC-5).
- `DeliverJob`: 재시도 대기 `wait: ->(exec) { exec.error.respond_to?(:rate_limited?) && exec.error.rate_limited? ? 70.seconds : 30.seconds }`, `attempts: 4`.
- **발송 간격**: `DispatchService` 스캔과 `PrenoticeService`의 대상 루프에서 **받는 번호별로 묶어 n번째는 `wait: n * 20.seconds`**로 enqueue/실행한다(같은 번호 3통이 1분을 넘지 않게). 번호는 `invoice.client.phone`(채무자)·`invoice.user.phone`(회원 향) 기준. `NotifyUserService`에 `wait:` 키워드를 받게 하거나 루프에서 `Reminders::DeliverJob.set(wait:).perform_later`로 넘긴다(NotifyUserService가 내부에서 지금 바로 발송한다면 `perform_later` 경로로 바꾼다). 예약 시각 기반 멱등(`scheduled_at`)이 깨지지 않게 `SendService#find_existing_log` 동작을 확인한다.
- 성공 시 `error_code`·`error_message`를 nil로 지운다(`deliver!`의 sent 갱신에 포함 — §7 65).

### 2. 하루 늦은 D-1·D+1 문구 미발송 (Q37 — §7 77·9)
- 상수 `DATE_BOUND_KEYS = %w[invoice_notice promise_d1 confirm_d1 confirm_d1_opened]`(승인본 문구에 "(내일)"·"어제가"가 박힌 단계).
- `DispatchService`: 이 키들은 **nominal_on == 오늘일 때만** 발송 대상. `nominal_on < 오늘`인 채 소급 창 안에 있으면 보내지 않고 그 단계에 `skipped` + `error_code: "DATE_BOUND_PASSED"`를 **단계당 1회** 기록한다(PAST_WINDOW 기록 방식과 같은 "이력당 1회" 규칙 재사용). `scheduled_today_keys`·`steps_due_today`에서도 빠지게 한다(대시보드 카드·재개 판정 정합). 나머지 단계(requeue_d7·final_d14·promise_overdue)의 소급 창은 그대로.
- 같은 기준을 수동 발송 선택 로직(`manual_step_key` — 이미 D-1 문구는 전날만 선택하는 Q11 규칙)과 충돌하지 않게 확인만 한다.

### 3. 09:00 사전통보 잡 중단 (§7 64 — Q38)
- `PrenoticeService#call`: 각 대상의 `NotifyUserService` 호출을 `rescue Solapi::ApiError => e`로 감싸 실패를 로그(`Rails.logger.warn("[PrenoticeService] invoice=#{id} #{e.code}")`)하고 **다음 대상으로 계속** 진행. 끝까지 돈 뒤 실패가 1건이라도 있으면 `RuntimeError`(전용 오류 클래스)를 던져 잡이 재시도하게 한다 — 재실행은 `scheduled_at`(당일 09시) 기준으로 멱등 흡수된다.
- `PrenoticeJob`: `retry_on Solapi::ApiError, wait: 5.minutes, attempts: 3` + 위 전용 오류도 `retry_on`.

### 4. 재약속 뒤 재개 불가 (§7 58)
- 원인: `step_sent?`가 천구+템플릿 키만 본다 → 약속 트랙 단계(`promise_d1`·`promise_overdue`)가 **이전 약속 때 발송된 적이 있으면** 새 약속에서도 "보낸 단계"로 판정된다.
- 수정: 약속 트랙 키는 **최신 약속(`latest_promise`)의 `created_at` 이후**에 만들어진 발송 이력만 인정한다(`step_sent?(invoice, key, since: promise.created_at)`). `restartable?`은 `sequence_finished_at`가 최신 약속보다 **이전**이면 무시한다(종결 뒤 재약속 = 새 트랙). 발송 이력이 없는 새 트랙의 다음 단계가 오늘 창 안에 있으면 재개 가능해야 한다.
- `Invoice` 모델은 수정하지 않는다(T2 소유). 판정은 DispatchService 안에서만.

## 테스트(소유 테스트 파일에 추가·갱신, 실행: 해당 파일만)
1. `rate_limited?` 참/거짓(HTTP_400+동일 수신번호 메시지 / HTTP_400 다른 메시지 / TIMEOUT).
2. 같은 번호 3통이 `wait:` 0·20·40초로 나뉘어 enqueue되는지(`assert_enqueued_with(job: Reminders::DeliverJob, at:)` 또는 인자 확인) — 채무자·회원 향 각 1건.
3. DATE_BOUND 키: 기준일 당일 발송 O / 하루 늦으면 skipped `DATE_BOUND_PASSED` 1회 · 재실행 시 재기록 안 함 / requeue_d7는 소급 창 발송 유지.
4. PrenoticeService: 가운데 대상이 `Solapi::ApiError`를 던져도 나머지가 발송되고 잡이 재시도 오류를 던지는지.
5. 재약속: 이전 약속의 `promise_d1` 기록이 있어도 새 약속 뒤 `step_sent?` false·`restartable?` true; 최신 약속 이전에 종결된 청구의 재개 가능.
6. `SendService`: 같은 번호 거부 예외가 재상승하고, 재시도에서 성공하면 `error_code`가 nil.
- 기존 테스트 중 위 동작 변경으로 깨지는 것(소급 창으로 D-1을 하루 뒤에 보내는 단언 등)은 새 규칙에 맞게 고친다 — 단 억지로 `skip`하지 않는다. 날짜는 `travel_to` 안에서만.

## 검증·산출물
- `bin/rubocop`(변경 파일) 0 에러, `bin/rails test <소유 테스트 파일들>`.
- `_workspace/parallel/T1/03_implementation.md`: 변경 파일·항목별 요약·테스트 결과·기존 테스트 중 고친 것·확인 필요 사항(예: T2가 맞춰야 하는 인터페이스).

## 공통 제약
- git 명령으로 워크트리 파일을 쓰거나 되돌리지 않는다(`git show HEAD:`·`git checkout`·`git restore`·`git stash` 금지). 수정은 Edit/Write 도구만. `git diff` 읽기만 허용.
- 화이트리스트 밖 파일 수정 금지. 전체 테스트(`bin/rails test`·`bin/ci`)·서버 부트 금지.
- 테스트에서 솔라피·포트원·바로빌·메일 실호출 금지(stub — `SolapiStubbing.with_solapi_client`). 픽스처 수정 금지·고정 미래 날짜 금지.
- 들여쓰기 2칸·RuboCop 0 에러. 커밋·푸시 금지.
