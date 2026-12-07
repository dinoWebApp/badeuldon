# NOTI-3(Q42 — 2026-12-07) — 첫 발행 보류(직전 발행 청구 없음)의 회원 알림톡은 청구서 없이
# 반복 청구 스케줄을 대상으로 발송된다. 그 발송 이력(P4)의 대상을 연결하는 nullable 컬럼.
# invoice_id 관례(외래 키 제약 없는 정수 + 인덱스)를 따른다 — 스케줄이 삭제돼도 발송 이력
# 자체는 남고(P4), 대상이 없어진 이력은 서비스가 SCHEDULE_REMOVED로 처리한다.
class AddRecurringInvoiceIdToMessageLogs < ActiveRecord::Migration[8.1]
  def change
    add_reference :message_logs, :recurring_invoice, index: true, foreign_key: false
  end
end
