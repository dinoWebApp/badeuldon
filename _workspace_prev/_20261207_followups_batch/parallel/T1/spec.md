# T1 spec — §7 78 발송 성공 이력 보호·후속 회원 알림 별도 잡·회원 번호 슬롯 예약 (Q41)

## 공통 제약(필수)
- 파이프라인: **Parallel**. **테스트 파일 작성·수정 금지**(신규·기존 모두 — Tester 전담). 임시 테스트 파일도 금지.
- 소유권 화이트리스트의 파일만 수정한다. 그 밖의 파일(특히 `notify_user_service.rb`·`prenotice_service.rb`·헬퍼·뷰)·문서(PRD·AGENTS·ALIMTALK_TEMPLATES·docs)·라우트·마이그레이션은 손대지 않는다.
- git 명령으로 워크트리 파일을 쓰거나 되돌리지 않는다(`git show HEAD:`·`checkout`·`restore`·`stash` 금지 — 원본 확인은 `git diff` 읽기만, 수정은 Edit/Write만).
- 외부 실호출 금지: runner·콘솔에서 솔라피를 호출하지 않는다. 검증은 **아래 지정한 기존 테스트 파일만** 실행한다(가드·stub 내장). 전체 테스트·`bin/ci`·`bin/rails test` 무인자 실행 금지.
- `PRD.md` 전문 읽기 금지 — 167행(REM-6)·504행(Q41)만 부분 읽기.
- 같은 실패가 2회 연속이면 `BLOCKED`(에러 핵심·시도 2건·파일 경로)를 반환한다.

## 소유권 화이트리스트
- `app/services/reminders/send_service.rb`
- `app/services/reminders/dispatch_service.rb`
- `app/jobs/reminders/deliver_job.rb`

## 결함(운영 실측 2026-12-04 14:00)
`Reminders::SendService#deliver!`의 `rescue Solapi::ApiError`가 `after_send_hook`(회원 알림 `noti_promise_unkept`를 **동기** 호출)까지 감싸고 있다. 채무자 안내(`promise_overdue`)가 실제로 발송된 뒤 회원 알림이 같은 번호 1분 3통 한도로 거부되면, 그 예외가 이 rescue에 잡혀 **보낸 채무자 이력이 `failed`로 덮이고** → 잡 재시도에서 청구가 종결 상태라 `skip!`가 그 행을 `skipped/FINISHED`로 바꾼다(회원 화면은 "발송하지 않았습니다 — 제외"인데 채무자에게는 나감 — P4 불일치). 거부된 회원 알림은 재시도되지 않는다.

## 변경 지시

### 1. `app/services/reminders/send_service.rb`
**(a) 생성자** — 키워드 인자 `follow_up_at: nil`을 추가하고 `@follow_up_at = follow_up_at`을 저장한다.

**(b) `call`** — 마지막 줄 `deliver!(log)`을 다음으로 바꾼다(후속 처리를 발송·기록의 rescue **바깥**에서 실행 — Q41).
```ruby
      result = deliver!(log)
      after_send_hook if result == :sent
      result
```

**(c) `deliver!`** — `log.update!(status: :sent …)` 바로 뒤의 `after_send_hook` 호출 줄을 **삭제**한다(`:sent` 반환만 남긴다). 메서드 주석에 "후속 처리(after_send_hook)는 call에서 실행한다 — 이 rescue가 후속 실패를 잡아 sent 기록을 되돌리던 결함(§7 78)"을 한 줄 추가.

**(d) `skip!`** — 앞서 남은 오류 메시지를 비운다(§7 65와 같은 성격 — 실패 뒤 스킵으로 바뀐 행에 오류 문구가 남지 않게).
```ruby
      log.update!(status: :skipped, origin: @origin, error_code: reason, error_message: nil)
```

**(e) `after_send_hook`** — `when "promise_overdue"` 분기의 회원 알림을 **동기 호출에서 잡 enqueue로** 바꾼다(`Reminders::NotifyUserService`는 `wait:`가 주어지면 `DeliverJob.set(wait:)`로 enqueue한다 — 거부 시 **그 잡만** DeliverJob의 RateLimit 70초 재시도를 탄다).
```ruby
      when "promise_overdue"
        @invoice.finish_sequence!
        # §7 78(Q41) — 회원 알림은 채무자 발송과 다른 잡으로 보낸다(같은 번호 거부 시 이 잡만 70초 재시도).
        Reminders::NotifyUserService.new(invoice: @invoice,
                                         template_key: "noti_promise_unkept",
                                         wait: follow_up_wait).call
```
- 기존의 `client: @client` 인자는 제거한다(잡으로 넘어가면 주입되지 않는다). `final_d14` 분기는 그대로.
- private 메서드 추가:
```ruby
    # 뒤따르는 회원 알림의 지연 — 스캔이 예약한 회원 번호 슬롯(follow_up_at)까지 기다린다(Q38·Q41).
    # 예약이 없거나 이미 지났으면 즉시(0초) enqueue한다.
    def follow_up_wait
      return 0.seconds if @follow_up_at.nil?

      [ (@follow_up_at - Time.current).ceil, 0 ].max.seconds
    end
```
- `after_send_hook`의 주석("발송 성공 후속 — …")에 "call에서 발송·기록 뒤 실행(§7 78)"을 반영한다.

### 2. `app/jobs/reminders/deliver_job.rb`
`perform`에 여섯 번째 위치 인자 `follow_up_at = nil`을 추가한다(스캔이 예약한 회원 알림 슬롯의 절대 시각 — ISO8601 문자열).
```ruby
    def perform(invoice_id, template_key, recipient_role, origin = "auto", scheduled_at = nil,
                follow_up_at = nil)
      invoice = Invoice.find(invoice_id)
      parsed_scheduled_at = scheduled_at.is_a?(String) ? Time.zone.parse(scheduled_at) : scheduled_at
      # §7 78(Q41) — 뒤따르는 회원 알림 슬롯(스캔이 예약한 절대 시각, ISO8601 문자열)
      parsed_follow_up_at = follow_up_at.is_a?(String) ? Time.zone.parse(follow_up_at) : follow_up_at
      Reminders::SendService.new(invoice: invoice, template_key: template_key,
                                 recipient_role: recipient_role, origin: origin,
                                 scheduled_at: parsed_scheduled_at,
                                 follow_up_at: parsed_follow_up_at).call
    end
```
클래스 주석의 인자 설명에 `follow_up_at`(선택)을 추가한다. 기존 호출부(4~5개 인자)는 그대로 동작해야 한다.

### 3. `app/services/reminders/dispatch_service.rb`
**(a) 상수 추가**(`PHONE_INTERVAL_SECONDS` 정의 바로 아래).
```ruby
    # §7 78(Q41) — 발송 뒤 회원 향 약속 미이행 알림(noti_promise_unkept)이 따라나오는 단계.
    FOLLOW_UP_NOTICE_STEP = "promise_overdue".freeze
```

**(b) `dispatchable_invoices`** — `.includes(:client, :view_events)` → `.includes(:client, :user, :view_events)`(회원 번호 슬롯 예약에 `invoice.user.phone`이 필요 — N+1 방지).

**(c) `enqueue_send`** 를 다음으로 바꾸고 private 메서드 `reserve_follow_up_slot`을 추가한다.
```ruby
    def enqueue_send(invoice, template_key, phone_counts)
      delay = next_delay_for(invoice.client.phone, phone_counts)
      follow_up_at = reserve_follow_up_slot(invoice, template_key, phone_counts)
      Reminders::DeliverJob.set(wait: delay).perform_later(
        invoice.id, template_key, "debtor", "auto", nil, follow_up_at&.iso8601
      )
    end

    # §7 78(Q41) — promise_overdue는 발송 뒤 회원 향 약속 미이행 알림이 따라나므로, 그 알림이 쓸
    # 회원 번호의 간격 슬롯을 스캔 시점에 함께 예약한다(Q38 — 거래처 번호만 세면 뒤따르는 회원
    # 알림이 간격 산정 밖에서 같은 번호 한도에 걸린다). 예약한 절대 시각을 잡 인자로 넘기고
    # SendService가 그 시각까지 기다려 enqueue한다. 대상 단계가 아니면 nil.
    def reserve_follow_up_slot(invoice, template_key, phone_counts)
      return nil unless template_key == FOLLOW_UP_NOTICE_STEP

      delay = next_delay_for(invoice.user.phone, phone_counts)
      delay.from_now if delay.positive?
    end
```
- 기존 `enqueue_send`의 Q38 주석은 유지·보강한다. `next_delay_for`는 건드리지 않는다(같은 번호 카운터를 그대로 공유 — 회원 번호와 채무자 번호가 같으면 같은 순서에 끼어든다).

## 검증(이 명령어만)
```bash
bin/rubocop app/services/reminders/send_service.rb app/services/reminders/dispatch_service.rb app/jobs/reminders/deliver_job.rb
bin/rails zeitwerk:check
bin/rails test test/services/reminders/send_service_test.rb test/services/reminders/dispatch_service_test.rb test/jobs/reminders/deliver_job_test.rb test/services/reminders/notify_user_service_test.rb test/services/reminders/no_template_skip_test.rb
```
### 실패가 **예상되는 기존 테스트**(동작 변화 — 고치지 말고 보고만)
회원 알림이 동기 발송에서 잡 enqueue로 바뀌어, `recipient_role: :user` 이력이 같은 자리에서 바로 생기지 않는다.
- `test/services/reminders/dispatch_service_test.rb` — "약속 도과 재요청 발송 성공 시 종결과 U1 통보가 동반된다 (REM-13·NOTI-1)"
- `test/services/reminders/send_service_test.rb` — "auto promise_overdue 성공은 종결과 약속 미이행 U1 통보를 동반한다 (REM-13·NOTI-1)"

이 2개 외에 실패하면 **설명서대로 구현이 되지 않은 것**이므로 원인을 찾아 고친다(테스트 파일은 손대지 않는다). 위 2개는 "예상 실패"로 결과에 적는다.

## 반환
압축 보고(같은 내용을 `_workspace/parallel/T1/03_implementation.md`에 기록):
- 변경 파일·각 변경 요지(a~e) / 검증 명령별 결과: 통과·실패 건수와 **예상 실패 2건 해당 여부** / 그 밖 실패는 핵심 스택 30줄 이내 / 우려 사항
