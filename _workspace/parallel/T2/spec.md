# T2 spec — §7 81 첫 발행이 보류된 반복 청구의 회원 「보류」 알림톡 (NOTI-3·Q42)

## 공통 제약(필수)
- 파이프라인: **Parallel**. **테스트 파일 작성·수정 금지**(신규·기존 모두 — Tester 전담). 임시 테스트 파일도 금지.
- 소유권 화이트리스트의 파일만 수정한다. 그 밖의 파일(특히 `app/services/reminders/*`·`app/jobs/reminders/*`·헬퍼·뷰·다른 마이그레이션)·문서(PRD·AGENTS·ALIMTALK_TEMPLATES·docs)·라우트는 손대지 않는다.
- git 명령으로 워크트리 파일을 쓰거나 되돌리지 않는다(`git show HEAD:`·`checkout`·`restore`·`stash` 금지 — 원본 확인은 `git diff` 읽기만, 수정은 Edit/Write만).
- 외부 실호출 금지: runner·콘솔에서 솔라피를 호출하지 않는다. 검증은 **아래 지정한 기존 테스트 파일만** 실행한다. 전체 테스트·`bin/ci`·`bin/rails test` 무인자 실행 금지.
- `PRD.md` 전문 읽기 금지 — 137행(INV-7)·235행(NOTI-3)·505행(Q42)만 부분 읽기.
- 같은 실패가 2회 연속이면 `BLOCKED`(에러 핵심·시도 2건·파일 경로)를 반환한다.

## 전제(T0 완료)
`message_logs.recurring_invoice_id`(nullable 정수 + 인덱스) 컬럼이 이미 있다(`db/schema.rb`).

## 소유권 화이트리스트
- `app/services/recurring_invoices/issue_service.rb`
- `app/services/recurring_invoices/held_notify_service.rb` (신규)
- `app/jobs/recurring_invoices/held_notify_job.rb` (신규)
- `app/models/message_log.rb`

## 결함(운영 실측 2026-12-05 06:30)
한 번도 발행한 적 없는 반복 청구가 월 한도로 보류됐을 때 회원 알림톡이 나가지 않았다. `IssueService#enqueue_notifications`가 `:held`일 때 `schedule.last_invoice_id`가 있어야만 `Reminders::DeliverJob(청구서 id, "noti_recurring_held", "user")`를 인큐하기 때문이다(알림 잡이 청구서 id를 받는 구조). 회원이 `/app/recurring`을 열기 전까지 보류를 모른다 — NOTI-3("발행 보류 발생 시 사유 통보")·Q16과 어긋난다.

## 변경 지시

### 1. `app/models/message_log.rb`
- 연관 추가(`belongs_to :ticket …` 바로 아래):
```ruby
  # INV-7·NOTI-3(Q42) — 첫 발행 보류 통보의 대상(청구서 없음). 발행 이력이 아니라 발송 이력의
  # 대상이므로 스케줄이 삭제돼도 이력은 남는다(P4).
  belongs_to :recurring_invoice, optional: true
```
- `single_subject`을 "셋 중 정확히 하나"로 확장한다(digest 예외 유지).
```ruby
    # §7 81(Q42) — 반복 청구 보류 통보(invoice·ticket 없음, recurring_invoice 있음)까지 확장.
    # Run C — 티켓 알림(invoice nil·ticket 있음)과 청구 발송(invoice 있음)·반복 청구 통보는 배타적이다.
    # 셋을 다 채우거나 다 비운 기록은 우회 경로의 오기록으로 차단한다(P4 기록의 정합성).
    # 예외 — NOTI-2 주간 다이제스트(digest=true)만 모두 null을 허용한다(사용자 향 요약 발송).
    def single_subject
      return if digest?

      subjects = [ invoice_id, ticket_id, recurring_invoice_id ].compact.size
      errors.add(:ticket_id, "청구서·티켓·반복 청구 중 정확히 하나만 지정해야 합니다") unless subjects == 1
    end
```
- 클래스 주석의 "invoice는 optional로 완화…" 부분에 반복 청구 대상도 한 줄 추가.

### 2. `app/services/recurring_invoices/issue_service.rb`
**(a) 모듈 주석**의 "held 통보는 … last_invoice_id가 있을 때만 인큐한다 — 없으면 스케줄 last_skip_reason·show 배너가 기록을 대신한다."를 Q42 동작(첫 보류는 전용 잡)으로 고친다.

**(b) private `hold!(schedule, reason)`** 를 다음으로 바꾼다 — 직전 발행 청구가 없는 보류는 **보류와 같은 트랜잭션 안에서** 발송 이력(pending)을 먼저 만든다(P4 — 커밋 뒤 잡이 이 행을 발송한다).
```ruby
    # skip 기록 — 사유만 남기고 발행일 커서를 이동(월 1회 불변식). 상태는 active 유지.
    # §7 81(Q42) — 직전 발행 청구가 없는 보류(첫 발행 보류)는 청구서 문맥의 알림 경로를 쓸 수
    # 없다. 발송 이력(P4)을 보류와 같은 트랜잭션에 만들어 두고(대상: 이 스케줄), 커밋 뒤
    # 스케줄 기준 전용 잡(HeldNotifyJob)으로 발송한다.
    def hold!(schedule, reason)
      result = { result: :held, reason: reason, invoice: schedule.last_invoice }
      unless schedule.last_invoice_id
        result[:held_log_id] = MessageLog.create!(
          user_id: schedule.user_id, recurring_invoice_id: schedule.id,
          recipient_role: :user, origin: :auto, template_key: "noti_recurring_held",
          status: :pending, variables: { "보류사유" => reason }
        ).id
      end
      schedule.hold!(reason)
      result
    end
```

**(c) `enqueue_notifications`** 의 `when :held` 분기:
```ruby
      when :held
        if result[:held_log_id]
          # §7 81(Q42) — 첫 발행 보류(청구서 없음): 보류 트랜잭션에서 만든 이력을 스케줄 기준 잡으로 발송
          RecurringInvoices::HeldNotifyJob.perform_later(result[:held_log_id])
        elsif schedule.last_invoice_id
          Reminders::DeliverJob.perform_later(schedule.last_invoice_id, "noti_recurring_held", "user")
        end
```
- 기존 경로(직전 청구가 있는 보류)는 그대로 둔다. 주석(NOTI-3(Q15·W-2))에 Q42 분기를 한 줄 추가.

### 3. 신규 `app/jobs/recurring_invoices/held_notify_job.rb`
```ruby
# 반복 청구 발행 보류 통보(NOTI-3·Q42) — 첫 발행 보류(직전 발행 청구 없음)의 회원 알림톡 발송.
# 인자는 발송 이력 id(스칼라)만 — 이력은 보류 트랜잭션 안에서 미리 만들어진다(P4).
# 같은 번호 거부(RateLimit)는 70초 뒤 재시도하고(Q38 준용) 재실행은 같은 이력 행을 갱신한다.
# 잡은 서비스만 호출한다(§4 의존 방향).
class RecurringInvoices::HeldNotifyJob < ApplicationJob
  queue_as :default

  retry_on Solapi::ApiError::RateLimit, wait: 70.seconds, attempts: 4
  discard_on ActiveRecord::RecordNotFound

  def perform(message_log_id)
    RecurringInvoices::HeldNotifyService.new(message_log_id: message_log_id).call
  end
end
```

### 4. 신규 `app/services/recurring_invoices/held_notify_service.rb`
`app/services/noti/weekly_digest_service.rb`(SendService를 재사용하지 않는 전용 경로 선례)를 **참고만** 하고 아래 요구를 만족하게 작성한다.
- `TEMPLATE_KEY = "noti_recurring_held"`, `initialize(message_log_id:, client: nil)`, `call` 반환은 `:sent / :failed / :skipped / :duplicate`.
- 흐름:
  1. `log = MessageLog.find(@message_log_id)` → `log.sent?`면 `:duplicate`.
  2. `schedule = log.recurring_invoice` → 없으면(스케줄 삭제됨) `log`를 `skipped`+`error_code: "SCHEDULE_REMOVED"`로 기록하고 `:skipped`.
  3. `schedule.user.phone.blank?`면 `skipped`+`"NO_PHONE"`(기존 SendService의 U1 향 가드와 같은 값).
  4. 변수 조립 → `client.send_alimtalk(template_key: TEMPLATE_KEY, to: schedule.user.phone, variables: variables)` → `log.update!(status: :sent, sent_at: Time.current, phone: …, variables: …, provider_message_id: …, error_code: nil, error_message: nil)` → `:sent`.
  5. `rescue Solapi::ApiError => e`: `e.code == "MISSING_TEMPLATE"`면 `skipped`+`"NO_TEMPLATE"`(Q15 선례). 그 밖에는 `failed`+`error_code`·`error_message`를 기록하고, `e.rate_limited?`면 **RateLimit 서브클래스로 승격해 재상승**(잡의 70초 재시도), 아니면 `:failed`. 승격 코드는 `app/services/reminders/send_service.rb`의 `deliver!` rescue에 있는 것과 같은 형식이다(`Solapi::ApiError::RateLimit.new(status: e.status, code: e.code, message: e.message)`).
- 변수(솔라피 등록본 `noti_recurring_held`의 키와 정확히 일치 — ALIMTALK_TEMPLATES.md 21번을 **읽지 않고** 아래 그대로):
  - `"거래처명"` → `schedule.client.name`
  - `"보류사유"` → `log.variables&.dig("보류사유").to_s.presence || schedule.last_skip_reason.to_s`
  - `"url"` → `"#{Reminders::SendService::LINK_HOST}#{Rails.application.routes.url_helpers.app_recurring_invoice_path(schedule)}"` (버튼 "설정 확인하기" = 스케줄 상세)
- `skip!`/`skip_no_template!`는 `error_message: nil`로 비운 채 기록한다(NO_TEMPLATE은 `error_message: e.message`).
- 스페이스 2칸 들여쓰기, `Time.current`(KST 고정), 서비스가 params/Current를 읽지 않는다.

## 검증(이 명령어만)
```bash
bin/rubocop app/services/recurring_invoices/ app/jobs/recurring_invoices/ app/models/message_log.rb
bin/rails zeitwerk:check
bin/rails test test/services/recurring_invoices/issue_service_test.rb test/models/message_log_test.rb test/models/message_log_digest_index_test.rb test/models/recurring_invoice_test.rb
```
- 전부 통과해야 한다. 기존 테스트 중 "직전 청구가 없는 보류"가 이제 `HeldNotifyJob`을 인큐하는 것 때문에 실패하는 것이 있으면 **고치지 말고 "예상 실패(동작 변화)"로 보고**한다. 그 밖의 실패는 구현 문제이므로 원인을 찾아 고친다.

## 반환
압축 보고(같은 내용을 `_workspace/parallel/T2/03_implementation.md`에 기록):
- 변경·생성 파일 / 검증 명령별 결과(통과·실패 건수, 예상 실패 여부, 실패 스택 30줄 이내) / 우려 사항
