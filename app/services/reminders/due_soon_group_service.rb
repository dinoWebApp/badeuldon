# 만기 임박 묶음 알림(NOTI-1·Q43) — 같은 회원·같은 만기일 청구 2건 이상을 noti_due_soon_group
# 1통으로 보낸다(청구서별 템플릿의 카카오 가변 반복 불가 한계 해소 — 운영 실측 2026-12-07).
# 전환 조건은 credentials solapi.template_ids에 묶음 템플릿 키가 등록돼 있는가로만 판정하며
# 등록 전에는 PrenoticeService가 기존 청구별 경로(noti_due_soon)를 그대로 탄다 — 코드 변경 없이
# 자동 전환된다. 멱등(SEC-5)은 기준 청구·묶음 템플릿·당일 09시 scheduled_at 키의 MessageLog로
# 보장하고(PrenoticeService의 already_sent_today?와 같은 규칙), 거부 뒤 재시도는 같은 이력 행을
# 재사용해 failed → sent로 갱신한다(§7 65). 잡 계층은 Reminders::DueSoonGroupJob.
module Reminders
  class DueSoonGroupService
    TEMPLATE_KEY = "noti_due_soon_group"

    # 묶음 전환 조건 — credentials에 묶음 템플릿이 등록돼 있는가(Q43).
    def self.registered?
      Solapi::ClientService.new.template_ids.key?(TEMPLATE_KEY)
    end

    # client — 솔라피 래퍼 주입 지점(W-7 준용 — SendService와 같은 지연 생성 규약).
    def initialize(invoice_ids:, scheduled_at: nil, client: nil)
      @invoice_ids = invoice_ids
      @scheduled_at = scheduled_at
      @client = client
    end

    # 반환: :sent / :failed / :skipped / :duplicate
    def call
      log = nil
      variables = {}
      invoices = Invoice.where(id: @invoice_ids).order(:id).to_a
      return :duplicate if invoices.empty?

      lead = invoices.first  # 이력을 남기는 기준 청구(가장 작은 id)
      return :duplicate if already_sent?(lead)

      variables = build_variables(invoices)
      log = claim_log(lead)
      return :duplicate unless log
      return :duplicate if log.sent?  # 경합 방어 — 다른 실행이 이미 이 주체를 발송함(SEC-5)

      phone = lead.user.phone
      return skip!(log, "NO_PHONE") if phone.blank?

      response = client.send_alimtalk(template_key: TEMPLATE_KEY, to: phone, variables: variables)
      log.update!(status: :sent, sent_at: Time.current, phone: phone, variables: variables,
                  provider_message_id: provider_message_id(response),
                  error_code: nil, error_message: nil)
      :sent
    rescue Solapi::ApiError => e
      return skip_no_template!(log, e) if e.code == "MISSING_TEMPLATE" && log

      log.update!(status: :failed, error_code: e.code, error_message: e.message,
                  phone: lead.user.phone, variables: variables) if log
      if e.rate_limited?
        raise e.is_a?(Solapi::ApiError::RateLimit) ? e : Solapi::ApiError::RateLimit.new(
          status: e.status, code: e.code, message: e.message
        )
      end
      raise if e.retryable?  # 모호 실패 — 잡 계층 재시도로 넘긴다(기록은 완료됨 — SendService#deliver!와 같은 순서)

      :failed
    end

    private

    # 당일 멱등 — 기준 청구·묶음 템플릿·예정 시각 키(PrenoticeService#already_sent_today?와 같은 규칙).
    # 청구(회원) 한정이 빠지면 다른 회원의 발송 이력 때문에 이 회원의 알림이 막히므로 반드시 포함한다.
    def already_sent?(lead)
      MessageLog.exists?(invoice_id: lead.id, user_id: lead.user_id, template_key: TEMPLATE_KEY,
                         recipient_role: :user, scheduled_at: @scheduled_at, status: :sent)
    end

    # 이력 행을 찾거나 만든다 — 거부 뒤 재시도는 같은 행을 재사용한다(failed → sent, §7 65).
    def claim_log(lead)
      MessageLog.find_or_create_by!(
        invoice_id: lead.id, user_id: lead.user_id, template_key: TEMPLATE_KEY,
        recipient_role: :user, scheduled_at: @scheduled_at
      ) do |log|
        log.origin = :auto
        log.status = :pending
      end
    end

    def skip!(log, reason)
      log.update!(status: :skipped, error_code: reason, error_message: nil)
      :skipped
    end

    def skip_no_template!(log, error)
      log.update!(status: :skipped, error_code: "NO_TEMPLATE", error_message: error.message)
      :skipped
    end

    # 솔라피 등록 초안의 변수 키와 정확히 일치(Q43). 금액은 천단위 구분, 날짜는
    # "M월 D일(요)" 포맷(TIME-1) — SendService와 같은 조립 규칙.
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

    # [INFERENCE] 솔라피 응답의 메시지 식별자 위치 — SendService.provider_message_id 준용.
    def provider_message_id(response)
      return unless response.is_a?(Hash)

      response[:messageId] || response["messageId"]
    end

    def client
      @client ||= Solapi::ClientService.new
    end
  end
end
