module Exports
  class UnknownKind < StandardError; end

  # SEC-4 — 회원별 CSV 내보내기(청구·입금·발송 이력). 회원 본인 소유 데이터만 조회하고(user_id 스코프)
  # 엑셀에서 바로 열리도록 UTF-8 BOM을 붙인다. 발송 이력에서 수신 전화번호·변수·접수 번호·원문 오류는
  # 내보내지 않는다(SEC-3 최소 수집). 순수 읽기 — 상태 변경 없음.
  class CsvService
    KINDS = %w[invoices payments message_logs].freeze

    def self.call(user:, kind:)
      raise UnknownKind unless KINDS.include?(kind.to_s)

      body = CSV.generate(write_headers: true, headers: send("#{kind}_headers"), row_sep: "\r\n") do |csv|
        send("build_#{kind}", csv, user)
      end
      "\uFEFF#{body}"
    end

    def self.invoices_headers
      [ "청구번호", "상태", "거래처명", "발행일", "만기일", "공급가액", "부가세", "원천징수액", "청구 총액", "입금 합계", "잔액" ].freeze
    end

    def self.payments_headers
      [ "입금일", "청구번호", "거래처명", "금액", "비고", "기록일" ].freeze
    end

    def self.message_logs_headers
      [ "예정 일시", "발송 일시", "청구번호", "거래처명", "안내 종류", "수신 대상", "경로", "결과", "사유" ].freeze
    end

    def self.build_invoices(csv, user)
      Invoice.where(user_id: user.id).includes(:client, :payments).find_each(order: :desc) do |invoice|
        csv << [
          invoice.issue_number || "",
          invoice.overdue? ? "연체" : Invoice.status_label(invoice.status),
          invoice.client&.name,
          date_text(invoice.issued_at),
          invoice.due_on&.strftime("%Y-%m-%d"),
          invoice.subtotal,
          invoice.tax_amount,
          invoice.withholding_amount,
          invoice.total_amount,
          invoice.payments.sum(&:amount),
          invoice.remaining_amount
        ]
      end
    end

    def self.build_payments(csv, user)
      Payment.joins(:invoice).where(invoices: { user_id: user.id })
             .includes(invoice: :client).find_each(order: :desc) do |payment|
        csv << [
          payment.paid_on&.strftime("%Y-%m-%d"),
          payment.invoice&.issue_number,
          payment.invoice&.client&.name,
          payment.amount,
          payment.note,
          datetime_text(payment.created_at)
        ]
      end
    end

    def self.build_message_logs(csv, user)
      MessageLog.where(user_id: user.id).includes(invoice: :client).find_each(order: :desc) do |log|
        csv << [
          datetime_text(log.scheduled_at),
          datetime_text(log.sent_at),
          log.invoice&.issue_number || "",
          log.invoice&.client&.name || "",
          MessageLog.template_label(log.template_key),
          MessageLog::RECIPIENT_ROLE_LABELS.fetch(log.recipient_role.to_s, log.recipient_role),
          MessageLog::ORIGIN_LABELS.fetch(log.origin.to_s, log.origin),
          MessageLog::STATUS_LABELS.fetch(log.status.to_s, log.status),
          reason_text(log)
        ]
      end
    end

    def self.reason_text(log)
      if log.status.to_s == "skipped"
        MessageLog.skip_reason_label(log.error_code)
      elsif log.status.to_s == "failed"
        "발송 실패(#{log.error_code})"
      else
        ""
      end
    end

    def self.datetime_text(value)
      value&.in_time_zone("Seoul")&.strftime("%Y-%m-%d %H:%M") || ""
    end

    def self.date_text(value)
      value&.in_time_zone("Seoul")&.strftime("%Y-%m-%d") || ""
    end
  end
end
