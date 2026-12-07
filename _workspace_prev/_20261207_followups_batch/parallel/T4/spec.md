# T4 spec — §7 82 만기 임박 알림 묶음(같은 만기일 2건 이상 → 1통) (NOTI-1·Q43)

## 공통 제약(필수)
- 파이프라인: **Parallel**. **테스트 파일 작성·수정 금지**(신규·기존 모두 — Tester 전담). 임시 테스트 파일도 금지.
- 소유권 화이트리스트의 파일만 수정한다. 그 밖의 파일(특히 `app/services/reminders/send_service.rb`·`dispatch_service.rb`·`app/jobs/reminders/deliver_job.rb`·`notify_user_service.rb`·`app/models/*`·문서(PRD·AGENTS·ALIMTALK_TEMPLATES·docs)·라우트·credentials)는 손대지 않는다.
- git 명령으로 워크트리 파일을 쓰거나 되돌리지 않는다(`git show HEAD:`·`checkout`·`restore`·`stash` 금지 — 원본 확인은 `git diff` 읽기만, 수정은 Edit/Write만).
- 외부 실호출 금지: runner·콘솔에서 솔라피를 호출하지 않는다. 검증은 **아래 지정한 기존 테스트 파일만** 실행한다. 전체 테스트·`bin/ci`·`bin/rails test` 무인자 실행 금지.
- `PRD.md` 전문 읽기 금지 — 233행(NOTI-1)·506행(Q43)만 부분 읽기.
- 같은 실패가 2회 연속이면 `BLOCKED`(에러 핵심·시도 2건·파일 경로)를 반환한다.

## 소유권 화이트리스트
- `app/services/reminders/prenotice_service.rb`
- `app/services/reminders/due_soon_group_service.rb` (신규)
- `app/jobs/reminders/due_soon_group_job.rb` (신규)
- `app/helpers/app/reminders_helper.rb`

## 배경
- 지금은 만기 임박 알림(`noti_due_soon`)을 **청구서별 1통**으로 보낸다. 같은 만기일 청구가 5건이면 거래처·금액이 같고 청구번호만 다른 알림이 5통 나가고 3분 넘게 걸렸다(2026-12-07 09:00 운영 실측).
- 결정(Q43): **같은 회원·같은 만기일 2건 이상 → 묶음 템플릿 `noti_due_soon_group` 1통**(변수: 만기일·건수·거래처 수·청구 총액, 버튼은 /app). 1건은 기존 청구별 템플릿 유지.
- **묶음 템플릿은 아직 솔라피에 등록되지 않았다.** 등록 전에는 기존처럼 청구별 1통으로 보내고, 등록하면(= credentials `solapi.template_ids`에 키가 생기면) 코드 변경 없이 자동 전환된다. 전환 조건은 `Solapi::ClientService#template_ids`(읽기 전용 노출 — `template_ids.key?("noti_due_soon_group")`)로 판단한다.
- 선례(참고로 읽기): `app/services/reminders/notify_user_service.rb`(wait 지정 enqueue), `app/services/noti/weekly_digest_service.rb`(SendService를 재사용하지 않는 전용 경로), `app/services/reminders/send_service.rb`의 `deliver!` rescue(RateLimit 승격).
- 테스트 대역 `test/test_helpers/fake_solapi_client.rb`는 `template_ids`를 노출한다(기본 `{}` = 미등록 → 기존 청구별 경로). 기존 테스트가 그대로 통과해야 한다.

## 변경 지시

### 1. 신규 `app/services/reminders/due_soon_group_service.rb`
요구:
```ruby
module Reminders
  class DueSoonGroupService
    TEMPLATE_KEY = "noti_due_soon_group"

    # 묶음 전환 조건 — credentials에 묶음 템플릿이 등록돼 있는가(Q43).
    def self.registered?
      Solapi::ClientService.new.template_ids.key?(TEMPLATE_KEY)
    end

    def initialize(invoice_ids:, scheduled_at: nil, client: nil)

    # 반환: :sent / :failed / :skipped / :duplicate
    def call
```
- 흐름:
  1. `invoices = Invoice.where(id: @invoice_ids).order(:id).to_a` → 비어 있으면 `:duplicate`. `lead = invoices.first`(이력을 남기는 기준 청구).
  2. 이 주체(기준 청구·템플릿·예정 시각)로 이미 **sent** 이력이 있으면 `:duplicate`(당일 멱등 — PrenoticeService의 `already_sent_today?`와 같은 규칙).
  3. 이력 행을 찾거나 만든다 — 거부 뒤 재시도는 같은 행을 재사용한다(failed → sent, 이때 `error_code`·`error_message`는 nil로 비운다 — §7 65).
     `MessageLog.find_or_create_by!(invoice_id: lead.id, user_id: lead.user_id, template_key: TEMPLATE_KEY, recipient_role: :user, scheduled_at: @scheduled_at)` — 블록에서 `origin = :auto`, `status = :pending`. 이미 `sent`인 행이 돌아오면 `:duplicate`.
  4. `lead.user.phone.blank?` → `skipped` + `"NO_PHONE"`(기존 SendService의 U1 향 가드와 같은 값).
  5. `client.send_alimtalk(template_key: TEMPLATE_KEY, to: lead.user.phone, variables: variables)` → `log.update!(status: :sent, sent_at: Time.current, phone:, variables:, provider_message_id:, error_code: nil, error_message: nil)` → `:sent`.
  6. `rescue Solapi::ApiError => e`: `e.code == "MISSING_TEMPLATE"`면 `skipped`+`"NO_TEMPLATE"`. 그 밖에는 `failed`+`error_code`·`error_message`를 기록하고 `e.rate_limited?`면 **RateLimit 서브클래스로 승격해 재상승**(`Solapi::ApiError::RateLimit.new(status: e.status, code: e.code, message: e.message)` — `send_service.rb`의 `deliver!` rescue와 같은 형식), 그 다음 **`raise if e.retryable?`**(모호 실패 TIMEOUT/CONNECTION은 기록 뒤 재상승해 잡의 30초 재시도로 넘긴다 — 기존 청구별 경로와 같은 보호. **리뷰 반영: 초안에서 빠져 있던 요구**), 아니면 `:failed`. rescue 안에서 `log`·`variables`가 없는 경로가 없게 로컬 변수를 미리 초기화하고 `log` 가드를 맞춘다.
- 변수(솔라피 등록 초안의 키와 정확히 일치 — 아래 그대로 조립, 템플릿 문서를 읽을 필요 없음):
```ruby
    def build_variables(invoices)
      {
        "만기일" => format_date(invoices.first.due_on),
        "건수" => invoices.size.to_s,
        "거래처수" => invoices.map(&:client_id).uniq.size.to_s,
        "금액" => ActiveSupport::NumberHelper.number_to_delimited(invoices.sum(&:total_amount)),
        "url" => "#{Reminders::SendService::LINK_HOST}/app"
      }
    end

    def format_date(date)
      "#{date.mon}월 #{date.day}일(#{%w[일 월 화 수 목 금 토][date.wday]})"
    end
```
- `provider_message_id(response)`: `response.is_a?(Hash)`면 `response[:messageId] || response["messageId"]`, 아니면 nil.
- 스킵 기록은 `error_message: nil`(NO_TEMPLATE만 `error_message: e.message`). `client`는 미주입 시 `Solapi::ClientService.new` 지연 생성. 스페이스 2칸, `Time.current`.

### 2. 신규 `app/jobs/reminders/due_soon_group_job.rb`
```ruby
# 만기 임박 묶음 알림(NOTI-1·Q43) 발송 잡 — 인자는 스칼라만(청구서 id 배열·예정 시각 ISO8601).
# 같은 번호 거부(RateLimit)는 70초 뒤 재시도하고(Q38), 재실행은 같은 예정 시각 키로 흡수된다(SEC-5).
# 잡은 서비스만 호출한다(§4 의존 방향).
module Reminders
  class DueSoonGroupJob < ApplicationJob
    queue_as :default

    # retry_on은 아래 선언이 우선 매칭된다 — 반드시 이 순서(Reminders::DeliverJob과 같은 배치).
    retry_on Solapi::ApiError, wait: 30.seconds, attempts: 4   # 모호 실패(TIMEOUT 등) — 리뷰 반영
    retry_on Solapi::ApiError::RateLimit, wait: 70.seconds, attempts: 4
    discard_on ActiveRecord::RecordNotFound

    def perform(invoice_ids, scheduled_at = nil)
      Reminders::DueSoonGroupService.new(
        invoice_ids: invoice_ids,
        scheduled_at: scheduled_at.is_a?(String) ? Time.zone.parse(scheduled_at) : scheduled_at
      ).call
    end
  end
end
```

### 3. `app/services/reminders/prenotice_service.rb`
**(a) 모듈 주석**(4~5행 "다음 실행일까지 만기 도래하는 청구의 U1에게 noti_due_soon을 청구서별 1통씩 보낸다…")에 Q43 묶음 규칙을 반영한다.

**(b) `notify_due_soon_targets`** 를 바꾸고 `deliver_grouped_notice`를 추가한다. `dispatchable`은 이미 `.includes(:user)`다.
```ruby
    def notify_due_soon_targets(phone_counts, failures)
      dispatchable.where(due_on: due_soon_range).group_by { |invoice| [ invoice.user_id, invoice.due_on ] }
                  .each_value do |invoices|
        if invoices.size >= 2 && Reminders::DueSoonGroupService.registered?
          deliver_grouped_notice(invoices, phone_counts)
        else
          invoices.each { |invoice| deliver_notice(invoice, "noti_due_soon", phone_counts, failures) }
        end
      end
    end

    # §7 82(Q43) — 같은 회원·같은 만기일 묶음 1통. 당일 멱등은 기준 청구(id가 가장 작은 청구)·
    # noti_due_soon_group·당일 09시 키로 본다(청구별 경로의 already_sent_today?와 같은 규칙).
    # 간격은 청구별 경로와 같은 번호 카운터를 쓴다(Q38).
    def deliver_grouped_notice(invoices, phone_counts)
      lead = invoices.min_by(&:id)
      return if already_sent_today?(lead, Reminders::DueSoonGroupService::TEMPLATE_KEY)

      delay = next_delay_for(lead.user.phone, phone_counts)
      Reminders::DueSoonGroupJob.set(wait: delay).perform_later(invoices.map(&:id), today_at_9.iso8601)
    end
```
- 기존 메서드(`notify_prenotice_targets`·`deliver_notice`·`already_sent_today?`·`next_delay_for` 등)는 건드리지 않는다.

### 4. `app/helpers/app/reminders_helper.rb`
`TEMPLATE_LABELS`에 추가(기존 항목 사이의 쉼표·줄바꿈 형식 유지): `"noti_due_soon_group" => "만기 임박 알림(묶음)"`.

## 검증(이 명령어만)
```bash
bin/rubocop app/services/reminders/prenotice_service.rb app/services/reminders/due_soon_group_service.rb app/jobs/reminders/due_soon_group_job.rb app/helpers/app/reminders_helper.rb
bin/rails zeitwerk:check
bin/rails test test/services/reminders/prenotice_service_test.rb test/jobs/reminders/prenotice_job_test.rb
```
- 전부 통과해야 한다(대역에 묶음 템플릿 키가 없어 기존 청구별 경로가 그대로 돈다). 실패하면 원인을 찾아 고친다(테스트 파일은 손대지 않는다).
- 묶음 경로 자체는 테스트 작성 단계(Tester)에서 검증한다 — 이 단계에서 새 테스트를 만들지 않는다.

## 반환
압축 보고(같은 내용을 `_workspace/parallel/T4/03_implementation.md`에 기록):
- 변경·생성 파일 / 검증 명령별 결과(통과·실패 건수, 실패 스택 30줄 이내) / 우려 사항
