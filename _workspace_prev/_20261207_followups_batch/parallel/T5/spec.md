# T5 spec — §7 37 주간 수금 요약: 집계 단위·기간 정합, 발송 시각 충돌 회피, 거부 재시도, 청구 없는 회원 제외 (NOTI-2·Q44)

## 공통 제약(필수)
- 파이프라인: **Parallel**. **테스트 파일 작성·수정 금지**(신규·기존 모두 — Tester 전담). 임시 테스트 파일도 금지.
- 소유권 화이트리스트의 파일만 수정한다. 그 밖의 파일(특히 `app/services/reminders/*`·`app/models/*`·뷰·헬퍼·문서(PRD·AGENTS·ALIMTALK_TEMPLATES·docs))는 손대지 않는다.
- git 명령으로 워크트리 파일을 쓰거나 되돌리지 않는다(`git show HEAD:`·`checkout`·`restore`·`stash` 금지 — 원본 확인은 `git diff` 읽기만, 수정은 Edit/Write만).
- 외부 실호출 금지: runner·콘솔에서 솔라피를 호출하지 않는다. 검증은 **아래 지정한 기존 테스트 파일만** 실행한다. 전체 테스트·`bin/ci`·`bin/rails test` 무인자 실행 금지.
- `PRD.md` 전문 읽기 금지 — 234행(NOTI-2)·507행(Q44)만 부분 읽기.
- 같은 실패가 2회 연속이면 `BLOCKED`(에러 핵심·시도 2건·파일 경로)를 반환한다.

## 소유권 화이트리스트
- `app/services/noti/weekly_digest_service.rb`
- `app/jobs/noti/weekly_digest_job.rb`
- `config/recurring.yml`

## 결함·결정(운영 실측)
- 집계가 입금 **기록** 수(분할·과다입금 포함)·약속 **기록** 수(재등록 포함)라 "수금 완료 6건"이 청구 4건이었다. 기간이 '지난주 월요일 ~ 실행 시각(월요일 오전)'이라 "지난 주(11/23~11/30)"에 **당일** 만기분이 포함됐다.
- 청구서가 한 건도 없는 가입 계정(가짜 번호 테스트 계정)에도 매주 발송됐다.
- 잡이 **월요일 09:00** — 사전통보·만기 임박 알림(09:00, 같은 번호 20초 간격)과 **같은 분**에 간격 산정 밖에서 직접 발송돼 같은 번호 거부를 일으켰다(2026-12-07 09:00 실측). 그런데 이 서비스는 재시도가 없고, 실패 이력이 있으면 재실행조차 `:duplicate`로 건너뛰어 **그 주 요약이 통째로 빠질 수 있다**.
- 결정(Q44): 기간은 **완전한 지난 주**(지난주 월요일 00:00 ~ 이번 주 월요일 00:00 KST, 표기 예: 11/23~11/29). 건수는 **모두 청구서 단위**(약속 등록 = 약속이 등록된 청구, 재등록은 1건 / 수금 완료 = 입금이 확인된 청구, 부분입금 포함) — 금액은 실제 입금액 합계. 청구서가 없는 회원에게는 보내지 않는다. 발송 시각은 **월요일 09:30**, 같은 번호 거부 시 70초 재시도.

## 변경 지시

### 1. `app/services/noti/weekly_digest_service.rb`
**(a) 모듈 주석**의 "집계 정의(확정)"와 "멱등(SEC-5 준칙)" 문단을 Q44 내용으로 고친다(위 결정 그대로).

**(b) `call`**
```ruby
    def call
      # §7 37(Q44) — 발행한 청구서가 한 건도 없는 회원(가입만 한 계정)에게는 보낼 요약이 없다.
      return :skipped if @user.invoices.none?

      return :duplicate if already_sent_this_week?

      log = find_or_create_log
      if @user.phone.blank?
        log.update!(status: :skipped, error_code: "NO_PHONE")
        return :skipped
      end
      # NOTI-3 선례 — credentials에 템플릿 코드가 없으면(등록 전) 솔라피 호출 없이
      # skipped(NO_TEMPLATE)로 기록하고 정상 종료한다. ApiError(MISSING_TEMPLATE)는
      # ClientService가 실제 send 전에 fail-fast로 발생시키므로 이 rescue로 흡수된다.
      response = client.send_alimtalk(template_key: TEMPLATE_KEY, to: @user.phone,
                                      variables: variables)
      log.update!(status: :sent, sent_at: Time.current, phone: @user.phone,
                  variables:, provider_message_id: provider_message_id(response),
                  error_code: nil, error_message: nil)
      :sent
    rescue Solapi::ApiError => e
      return skip_no_template!(log, e) if e.code == "MISSING_TEMPLATE"

      log.update!(status: :failed, error_code: e.code, error_message: e.message,
                  phone: @user.phone, variables: variables)
      # Q44 — 같은 번호 거부는 잡의 70초 재시도로 넘긴다(Q38). 재실행은 실패한 자기 행을 재사용한다.
      raise e.is_a?(Solapi::ApiError::RateLimit) ? e : Solapi::ApiError::RateLimit.new(
        status: e.status, code: e.code, message: e.message
      ) if e.rate_limited?

      :failed # 그 밖의 실패 — 재시도 없음(다음 주 정상 발송이 회복 경로)
    end
```

**(c) 멱등·이력 행**
```ruby
    # 주 단위 멱등 키 판정 — 같은 주(같은 period_start)의 **완료**(sent·skipped) 기록이 있으면 다시
    # 보내지 않는다. failed는 거부 뒤 재시도 대상이라 통과시킨다(Q44).
    def already_sent_this_week?
      MessageLog.exists?(user_id: @user.id, template_key: TEMPLATE_KEY,
                         scheduled_at: period_start, status: [ :sent, :skipped ])
    end

    # 같은 주 이력이 이미 있으면(예: 거부 뒤 재시도) 그 행을 재사용하고 없으면 만든다.
    def find_or_create_log
      MessageLog.find_or_create_by!(user_id: @user.id, template_key: TEMPLATE_KEY,
                                    scheduled_at: period_start) do |log|
        log.invoice_id = nil
        log.ticket_id = nil
        log.digest = true
        log.recipient_role = :user
        log.origin = :auto
        log.status = :pending
      end
    end
```
(`MessageLog` 검증 `single_subject`은 `digest = true`일 때 모두 null을 허용한다 — 기존과 같다.)

**(d) 집계** — 기간·단위를 바꾼다.
```ruby
    # ── 집계(Q44 — 완전한 지난 주: 지난주 월요일 00:00 ~ 이번 주 월요일 00:00 KST) ──────
    def period_start
      @period_start ||= Time.current.beginning_of_week - 7.days # 지난주 월요일 00:00 KST
    end

    def period_end
      @period_end ||= period_start + 7.days # 이번 주 월요일 00:00(미만)
    end

    def period_dates
      period_start.to_date..(period_end.to_date - 1)
    end

    # 만기 도래 — 지난 주 월~일에 만기가 도래한 청구(due_within 스코프가 미수 한정 — 기존 그대로).
    def due_invoices
      @due_invoices ||= @user.invoices.due_within(period_dates)
    end

    # 약속 등록 — 기간 중 약속(this_week·date_selected)이 등록된 청구 건수(재등록은 1건 — Q44).
    def promised_invoice_ids
      @promised_invoice_ids ||= Promise.where(kind: Promise.kinds.slice(:this_week, :date_selected).values)
                                       .where(created_at: period_start...period_end)
                                       .where(invoice_id: @user.invoices.select(:id))
                                       .distinct.pluck(:invoice_id)
    end

    # 수금 완료 — 기간 중 입금이 확인된 청구(부분입금 포함). 금액은 실제 입금액 합계.
    def payments_in_period
      @payments_in_period ||= Payment.where(invoice_id: @user.invoices.select(:id))
                                     .where(paid_on: period_dates)
    end
```

**(e) `build_variables`**
```ruby
      {
        "발행인명" => @user.display_name,
        "기간" => "#{period_start.strftime('%-m/%-d')}~#{(period_end - 1.day).strftime('%-m/%-d')}",
        "만기건수" => due_invoices.count.to_s,
        "만기금액" => ActiveSupport::NumberHelper.number_to_delimited(due_invoices.sum(:total_amount)),
        "약속건수" => promised_invoice_ids.size.to_s,
        "수금건수" => payments_in_period.distinct.count(:invoice_id).to_s,
        "수금금액" => ActiveSupport::NumberHelper.number_to_delimited(payments_in_period.sum(:amount)),
        "url" => LINK_HOST + Rails.application.routes.url_helpers.app_root_path
      }
```
- `period_end`를 `Time.current`로 쓰던 곳이 없도록 전부 확인한다. 주석의 "variables 초안(템플릿 등록 전)"은 낡은 표현이므로 "variables — ALIMTALK_TEMPLATES.md 23번 변수명과 일치"로 고친다.

### 2. `app/jobs/noti/weekly_digest_job.rb`
거부(RateLimit)를 삼키지 않고 잡 재시도로 넘긴다 — 사용자별 `rescue StandardError`가 RateLimit을 삼키므로 **RateLimit을 먼저 따로 잡아 세고**, 루프가 끝나면 한 번에 재상승한다(`app/services/reminders/prenotice_service.rb`의 PartialFailureError 방식과 같은 취지).
```ruby
class Noti::WeeklyDigestJob < ApplicationJob
  queue_as :default

  # Q44 — 같은 번호 거부는 70초 뒤 재시도한다(Q38). 재실행은 주 단위 키로 흡수되고 실패한
  # 사용자만 자기 이력 행을 재사용해 다시 보낸다.
  retry_on Solapi::ApiError::RateLimit, wait: 70.seconds, attempts: 4

  def perform
    rate_limited = 0
    User.where(status: :active)
        .where(noti2_digest_enabled: true)
        .where.not(phone: [ nil, "" ])
        .find_each do |user|
      Noti::WeeklyDigestService.new(user: user).call
    rescue Solapi::ApiError::RateLimit => e
      rate_limited += 1
      Rails.logger.warn("[Noti::WeeklyDigestJob] user=#{user.id} #{e.code}")
    rescue StandardError => e
      Rails.logger.error("[Noti::WeeklyDigestJob] user=#{user.id} #{e.class}: #{e.message}")
    end
    raise Solapi::ApiError::RateLimit.new(
      status: nil, code: "RATE_LIMITED", message: "#{rate_limited}건의 주간 수금 요약이 같은 번호 한도로 거부됐습니다"
    ) if rate_limited.positive?
  end
end
```
- 기존 주석(컬럼 접근자 없이 직접 참조 등)은 유지하고, 머리 주석의 "09:00"을 "09:30"으로 고친다.

### 3. `config/recurring.yml`
`production`과 `development` 양쪽의 `noti2_weekly_digest` 스케줄을 `"0 9 * * 1 Asia/Seoul"` → `"30 9 * * 1 Asia/Seoul"`로 바꾸고, 그 위 주석("매주 월요일 09:00 KST …")에 "(Q44 — 09:00 사전통보·만기 임박 알림과 같은 번호로 겹치지 않게 09:30)"을 추가한다. 다른 항목은 건드리지 않는다.

## 검증(이 명령어만)
```bash
bin/rubocop app/services/noti/weekly_digest_service.rb app/jobs/noti/weekly_digest_job.rb
bin/rails zeitwerk:check
bin/rails test test/services/noti/weekly_digest_test.rb test/parallel_batch_3s_regression_test.rb
```
### 실패가 **예상되는 기존 테스트**(동작 변화 — 고치지 말고 보고만)
- `test/services/noti/weekly_digest_test.rb` — "집계는 직전 7일의 만기·약속·수금을 3지표로 조립하고 타 사용자 청구를 포함하지 않는다", "기간 경계 — 직전 7일 밖의 데이터는 집계되지 않는다" (기간·단위가 바뀌었다)
- 같은 파일에서 청구서가 없는 사용자로 발송을 단언하던 테스트가 있으면 그것도 예상 실패다.
- `test/parallel_batch_3s_regression_test.rb`는 정규식이 느슨해 통과할 수 있다 — 통과 여부만 보고한다.

이 외의 실패는 구현 문제이므로 원인을 찾아 고친다(테스트 파일은 손대지 않는다).

## 반환
압축 보고(같은 내용을 `_workspace/parallel/T5/03_implementation.md`에 기록):
- 변경 파일 / 검증 명령별 결과(통과·실패 건수, 예상 실패 목록, 그 밖 실패 스택 30줄 이내) / 우려 사항
