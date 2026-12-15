# 바로빌 SOAP 래퍼(BaroBill::ClientService) 테스트 대역 — 실호출 금지(TAX-1) 규약의 방어선.
# 서비스·컨트롤러가 기본 인자로 만드는 클라이언트에 주입하거나(생성자 client:),
# BaroBillStubbing으로 클래스 생성 경로를 가로챈다(컨트롤러·Job 내부 기본 생성 대응).
class FakeBaroBillClient
  DEFAULT_RETURNS = {
    register_corp: 1,
    check_cert_is_valid: true,
    certificate_register_url: "https://testws.baroservice.com/CERT?token=60s",
    get_corp_state: { state: 1, corp_name: "델타파트너스", type_of_business: "서비스" },
    regist_and_issue_tax_invoice: 1,
    get_tax_invoice_state: { barobill_state: 3014, nts_send_state: 4,
                             nts_send_key: "20261116123456789012345678" },
    cancel_tax_invoice: 1,
    add_user_to_corp: 1,
    partner_balance: 11_000
  }.freeze

  # 건당 단가(Q53) — charge_code 1 세금계산서·51 휴폐업조회. returns[:unit_cost] 해시로 덮어쓴다.
  DEFAULT_UNIT_COSTS = { 1 => 110, 51 => 11 }.freeze

  attr_reader :calls

  def initialize(returns: {}, raise_on: {})
    @returns = DEFAULT_RETURNS.merge(returns)
    @unit_costs = DEFAULT_UNIT_COSTS.merge(returns[:unit_cost] || {})
    @raise_on = raise_on
    @calls = Hash.new { |hash, key| hash[key] = [] }
  end

  def unit_cost(corp_num:, charge_code:)
    @calls[:unit_cost] << { corp_num:, charge_code: }
    raise @raise_on[:unit_cost] if @raise_on[:unit_cost]

    @unit_costs.fetch(charge_code)
  end

  %i[
    register_corp
    check_cert_is_valid
    certificate_register_url
    get_corp_state
    get_tax_invoice_state
    cancel_tax_invoice
    add_user_to_corp
    partner_balance
  ].each do |method_name|
    define_method(method_name) do |**kwargs|
      @calls[method_name] << kwargs
      raise @raise_on[method_name] if @raise_on[method_name]

      @returns.fetch(method_name)
    end
  end

  # TAX-1 ⑪(Q55) — 실제 바로빌은 공급받는자의 대표자명·주소가 비면 -11203·-11204로 거절한다.
  # 가드(IssueService#verify_guards!)가 결제 전에 막아야 하므로 대역도 같은 거절을 재현한다.
  # 테스트가 지정한 raise_on이 더 우선한다. 호출 기록(calls)은 정상 경로와 동일하게 남긴다.
  def regist_and_issue_tax_invoice(corp_num:, invoice:)
    @calls[:regist_and_issue_tax_invoice] << { corp_num:, invoice: }
    raise @raise_on[:regist_and_issue_tax_invoice] if @raise_on[:regist_and_issue_tax_invoice]

    invoicee = invoice[:InvoiceeParty]
    if invoicee[:CEOName].blank?
      raise BaroBill::ClientService::ApiError.new(
        code: "-11203", message: "공급받는자 대표자명이 누락되었습니다"
      )
    end
    if invoicee[:Addr].blank?
      raise BaroBill::ClientService::ApiError.new(
        code: "-11204", message: "공급받는자 주소가 누락되었습니다"
      )
    end

    @returns.fetch(:regist_and_issue_tax_invoice)
  end
end
