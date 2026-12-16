class AddWithholdingRatePerMilleToRecurringInvoices < ActiveRecord::Migration[8.1]
  def change
    # Q57 — nil이면 매월 발행 때 만기일 기준 자동, 33이면 3.3% 고정(예외 업종).
    add_column :recurring_invoices, :withholding_rate_per_mille, :integer
  end
end
