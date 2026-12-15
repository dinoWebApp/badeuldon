require "test_helper"
require_relative "../../test_helpers/baro_bill_stubbing"
require_relative "../../test_helpers/fake_baro_bill_client"

# 발행 수수료 주문 생성(TaxInvoices::CreateOrderService — Q21·W-2) 테스트.
# 300원 고정(Q21 상수 단일 출처)·pending 주문 재사용 멱등·metadata.invoice_id 결합·
# TAX-3 부적격 사용자 주문 미생성(결제 전 차단 — ③ 핵심 지점)을 검증한다.
class TaxInvoices::CreateOrderServiceTest < ActiveSupport::TestCase
  include BaroBillStubbing

  setup do
    @invoice = invoices(:delta_paid)
    complete_client_tax_info!(@invoice.client)   # 발행 가능한 거래처 전제(TAX-1 ⑪)
  end

  # Q53 — CreateOrderService가 결제 전 DepositGuard로 예치금을 확인한다. 잔액 여유(11,000원)
  # 대역으로 감싸 기존 주문 생성·멱등 단언은 그대로 유지한다.
  test "300원 tax_invoice 주문을 만들고 metadata에 invoice_id를 기록한다 (Q21)" do
    user = users(:gamma)
    invoice = @invoice

    order = nil
    with_baro_bill_client(FakeBaroBillClient.new) do
      order = TaxInvoices::CreateOrderService.call(user: user, invoice: invoice)
    end

    assert_predicate order, :pending?
    assert_predicate order, :tax_invoice?
    assert_equal TaxInvoice::ISSUE_FEE, order.amount            # 300원 고정 — 상수 단일 출처
    assert_equal invoice.id, order.metadata["invoice_id"]
    assert_predicate order.pg_order_id, :present?
  end

  test "대기 주문이 있으면 재사용한다 — 연타에도 주문이 누적되지 않는다 (멱등)" do
    user = users(:gamma)
    invoice = invoices(:delta_paid)
    first = nil
    with_baro_bill_client(FakeBaroBillClient.new) do
      first = TaxInvoices::CreateOrderService.call(user: user, invoice: invoice)
    end

    assert_no_difference -> { user.orders.count } do
      second = nil
      with_baro_bill_client(FakeBaroBillClient.new) do
        second = TaxInvoices::CreateOrderService.call(user: user, invoice: invoice)
      end
      assert_equal first.id, second.id
    end
  end

  test "다른 청구의 pending 주문은 재사용하지 않는다" do
    user = users(:delta)
    invoice_a = invoices(:delta_paid)
    invoice_b = invoices(:delta_partially_paid)
    first = nil
    with_baro_bill_client(FakeBaroBillClient.new) do
      first = TaxInvoices::CreateOrderService.call(user: user, invoice: invoice_a)
    end

    second = nil
    with_baro_bill_client(FakeBaroBillClient.new) do
      second = TaxInvoices::CreateOrderService.call(user: user, invoice: invoice_b)
    end

    assert_not_equal first.id, second.id
    assert_equal invoice_b.id, second.metadata["invoice_id"]
  end

  # TAX-3 ③(2026-11-24·Q25) — 부적격 사용자의 주문은 만들지 않는다. 300원이 결제되기 전
  # 차단하는 핵심 지점이며 예외 message는 User 단일 출처 문구다(컨트롤러가 안내로 수렴).
  test "TAX-3: 간이과세 사용자는 주문을 만들지 않고 IneligibleUser다" do
    user = users(:gamma)
    user.update!(tax_type: :simplified)

    error = assert_raises(TaxInvoices::CreateOrderService::IneligibleUser) do
      TaxInvoices::CreateOrderService.call(user: user, invoice: invoices(:delta_paid))
    end

    assert_equal user.tax_invoice_ineligibility_notice, error.message
    assert_empty user.orders.tax_invoices
  end

  test "TAX-3: 면세사업자 사용자도 주문을 만들지 않고 IneligibleUser다" do
    user = users(:gamma)
    user.update!(tax_type: :exempt)

    error = assert_raises(TaxInvoices::CreateOrderService::IneligibleUser) do
      TaxInvoices::CreateOrderService.call(user: user, invoice: invoices(:delta_paid))
    end

    assert_equal user.tax_invoice_ineligibility_notice, error.message
    assert_empty user.orders.tax_invoices
  end

  # TAX-1 ⑦(Q50) — 자기 발행(공급받는자 사업자번호 = 공급자)은 결제(300원) 전에 주문을
  # 만들지 않고 차단한다(③ 핵심 지점). 문구는 TaxInvoice::SELF_ISSUED_NOTICE 단일 출처.
  test "TAX-1 ⑦: 자기 발행 청구는 주문을 만들지 않고 SelfRecipient다" do
    user = users(:delta)                                      # 자기 발행 판정은 청구 소유 회원 기준이다
    user.update!(corp_num: "1234567890")
    invoice = invoices(:delta_paid)
    invoice.client.update!(business_number: "123-45-67890")   # 하이픈 섞인 입력도 같은 번호로 판정

    error = assert_raises(TaxInvoices::CreateOrderService::SelfRecipient) do
      TaxInvoices::CreateOrderService.call(user: user, invoice: invoice)
    end

    assert_equal TaxInvoice::SELF_ISSUED_NOTICE, error.message
    assert_empty user.orders.pending.tax_invoices            # 주문 미생성(사용자 스코프 0건)
  end

  # TAX-1 ⑪(Q55) — 거래처(공급받는자) 대표자명·주소가 비면 바로빌 -11203 거절로 이어지므로
  # 결제(300원) 전에 주문을 만들지 않고 차단한다. 문구는 TaxInvoice 상수 단일 출처.
  test "TAX-1 ⑪: 거래처 대표자명·주소 미입력은 주문을 만들지 않고 ClientInfoIncomplete다" do
    user = users(:delta)
    invoice = invoices(:delta_partially_paid)

    assert_raises(TaxInvoices::CreateOrderService::ClientInfoIncomplete) do
      with_client_tax_info_incomplete(invoice.client) do
        TaxInvoices::CreateOrderService.call(user: user, invoice: invoice)
      end
    end

    assert_empty user.orders.pending.tax_invoices            # 주문 미생성(사용자 스코프 0건)
  end

  test "TAX-1 ⑪: 대표자명만 비워도 ClientInfoIncomplete다" do
    user = users(:delta)
    @invoice.client.update!(ceo_name: nil)

    error = assert_raises(TaxInvoices::CreateOrderService::ClientInfoIncomplete) do
      TaxInvoices::CreateOrderService.call(user: user, invoice: @invoice)
    end

    assert_equal TaxInvoice::CLIENT_INFO_INCOMPLETE_NOTICE, error.message
  end

  # 판정 순서(브리핑 ③·PRD ⑪) — 거래처 대표자명·주소 없음이 자기 발행보다 먼저다.
  test "TAX-1 ⑪: 정보 미입력 + 자기 발행은 ClientInfoIncomplete가 먼저다" do
    user = users(:delta)
    user.update!(corp_num: "1234567890")
    @invoice.client.update!(business_number: "123-45-67890", ceo_name: nil, corp_addr: nil)

    error = assert_raises(TaxInvoices::CreateOrderService::ClientInfoIncomplete) do
      TaxInvoices::CreateOrderService.call(user: user, invoice: @invoice)
    end

    assert_equal TaxInvoice::CLIENT_INFO_INCOMPLETE_NOTICE, error.message
    assert_empty user.orders.pending.tax_invoices
  end
end
