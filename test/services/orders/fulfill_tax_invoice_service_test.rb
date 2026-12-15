require "test_helper"
require_relative "../../test_helpers/fake_baro_bill_client"

# 세금계산서 주문 결제 확정(Orders::FulfillTaxInvoiceService — Q21·SEC-5 멱등·B-1 metadata 병합)
# 서비스 테스트. 웹훅·콜백 어느 경로가 와도 paid 전환 1회·발행 1회·metadata.invoice_id 보존,
# 발행 가드·SOAP 실패 흡수(500 없음 — 주문 paid 유지)를 검증한다.
class Orders::FulfillTaxInvoiceServiceTest < ActiveSupport::TestCase
  setup do
    @user = users(:delta)
    @invoice = invoices(:delta_paid)
    complete_client_tax_info!(@invoice.client)   # 발행 가능한 거래처 전제(TAX-1 ⑪)
    @order = @user.orders.create!(product: :collection_pass, item_type: :tax_invoice,
                                  amount: TaxInvoice::ISSUE_FEE, pg_order_id: "order-fulfill-ti-1",
                                  metadata: { invoice_id: @invoice.id })
    @client = FakeBaroBillClient.new
  end

  def make_ready!
    @user.update!(corp_num: "1234567890", corp_name: "델타디자인", ceo_name: "김델타",
                  corp_addr: "서울시 강남구", contact_name: "김델타", barobill_id: "bd001",
                  barobill_cert_registered: true)
  end

  test "확정 — 주문 paid·metadata 병합(invoice_id 보존)·발행 기록 생성 (SEC-5·B-1)" do
    make_ready!

    result = Orders::FulfillTaxInvoiceService.new(order: @order, payment_id: "order-fulfill-ti-1",
                                                  response: { "id" => "order-fulfill-ti-1",
                                                              "status" => "PAID" },
                                                  client: @client).call

    assert_equal @order.reload, result
    assert_predicate @order, :paid?
    assert_equal @invoice.id, @order.metadata["invoice_id"]     # B-1 — 결제 응답에 덮여 소실되지 않는다
    assert_equal "PAID", @order.metadata["status"]
    tax_invoice = TaxInvoice.find_by(invoice_id: @invoice.id)
    assert_not_nil tax_invoice
    assert_equal @order.id, tax_invoice.order_id
    assert_equal 1, @client.calls[:regist_and_issue_tax_invoice].count
  end

  test "가드 위반(설정 미완료)은 흡수된다 — 500 없음·주문 paid 유지·발행 기록 미생성 (C-2 전제 상태)" do
    result = Orders::FulfillTaxInvoiceService.new(order: @order, payment_id: "order-fulfill-ti-1",
                                                  client: @client).call

    assert_equal @order.reload, result
    assert_predicate @order, :paid?
    assert_nil TaxInvoice.find_by(invoice_id: @invoice.id)
    assert_empty @client.calls.values.flatten
  end

  # TAX-2(Q50) — 바로빌 명시 거절(음수 코드)은 발행 기록을 failed로 확정하고, 예외는 Fulfill
  # 계층이 흡수한다(500 없음 — 주문 paid 유지·폴링 인큐 없음).
  test "TAX-2: 발행 명시 거절(음수 코드)도 흡수된다 — 주문 paid·기록 failed·폴링 인큐 없음" do
    before = enqueued_poll_jobs.size
    make_ready!
    client = FakeBaroBillClient.new(raise_on: { regist_and_issue_tax_invoice:
      BaroBill::ClientService::ApiError.new(code: "-871202", message: "전송 실패") })

    assert_nothing_raised do
      Orders::FulfillTaxInvoiceService.new(order: @order, payment_id: "order-fulfill-ti-1",
                                           client: client).call
    end

    assert_predicate @order.reload, :paid?
    tax_invoice = TaxInvoice.find_by(invoice_id: @invoice.id)  # P4 — 발행 요청 직전 기록은 남는다
    assert_not_nil tax_invoice
    assert_predicate tax_invoice, :failed?
    assert_equal before, enqueued_poll_jobs.size
  end

  # TAX-2(Q50) — 전송 오류(SOAP)는 발행됐는지 알 수 없어 기록은 pending 유지·폴링 잡으로 확정.
  # 예외는 흡수되고(500 없음) 주문은 paid를 유지한다.
  test "TAX-2: 전송 오류(SOAP)도 흡수된다 — 주문 paid·기록 pending·폴링 잡 1회 인큐" do
    before = enqueued_poll_jobs.size
    make_ready!
    client = FakeBaroBillClient.new(raise_on: { regist_and_issue_tax_invoice:
      BaroBill::ClientService::ApiError.new(code: "SOAP", message: "전송 오류") })

    assert_nothing_raised do
      Orders::FulfillTaxInvoiceService.new(order: @order, payment_id: "order-fulfill-ti-1",
                                           client: client).call
    end

    assert_predicate @order.reload, :paid?
    tax_invoice = TaxInvoice.find_by(invoice_id: @invoice.id)
    assert_not_nil tax_invoice
    assert_predicate tax_invoice, :pending?
    assert_equal before + 1, enqueued_poll_jobs.size
    assert_equal [ tax_invoice.id ], enqueued_poll_jobs.last
  end

  test "중복 settle은 멱등으로 흡수된다 — paid 전환·발행 요청 정확히 1회 (SEC-5)" do
    make_ready!

    2.times do
      Orders::FulfillTaxInvoiceService.new(order: @order, payment_id: "order-fulfill-ti-1",
                                           response: { "id" => "order-fulfill-ti-1",
                                                       "status" => "PAID" },
                                           client: @client).call
    end

    assert_predicate @order.reload, :paid?
    assert_equal 1, @user.orders.tax_invoices.count
    assert_equal 1, TaxInvoice.where(invoice_id: @invoice.id).count
    assert_equal 1, @client.calls[:regist_and_issue_tax_invoice].count
    assert_equal 1, @user.payment_passes.count                  # tax_invoice 주문은 패스 발급 없음(fixture 1건 불변)
    assert_equal 10, @user.payment_passes.sole.remaining_uses
  end

  test "metadata에 invoice_id가 없으면 발행 없이 paid 확정만 수행한다" do
    order = @user.orders.create!(product: :collection_pass, item_type: :tax_invoice,
                                 amount: TaxInvoice::ISSUE_FEE, pg_order_id: "order-fulfill-ti-2")
    make_ready!

    assert_nothing_raised do
      Orders::FulfillTaxInvoiceService.new(order: order, payment_id: "order-fulfill-ti-2",
                                           client: @client).call
    end

    assert_predicate order.reload, :paid?
    assert_empty TaxInvoice.for_invoice(@invoice)
    assert_empty @client.calls.values.flatten
  end

  private

  def enqueued_poll_jobs
    ActiveJob::Base.queue_adapter.enqueued_jobs
        .select { |j| j[:job] == TaxInvoices::PollStateJob }
        .map { |j| j[:args] }
  end
end
