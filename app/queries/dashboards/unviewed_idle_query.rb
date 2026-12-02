module Dashboards
  # DASH-2·Q31·Q36(§7 36) — 「미열람 방치」 카드 조회. 발행 후 IDLE_DAYS일 이상 지났고 한 번도
  # 열지 않은 미수 청구(issued·overdue). 07:00 OverdueMarkJob이 연체로 바꾼 미열람 청구도
  # 포함하며, 열람 여부는 상태가 아니라 열람 이력(ViewEvent) 0건으로 판정한다(부분입금·약속
  # 대기는 기존대로 제외). idle 일수는 오늘 − 발행일(KST 날짜 차, TIME-1)이며 정렬은
  # 발행일 오름차순.
  class UnviewedIdleQuery
    IDLE_DAYS = 3

    Row = Struct.new(:invoice, :idle_days, keyword_init: true)

    def self.call(user:)
      today = Date.current
      threshold = (today - IDLE_DAYS).end_of_day  # "3일 이상 지났다" = 발행일이 오늘−3 이전(당일 포함)

      user.invoices.unsettled.where(status: %i[ issued overdue ])
          .where.not(id: ViewEvent.select(:invoice_id))
          .where(issued_at: ...threshold)
          .includes(:client).order(:issued_at, :id)
          .map { |invoice| Row.new(invoice:, idle_days: (today - invoice.issued_at.to_date).to_i) }
    end
  end
end
