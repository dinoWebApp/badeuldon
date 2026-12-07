# NOTI-2 주간 다이제스트 발송(사용자 U1 향) — 매주 월요일 09:30 KST recurring
# (Noti::WeeklyDigestJob)이 사용자 1명분을 처리한다. Tickets::NotifyAnswerService와 같은
# "Reminders::SendService를 재사용하지 않는 전용 경로"다 — SendService의 가드는 invoice
# 문맥(수신거부·보류·종결·시퀀스 상한)에 얽혀 있어 다이제스트(청구서 단위가 아닌 사용자
# 단위 요약)와 결합이 오히려 위험하다. 공유 계약만 준수한다: ① MessageLog 기록(P4 — 모든
# 발신 시도 기록) ② variables 래핑은 Solapi::ClientService 몫 ③ 템플릿 미등록은
# skipped(NO_TEMPLATE) 기록 후 정상 종료(NOTI-3 선례 — 등록 후 코드 변경 없이 자동 활성화).
#
# 집계 정의(확정 — Q44): 기간은 완전한 지난 주(지난주 월요일 00:00 ~ 이번 주 월요일 00:00
# KST, 표기 예: 11/23~11/29). 건수는 모두 청구서 단위로 센다:
#   · 만기 도래 — Invoice.due_within(due_on 기간) — unsettled 한정(기존 스코프 재사용)
#   · 약속 등록 — 기간 중 약속(this_week·date_selected)이 등록된 청구 건수(재등록은 1건).
#     paid_report·inquiry·refusal은 약속이 아니므로 제외.
#   · 수금 완료 — 기간 중 입금이 확인된 청구 건수(부분입금 포함). 금액은 실제 입금액 합계.
# 발행한 청구서가 한 건도 없는 회원(가입만 한 계정)에게는 보내지 않는다.
#
# 멱등(SEC-5 준칙) — MessageLog.scheduled_at에 기간 시작(지난주 월요일 00:00 KST — 주 단위
# 결정적 키)을 저장하고, 같은 (user·template_key·scheduled_at)의 **완료**(sent·skipped)
# 기록이 있으면 다시 보내지 않는다. failed는 같은 번호 거부(RateLimit) 뒤 잡의 70초 재시도
# 대상이라 통과시키고(Q44), 재실행 시 실패한 자기 이력 행을 재사용해 다시 보낸다. 잡
# 재실행·동시 실행 모두 중복 발송 없다(NO_TEMPLATE 기록도 주 1회만 누적 — Reminders
# 선례의 "skipped 슬롯 갱신"과 달리 1회성 기록 후 재기록 없음이 의도다).
module Noti
  class WeeklyDigestService
    # 솔라피 템플릿 키 — ALIMTALK_TEMPLATES.md·credentials solapi.template_ids에 등록 전이며,
    # 등록 전에는 모든 발송이 skipped(NO_TEMPLATE)로 흡수된다(실호출 없음 — 지시서 제약).
    TEMPLATE_KEY = "noti2_weekly_digest"
    # 알림톡 버튼 웹링크 호스트(운영 도메인 — Reminders::SendService::LINK_HOST와 같은 규격).
    LINK_HOST = "badeuldon.kr"

    # client — 솔라피 래퍼 주입 지점(테스트 stub 방어선 — 실호출 금지).
    def initialize(user:, client: nil)
      @user = user
      @client = client
    end

    # 반환: :sent / :failed / :skipped / :duplicate — 모든 시도는 MessageLog에 기록된다(P4).
    # (청구서가 없는 회원은 발송 시도 자체가 없어 기록하지 않는다)
    def call
      # §7 37(Q44) — 발행한 청구서가 한 건도 없는 회원(가입만 했거나 초안만 있는 계정)에게는 보낼
      # 요약이 없다. 발송 시도 자체가 없으므로 이력도 남기지 않는다.
      return :skipped if @user.invoices.where.not(issued_at: nil).none?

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

    private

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

    def skip_no_template!(log, error)
      log.update!(status: :skipped, error_code: "NO_TEMPLATE", error_message: error.message,
                  phone: @user.phone, variables: variables)
      :skipped
    end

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
      @promised_invoice_ids ||= Promise.where(kind: Promise.kinds.slice(:this_week,
                                                                             :date_selected).values)
                                       .where(created_at: period_start...period_end)
                                       .where(invoice_id: @user.invoices.select(:id))
                                       .distinct.pluck(:invoice_id)
    end

    # 수금 완료 — 기간 중 입금이 확인된 청구(부분입금 포함). 금액은 실제 입금액 합계.
    def payments_in_period
      @payments_in_period ||= Payment.where(invoice_id: @user.invoices.select(:id))
                                     .where(paid_on: period_dates)
    end

    # variables — ALIMTALK_TEMPLATES.md 23번 변수명과 일치.
    # 금액은 천단위 콤마 문자열로 조립한다(솔라피 variables는 문자열 치환만 지원).
    # 인스턴스 변수로 승격 — rescue 분기(skip_no_template!·failed)에서도 접근 가능해야
    # 하며(call 지역변수였던 결함 — BUG-4, NO_TEMPLATE 경로 NameError·P4 기록 누락),
    # 집계 쿼리 재실행 방지(멱등 키로 주 1회 실행이 보장되나 방어적 캐시).
    def variables
      @variables ||= build_variables
    end

    def build_variables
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
    end

    def provider_message_id(response)
      response.is_a?(Hash) ? response[:messageId] || response["messageId"] : nil
    end

    def client
      @client ||= Solapi::ClientService.new
    end
  end
end
