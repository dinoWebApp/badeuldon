class AddWithholdingRatePerMilleToInvoices < ActiveRecord::Migration[8.1]
  def change
    # Q57 — 적용 세율(천분율). 기존 행은 모두 3.3%로 계산돼 있으므로 기본값 33으로 채운다.
    add_column :invoices, :withholding_rate_per_mille, :integer, null: false, default: 33
    # Q57 — 이 열이 생기기 전에 만들어진 초안은 회원가 세율을 고른 적이 없다. 만기일이 2027-01-01 이후인
    # 초안은 만기일 기준 기본값(천분율 22)으로 맞춘다(발행 때 금액은 저장된 세율로 다시 계산된다). status 0 = draft.
    reversible do |dir|
      dir.up do
        execute <<~SQL
          UPDATE invoices
          SET withholding_rate_per_mille = 22
          WHERE status = 0 AND due_on >= '2027-01-01'
        SQL
      end
    end
  end
end
