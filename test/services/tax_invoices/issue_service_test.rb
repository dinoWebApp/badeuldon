require "test_helper"
require_relative "../../test_helpers/fake_baro_bill_client"

# 전자세금계산서 발행(TAX-1 — 03_implementation §IssueService) 서비스 테스트.
# 가드 사슬 5종·휴폐업 차단·정상 경로(레코드·mgt_num·폴링 인계)·C-3 품목 합계 정합을 검증한다.
# 바로빌 SOAP는 FakeBaroBillClient 주입으로 대체한다(실호출 금지).
class TaxInvoices::IssueServiceTest < ActiveSupport::TestCase
  setup do
    @user = users(:delta)
    make_ready!(@user)
    @invoice = invoices(:delta_paid)                       # paid 청구(subtotal 100_000·tax 10_000)
    complete_client_tax_info!(@invoice.client)             # 발행 가능한 거래처 전제(TAX-1 ⑪)
    @order = @user.orders.create!(product: :collection_pass, item_type: :tax_invoice,
                                  amount: TaxInvoice::ISSUE_FEE, pg_order_id: SecureRandom.uuid,
                                  status: :paid, metadata: { invoice_id: @invoice.id })
    @client = FakeBaroBillClient.new
  end

  test "정상 경로 — 발행 기록 생성·mgt_num 채번·폴링 잡 인계 (TAX-1·TAX-2)" do
    tax_invoice = nil
    before = enqueued_poll_jobs.size
    tax_invoice = TaxInvoices::IssueService.new(invoice: @invoice, order: @order,
                                                client: @client).call
    assert_equal before + 1, enqueued_poll_jobs.size
    assert_equal [ tax_invoice.id ], enqueued_poll_jobs.last

    assert_predicate tax_invoice, :pending?
    assert_equal "TI#{@user.id}I#{@invoice.id}", tax_invoice.mgt_num
    assert_equal @invoice.subtotal, tax_invoice.supply_total
    assert_equal @invoice.tax_amount, tax_invoice.tax_total
    assert_equal @invoice.total_amount, tax_invoice.grand_total
    assert_equal @invoice.settled_paid_on, tax_invoice.write_date
    assert_equal @order.id, tax_invoice.order_id
    assert_equal [ { corp_num: @user.corp_num, check_corp_num: "8888888888" } ],
                 @client.calls[:get_corp_state]
    assert_equal 1, @client.calls[:regist_and_issue_tax_invoice].count
  end

  test "가드: 발행 설정 미완료(공동인증서 미마킹)는 GuardFailed다" do
    @user.update!(barobill_cert_registered: false)

    error = assert_raises(TaxInvoices::IssueService::GuardFailed) do
      TaxInvoices::IssueService.new(invoice: @invoice, order: @order, client: @client).call
    end

    assert_match(/발행 설정을 먼저 완료/, error.message)
    assert_empty @client.calls.values.flatten
  end

  # TAX-3 ④(2026-11-24·Q25) — 결제 완료 뒤 경로의 최종 방어선. 자격 가드는 가드 사슬의
  # 맨 앞이므로 설정 미완료가 함께 있어도 자격 문구가 먼저 나오고, 기록·바로빌 호출은 없다.
  test "가드(TAX-3): 간이과세 사용자는 GuardFailed다 — 기록·바로빌 호출 없음" do
    @user.update!(tax_type: :simplified)

    error = assert_raises(TaxInvoices::IssueService::GuardFailed) do
      TaxInvoices::IssueService.new(invoice: @invoice, order: @order, client: @client).call
    end

    assert_equal @user.tax_invoice_ineligibility_notice, error.message
    assert_nil TaxInvoice.find_by(invoice_id: @invoice.id)      # 발행 레코드 미생성
    assert_empty @client.calls.values.flatten                    # SOAP 미호출
  end

  test "가드(TAX-3): 면세사업자 사용자도 GuardFailed다" do
    @user.update!(tax_type: :exempt)

    error = assert_raises(TaxInvoices::IssueService::GuardFailed) do
      TaxInvoices::IssueService.new(invoice: @invoice, order: @order, client: @client).call
    end

    assert_equal @user.tax_invoice_ineligibility_notice, error.message
    assert_nil TaxInvoice.find_by(invoice_id: @invoice.id)
    assert_empty @client.calls.values.flatten
  end

  test "가드(TAX-3): 자격 가드는 설정 미완료 가드보다 앞선다 — 부적격+미설정은 자격 문구다" do
    @user.update!(tax_type: :simplified, barobill_cert_registered: false)

    error = assert_raises(TaxInvoices::IssueService::GuardFailed) do
      TaxInvoices::IssueService.new(invoice: @invoice, order: @order, client: @client).call
    end

    assert_equal @user.tax_invoice_ineligibility_notice, error.message
    assert_no_match(/발행 설정을 먼저 완료/, error.message)
  end

  # TAX-1 ⑪(Q55) — 거래처(공급받는자) 대표자명·주소 미입력은 결제 뒤 실패가 되지 않게
  # 최종 방어선에서도 차단한다. 기록·바로빌 호출 없음.
  test "가드(TAX-1 ⑪): 거래처 대표자명 누락은 GuardFailed다 — 기록·호출 없음" do
    @invoice.client.update!(ceo_name: nil)

    error = assert_raises(TaxInvoices::IssueService::GuardFailed) do
      TaxInvoices::IssueService.new(invoice: @invoice, order: @order, client: @client).call
    end

    assert_equal TaxInvoice::CLIENT_INFO_INCOMPLETE_NOTICE, error.message
    assert_nil TaxInvoice.find_by(invoice_id: @invoice.id)
    assert_empty @client.calls.values.flatten
  end

  test "가드(TAX-1 ⑪): 거래처 주소 누락도 GuardFailed다 — 기록·호출 없음" do
    @invoice.client.update!(corp_addr: nil)

    error = assert_raises(TaxInvoices::IssueService::GuardFailed) do
      TaxInvoices::IssueService.new(invoice: @invoice, order: @order, client: @client).call
    end

    assert_equal TaxInvoice::CLIENT_INFO_INCOMPLETE_NOTICE, error.message
    assert_nil TaxInvoice.find_by(invoice_id: @invoice.id)
    assert_empty @client.calls.values.flatten
  end

  # 판정 순서(브리핑 ③) — 거래처 사업자번호 없음 > 거래처 대표자명·주소 없음.
  test "가드(TAX-1 ⑪): 거래처 사업자번호 없음 + 정보 미입력은 사업자번호 문구가 먼저다" do
    @invoice.client.update!(business_number: nil, ceo_name: nil, corp_addr: nil)

    error = assert_raises(TaxInvoices::IssueService::GuardFailed) do
      TaxInvoices::IssueService.new(invoice: @invoice, order: @order, client: @client).call
    end

    assert_match(/개인 거래처는 비대상/, error.message)
    assert_no_match(/거래처의 대표자명/, error.message)
  end

  # TAX-1 ⑪(Q55) — 정상 발행 요청 본문: 관리번호는 정발급 공급자에만 넣고, 공급받는자는
  # 거래처 값을 그대로 실는다(바로빌 -11203 결제 뒤 실패 방지의 데이터 근거).
  test "정상 발행 요청 본문 — InvoiceeParty에 MgtNum이 없고 거래처 값이 채워진다" do
    TaxInvoices::IssueService.new(invoice: @invoice, order: @order, client: @client).call

    payload = @client.calls[:regist_and_issue_tax_invoice].sole[:invoice]
    assert_not payload[:InvoiceeParty].key?(:MgtNum)
    assert_equal "TI#{@user.id}I#{@invoice.id}", payload[:InvoicerParty][:MgtNum]
    client = @invoice.client
    assert_equal client.corp_num, payload[:InvoiceeParty][:CorpNum]
    assert_equal client.ceo_name, payload[:InvoiceeParty][:CEOName]
    assert_equal client.corp_addr, payload[:InvoiceeParty][:Addr]
    assert_equal client.contact_name, payload[:InvoiceeParty][:ContactName]
  end

  test "가드: 거래처 사업자번호 없음(개인 거래처)은 GuardFailed다" do
    clients(:delta_main).update!(business_number: nil)
    @invoice.client.reload

    error = assert_raises(TaxInvoices::IssueService::GuardFailed) do
      TaxInvoices::IssueService.new(invoice: @invoice, order: @order, client: @client).call
    end

    assert_match(/개인 거래처는 비대상/, error.message)
  end

  test "가드: 주문 미결제(paid 아님)는 GuardFailed다" do
    @order.update!(status: :pending)

    error = assert_raises(TaxInvoices::IssueService::GuardFailed) do
      TaxInvoices::IssueService.new(invoice: @invoice, order: @order, client: @client).call
    end

    assert_match(/결제가 완료되지 않았습니다/, error.message)
  end

  test "가드: 수금 마감 전 청구(paid 아님)는 GuardFailed다" do
    invoice = invoices(:delta_issued)

    error = assert_raises(TaxInvoices::IssueService::GuardFailed) do
      TaxInvoices::IssueService.new(invoice: invoice, order: @order, client: @client).call
    end

    assert_match(/수금이 마감된 청구서만/, error.message)
  end

  test "가드: 이미 발행 요청된 청구는 GuardFailed다 — canceled 레코드도 재발행을 막는다" do
    TaxInvoice.create!(invoice: @invoice, user: @user, mgt_num: "TI-CANCELED-1",
                       status: :canceled, supply_total: 100_000, tax_total: 10_000,
                       grand_total: 110_000)

    error = assert_raises(TaxInvoices::IssueService::GuardFailed) do
      TaxInvoices::IssueService.new(invoice: @invoice, order: @order, client: @client).call
    end

    assert_match(/이미 발행 요청된 청구서입니다/, error.message)
  end

  # TAX-2(Q50) — 발행 직전 폐업 차단은 기록 생성 뒤에 일어난다 — 기록을 failed로 확정한다
  # (P4 — 발행 요청·결과 전부 기록). 발행 요청·폴링 인큐는 없다.
  test "TAX-2: 거래처가 폐업(state 3)이면 기록 failed·발행 요청·폴링 인큐 없이 차단한다" do
    before = enqueued_poll_jobs.size
    client = FakeBaroBillClient.new(returns: { get_corp_state: { state: 3, corp_name: "폐업처" } })

    error = assert_raises(TaxInvoices::IssueService::GuardFailed) do
      TaxInvoices::IssueService.new(invoice: @invoice, order: @order, client: client).call
    end

    assert_match(/폐업 상태여서 발행할 수 없습니다/, error.message)
    assert_empty client.calls[:regist_and_issue_tax_invoice]   # 전송 미수행
    tax_invoice = TaxInvoice.find_by(invoice_id: @invoice.id)
    assert_not_nil tax_invoice
    assert_predicate tax_invoice, :failed?
    assert_equal before, enqueued_poll_jobs.size
  end

  # C-3 — 별건 모드: Σ품목.Amount == AmountTotal(=subtotal)·Σ품목.Tax == TaxTotal.
  # 다중 행에서 행별 10% 반올림 잔액이 마지막 행으로 수렴한다(정수 연산 — Float 배제).
  test "C-3: 별건 모드 다중 품목의 Σ품목 금액이 총액 상위 필드와 정확히 일치한다" do
    invoice = create_paid_invoice(tax_mode: :separate, rows: [ [ 1, 33_333 ], [ 2, 10_000 ], [ 1, 7_777 ] ])
    tax_invoice = TaxInvoices::IssueService.new(invoice: invoice, order: @order, client: @client).call

    rows = captured_line_items(invoice)
    assert_equal invoice.subtotal, rows.sum { |r| r[:Amount].to_i }
    assert_equal invoice.tax_amount, rows.sum { |r| r[:Tax].to_i }
    assert_equal invoice.subtotal, tax_invoice.reload.supply_total
  end

  # C-3 — 포함 모드: 행 총액을 11분해한 공급가액 합계가 invoice.subtotal과 정확히 일치한다
  # (행에 세포함 총액을 그대로 Amount로 보내던 교정 전 버그의 회귀 방지).
  test "C-3: 부가세 포함 모드의 Σ품목 금액이 총액 상위 필드와 정확히 일치한다" do
    invoice = create_paid_invoice(tax_mode: :included, rows: [ [ 1, 33_333 ], [ 2, 10_000 ] ])
    TaxInvoices::IssueService.new(invoice: invoice, order: @order, client: @client).call

    rows = captured_line_items(invoice)
    assert_equal invoice.subtotal, rows.sum { |r| r[:Amount].to_i }
    assert_equal invoice.tax_amount, rows.sum { |r| r[:Tax].to_i }
  end

  test "C-3: 단일 품목 경계 — 포함 모드에서도 잔액 조정으로 합계가 일치한다" do
    invoice = create_paid_invoice(tax_mode: :included, rows: [ [ 3, 12_345 ] ])
    TaxInvoices::IssueService.new(invoice: invoice, order: @order, client: @client).call

    rows = captured_line_items(invoice)
    assert_equal invoice.subtotal, rows.sum { |r| r[:Amount].to_i }
    assert_equal invoice.tax_amount, rows.sum { |r| r[:Tax].to_i }
  end

  # TAX-2(Q50) — 바로빌이 발행 요청을 명시 거절(음수 코드)하면 발행되지 않았음이 확실하므로
  # 기록을 failed로 확정한다. 예외는 그대로 올라 호출부(Fulfill 계층)의 로그를 유지한다.
  test "TAX-2: 발행 요청 명시 거절(음수 코드)은 기록 failed·예외 올라감·폴링 인큐 없다" do
    before = enqueued_poll_jobs.size
    client = FakeBaroBillClient.new(raise_on: { regist_and_issue_tax_invoice:
      BaroBill::ClientService::ApiError.new(code: "-871202", message: "전송 실패") })

    assert_raises(BaroBill::ClientService::ApiError) do
      TaxInvoices::IssueService.new(invoice: @invoice, order: @order, client: client).call
    end

    assert_predicate @order.reload, :paid?                     # 결제 성립은 되돌리지 않는다
    tax_invoice = TaxInvoice.find_by(invoice_id: @invoice.id)  # P4 — 발행 요청 직전 기록은 남는다
    assert_not_nil tax_invoice
    assert_predicate tax_invoice, :failed?
    assert_equal before, enqueued_poll_jobs.size               # 재시도 소진 확정이 아니라 즉시 실패
  end

  # TAX-2(Q50) — 전송 오류(SOAP)는 발행됐는지 알 수 없어 기록은 pending 유지·폴링 잡이 확정한다.
  test "TAX-2: 발행 요청 전송 오류(SOAP)는 기록 pending 유지·폴링 잡 1회 인큐·예외 올라감" do
    before = enqueued_poll_jobs.size
    client = FakeBaroBillClient.new(raise_on: { regist_and_issue_tax_invoice:
      BaroBill::ClientService::ApiError.new(code: "SOAP", message: "전송 오류") })

    assert_raises(BaroBill::ClientService::ApiError) do
      TaxInvoices::IssueService.new(invoice: @invoice, order: @order, client: client).call
    end

    assert_predicate @order.reload, :paid?
    tax_invoice = TaxInvoice.find_by(invoice_id: @invoice.id)
    assert_not_nil tax_invoice
    assert_predicate tax_invoice, :pending?
    assert_equal before + 1, enqueued_poll_jobs.size           # 그 기록으로 정확히 1회 인큐
    assert_equal [ tax_invoice.id ], enqueued_poll_jobs.last
  end

  # TAX-1 ⑦(Q50) — 자기 발행(공급받는자 = 공급자)은 가드 사슬의 최종 방어선에서 차단한다.
  # 기록·바로빌 호출 없음(결제 전에도 막히지만 결제 뒤 경로의 이중 방어다).
  test "가드(TAX-1 ⑦): 자기 발행(거래처 번호 = 회원 번호)은 GuardFailed다 — 기록·호출 없음" do
    @invoice.client.update!(business_number: "123-45-67890")   # 하이픈 섞인 입력도 같은 번호로 판정

    error = assert_raises(TaxInvoices::IssueService::GuardFailed) do
      TaxInvoices::IssueService.new(invoice: @invoice, order: @order, client: @client).call
    end

    assert_equal TaxInvoice::SELF_ISSUED_NOTICE, error.message
    assert_nil TaxInvoice.find_by(invoice_id: @invoice.id)
    assert_empty @client.calls.values.flatten
  end

  # TAX-2(Q50) — 휴폐업 조회 오류는 발행 요청을 보내지 않았으므로 무조건 failed 확정.
  # 음수 코드·SOAP 전송 오류 어느 쪽이든 상태를 알 수 없어도 발행은 시작 전이다.
  test "TAX-2: 휴폐업 조회 오류(음수 코드)는 기록 failed·발행 요청 없음·폴링 인큐 없다" do
    before = enqueued_poll_jobs.size
    client = FakeBaroBillClient.new(raise_on: { get_corp_state:
      BaroBill::ClientService::ApiError.new(code: "-50009", message: "조회 실패") })

    assert_raises(BaroBill::ClientService::ApiError) do
      TaxInvoices::IssueService.new(invoice: @invoice, order: @order, client: client).call
    end

    tax_invoice = TaxInvoice.find_by(invoice_id: @invoice.id)
    assert_not_nil tax_invoice
    assert_predicate tax_invoice, :failed?
    assert_empty client.calls[:regist_and_issue_tax_invoice]
    assert_equal before, enqueued_poll_jobs.size
  end

  test "TAX-2: 휴폐업 조회 오류(SOAP)도 기록 failed·발행 요청 없음·폴링 인큐 없다" do
    before = enqueued_poll_jobs.size
    client = FakeBaroBillClient.new(raise_on: { get_corp_state:
      BaroBill::ClientService::ApiError.new(code: "SOAP", message: "전송 오류") })

    assert_raises(BaroBill::ClientService::ApiError) do
      TaxInvoices::IssueService.new(invoice: @invoice, order: @order, client: client).call
    end

    assert_predicate TaxInvoice.find_by(invoice_id: @invoice.id), :failed?
    assert_empty client.calls[:regist_and_issue_tax_invoice]
    assert_equal before, enqueued_poll_jobs.size
  end

  private

  def make_ready!(user)
    user.update!(corp_num: "1234567890", corp_name: "델타디자인", ceo_name: "김델타",
                 corp_addr: "서울시 강남구 테헤란로 1", contact_name: "김델타",
                 barobill_id: "bd#{format('%018d', user.id)}", barobill_cert_registered: true)
  end

  def captured_line_items(invoice)
    payload = @client.calls[:regist_and_issue_tax_invoice].sole[:invoice]
    assert_equal invoice.subtotal.to_s, payload[:AmountTotal]
    assert_equal invoice.tax_amount.to_s, payload[:TaxTotal]
    payload[:TaxInvoiceTradeLineItems].map { |row| { Amount: row[:Amount], Tax: row[:Tax] } }
  end

  # paid 청구를 품목 행 구성으로 만든다 — 금액 컬럼은 Invoice.compute_amounts 산식 스냅샷.
  # 품목은 생성 시점 nested attributes로 넣는다(청구 생성 검증 — 행 1개 이상).
  def create_paid_invoice(tax_mode:, rows:)
    invoice = Invoice.create!(
      user: @user, client: @invoice.client, status: :paid,
      issue_number: "BD-TAXTEST-#{rows.hash.abs}", due_on: Date.current,
      tax_mode: tax_mode, withholding_enabled: false,
      issuer_display_name: "테스트발행자", bank_name: "신한은행",
      account_number: "110-234-567890", account_holder: "김델타",
      items_attributes: rows.map { |(quantity, unit_price)|
        { description: "테스트 품목 #{quantity}x#{unit_price}", quantity: quantity,
          unit_price: unit_price }
      },
      **amounts_for(rows, tax_mode)
    )
    invoice
  end

  def amounts_for(rows, tax_mode)
    Invoice.compute_amounts(rows.map { |q, p| q * p }, tax_mode: tax_mode,
                            withholding_enabled: false, withholding_rate_per_mille: 33)
           .slice(:subtotal, :tax_amount, :total_amount, :withholding_amount, :net_amount)
  end

  def job_enqueued_args(job_class)
    enqueued_jobs.select { |j| j[:job] == job_class }.sole.fetch(:args)
  end

  def enqueued_poll_jobs
    ActiveJob::Base.queue_adapter.enqueued_jobs
        .select { |j| j[:job] == TaxInvoices::PollStateJob }
        .map { |j| j[:args] }
  end
end
