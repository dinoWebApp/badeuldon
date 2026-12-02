# PLAN-9·ADMIN-11(Q35 — 2026-12-02) — 수금 패스와 구매 주문(orders)을 연결한다.
# 1건이라도 사용한 수금 패스(remaining_uses < total_uses)의 환불을 PG 취소 전에
# 정확히 차단하기 위한 참조 컬럼. 기존 발급 행은 연결 주문이 없으므로 null 허용.
# 주문·패스 모두 회원 삭제 시 연쇄 삭제되므로 외래 키 제약은 두지 않고 모델 연관으로만 잇는다.
class AddOrderIdToPaymentPasses < ActiveRecord::Migration[8.1]
  def change
    add_column :payment_passes, :order_id, :integer, null: true
    add_index :payment_passes, :order_id
  end
end
