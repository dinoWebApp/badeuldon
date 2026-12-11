require "test_helper"

# TAX-3/4 모델 계층 — 발행 게이트의 단일 판정점·단일 문구 출처를 검증한다.
# - TaxInvoice.feature_enabled? — TAX-4 스위치의 유일한 판정점(config.x만 읽고 ENV을 직접
#   읽지 않는다 — 초기자 단위 테스트가 ENV 파싱을 담당한다).
# - TaxInvoice::FEATURE_DISABLED_NOTICE — 꺼짐 안내 문구의 단일 출처(패널·플래시·pending
#   주문 차단이 이 상수를 쓰는 것은 컨트롤러 테스트가 검증한다).
# - User#tax_invoice_eligible? / #tax_invoice_ineligibility_notice — TAX-3 발급 자격 판정과
#   안내 문구의 단일 출처(UserTest가 아닌 TAX 도메인 관점에서 여기서 검증한다 — 패널·플래시·
#   설정 화면·서비스 예외가 같은 메서드를 쓰는지는 각 계층 테스트가 문구 일치로 확인한다).
class TaxInvoiceTest < ActiveSupport::TestCase
  # ── TAX-4 — 스위치 단일 판정점 ──
  test "feature_enabled?는 config 값을 그대로 반영한다 (TAX-4 — 모델이 ENV을 직접 읽지 않는다)" do
    with_tax_invoice_feature(true) do
      assert_predicate TaxInvoice, :feature_enabled?
    end

    with_tax_invoice_feature(false) do
      assert_not_predicate TaxInvoice, :feature_enabled?
    end
  end

  test "ENV이 true여도 config가 꺼짐이면 꺼짐이다 — 판정은 config 한 곳만 본다 (TAX-4)" do
    ENV["TAX_INVOICE_ENABLED"] = "true"

    with_tax_invoice_feature(false) do
      assert_not_predicate TaxInvoice, :feature_enabled?
    end
  ensure
    ENV.delete("TAX_INVOICE_ENABLED")
  end

  test "FEATURE_DISABLED_NOTICE 상수는 꺼짐 문구의 단일 출처다 (리뷰 W-2)" do
    assert_equal "전자세금계산서 발행은 현재 준비 중입니다.", TaxInvoice::FEATURE_DISABLED_NOTICE
  end

  # ── TAX-3 — 발급 자격 판정(Q25 — general만 발급) ──
  test "일반과세 사용자는 발급 자격이 있다 (TAX-3 정상)" do
    user = users(:delta)                                      # 기본값 general
    assert_predicate user, :tax_invoice_eligible?
  end

  test "간이과세 사용자는 발급 자격이 없다 (TAX-3 예외)" do
    user = users(:delta)
    user.tax_type = :simplified

    assert_not_predicate user, :tax_invoice_eligible?
  end

  test "면세사업자 사용자는 발급 자격이 없다 (TAX-3 예외)" do
    user = users(:delta)
    user.tax_type = :exempt

    assert_not_predicate user, :tax_invoice_eligible?
  end

  # ── TAX-3 — 안내 문구 단일 출처(리뷰 W-4 — 서비스 기준 문언) ──
  test "간이과세 안내 문구는 서비스 기준 문언에 세무 확인 고지를 포함한다 (TAX-3·LP-12)" do
    user = users(:delta)
    user.tax_type = :simplified
    notice = user.tax_invoice_ineligibility_notice

    assert_match(/받을돈에서는 간이과세자의 전자세금계산서 발급을 지원하지 않습니다/, notice)
    assert_match(/세무사에게 확인/, notice)
  end

  test "면세사업자 안내 문구는 서비스 기준 문언이다 (TAX-3·LP-12)" do
    user = users(:delta)
    user.tax_type = :exempt
    notice = user.tax_invoice_ineligibility_notice

    assert_match(/받을돈에서는 면세사업자의 전자세금계산서 발급을 지원하지 않습니다/, notice)
    assert_no_match(/간이과세/, notice)                        # 과세 유형별 문구 분리
  end

  # ── TAX-1 ⑦/TAX-2(Q50) — 단일 판정·문구 출처 ──
  test "SELF_ISSUED_NOTICE 상수는 자기 발행 차단 문구의 단일 출처다 (TAX-1 ⑦·Q50)" do
    assert_equal "거래처 사업자번호가 회원님의 사업자번호와 같아 전자세금계산서를 발행할 수 없습니다. 거래처 정보를 확인해 주세요.",
                 TaxInvoice::SELF_ISSUED_NOTICE
  end

  # TAX-2(Q50) — 국세청 승인번호 란 표기. 발행 완료는 승인번호(없으면 "-")·처리 중은 대기 안내·
  # 취소·실패는 "-"다.
  test "nts_send_key_display: issued는 승인번호를 그대로 보인다 (TAX-2)" do
    record = TaxInvoice.new(status: :issued, nts_send_key: "20261116-888888888-TESTKEY")

    assert_equal "20261116-888888888-TESTKEY", record.nts_send_key_display
  end

  test "nts_send_key_display: issued인데 승인번호가 비면 -다 (TAX-2)" do
    record = TaxInvoice.new(status: :issued, nts_send_key: nil)

    assert_equal "-", record.nts_send_key_display
  end

  test "nts_send_key_display: pending은 승인 대기 중이다 (TAX-2)" do
    record = TaxInvoice.new(status: :pending)

    assert_equal "승인 대기 중", record.nts_send_key_display
  end

  test "nts_send_key_display: failed·canceled는 -다 (TAX-2 — Q50 발행 실패 표기)" do
    assert_equal "-", TaxInvoice.new(status: :failed).nts_send_key_display
    assert_equal "-", TaxInvoice.new(status: :canceled).nts_send_key_display
  end

  # TAX-1 ⑦(Q50) — 자기 발행 판정의 단일 출처(Invoice#tax_invoice_self_issued?). 양쪽 번호는
  # 하이픈 제거 숫자로 비교하고(Client#corp_num), 회원·거래처 번호 결여는 자기 발행이 아니다.
  test "Invoice#tax_invoice_self_issued?: 거래처 번호와 회원 번호가 같으면 참이다 (TAX-1 ⑦)" do
    invoice = invoices(:delta_paid)
    invoice.user.update!(corp_num: "1234567890")
    invoice.client.update!(business_number: "123-45-67890")   # 하이픈 섞인 입력 — 정규화 후 같은 번호

    assert_predicate invoice, :tax_invoice_self_issued?
  end

  test "Invoice#tax_invoice_self_issued?: 번호가 다르면 거짓이다 (TAX-1 ⑦ 정상)" do
    invoice = invoices(:delta_paid)
    invoice.user.update!(corp_num: "1234567890")              # 거래처는 8888888888(fixture)

    assert_not_predicate invoice, :tax_invoice_self_issued?
  end

  test "Invoice#tax_invoice_self_issued?: 회원 사업자번호가 없으면 거짓이다 (TAX-1 ⑦ 경계)" do
    invoice = invoices(:delta_paid)
    invoice.user.update!(corp_num: nil)                       # 거래처 번호는 있어도 회원 번호가 판정 기준

    assert_not_predicate invoice, :tax_invoice_self_issued?
  end

  test "Invoice#tax_invoice_self_issued?: 거래처 사업자번호가 없으면 거짓이다 (TAX-1 ⑦ 경계)" do
    invoice = invoices(:delta_paid)
    invoice.user.update!(corp_num: "1234567890")
    invoice.client.update!(business_number: nil)              # 개인 거래처 — client_missing 분기 대상

    assert_not_predicate invoice, :tax_invoice_self_issued?
  end
end
