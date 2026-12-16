require "test_helper"

module Tools
  class TaxCalculatorServiceTest < ActiveSupport::TestCase
    # LP-11 무료 도구 2종 — 원천징수 계산기(Q57 — 세율은 지급 연도 기준)·부가세 10%·실수령액.
    # 순수 함수(P3). 기존 기댓값은 payment_year: "2026"으로 핀 고정해 날짜 폭탄을 막는다.
    test "기본 계산 — 공급가액 1,000,000" do
      result = TaxCalculatorService.call(amount_raw: "1000000", payment_year: "2026")
      assert_equal 2026, result.payment_year
      assert_equal 33, result.withholding_per_mille
      assert_equal 1_000_000, result.supply_amount
      assert_equal 33_000, result.withholding_amount
      assert_equal 100_000, result.tax_amount
      assert_equal 967_000, result.net_amount
      assert_equal 1_100_000, result.total_amount
      # 실수령액 = 청구 총액 − 원천징수(입금 기준) — 화면 강조 값
      assert_equal 1_067_000, result.received_amount
    end

    test "부가세 포함 총액 1,000,000 — received_amount 970,000·net_amount 879,091 (§7 5)" do
      result = TaxCalculatorService.call(amount_raw: "1000000", vat_included: "true", payment_year: "2026")
      assert_equal 909_091, result.supply_amount
      assert_equal 90_909, result.tax_amount
      assert_equal 1_000_000, result.total_amount
      assert_equal 30_000, result.withholding_amount
      assert_equal 970_000, result.received_amount
      assert_equal 879_091, result.net_amount
    end

    test "콤마 포함 입력 처리" do
      assert_equal 967_000, TaxCalculatorService.call(amount_raw: "1,000,000", payment_year: "2026").net_amount
    end

    test "부가세 포함 입력 — 총액 1,100,000이면 공급가액 1,000,000 환산" do
      result = TaxCalculatorService.call(amount_raw: "1100000", vat_included: "true", payment_year: "2026")
      assert_equal 1_000_000, result.supply_amount
      assert_equal 33_000, result.withholding_amount
      assert_equal 967_000, result.net_amount
      assert_equal 1_067_000, result.received_amount
    end

    test "부가세 미포함 플래그는 총액을 그대로 공급가액으로 취급" do
      result = TaxCalculatorService.call(amount_raw: "1100000", vat_included: "false")
      assert_equal 1_100_000, result.supply_amount
    end

    test "절사 반올림 — 원 단위 floor (INV-2 산식 동일)" do
      result = TaxCalculatorService.call(amount_raw: "99999", payment_year: "2026")
      assert_equal 3299, result.withholding_amount      # 3299.967 → 3299
      assert_equal 9999, result.tax_amount              # 9999.9 → 9999
    end

    # ── Q57 — 2027년 이후 지급분은 천분율 22 ──

    test "2027 지급 — 공급가액 1,000,000은 22‰로 계산된다" do
      result = TaxCalculatorService.call(amount_raw: "1000000", payment_year: "2027")
      assert_equal 2027, result.payment_year
      assert_equal 22, result.withholding_per_mille
      assert_equal 22_000, result.withholding_amount
      assert_equal 978_000, result.net_amount
      assert_equal 1_078_000, result.received_amount
    end

    test "2027 지급 — 부가세 포함 총액 1,000,000은 20,000 원천징수다" do
      result = TaxCalculatorService.call(amount_raw: "1000000", vat_included: "true", payment_year: "2027")
      assert_equal 20_000, result.withholding_amount
      assert_equal 980_000, result.received_amount
      assert_equal 889_091, result.net_amount
    end

    test "2027 지급 — 절사 경계 99,999는 2,199다" do
      result = TaxCalculatorService.call(amount_raw: "99999", payment_year: "2027")
      assert_equal 2199, result.withholding_amount
    end

    # ── Q57 — payment_year 폴백(올해 기준) ──

    test "payment_year nil은 올해 세율을 쓴다" do
      travel_to(Time.zone.parse("2026-12-31 09:00")) do
        assert_equal 33_000, TaxCalculatorService.call(amount_raw: "1000000").withholding_amount
      end
      travel_to(Time.zone.parse("2027-01-01 00:00")) do
        result = TaxCalculatorService.call(amount_raw: "1000000")
        assert_equal 2027, result.payment_year
        assert_equal 22, result.withholding_per_mille
        assert_equal 22_000, result.withholding_amount
      end
    end

    test "payment_year 빈 값·비숫자·범위 밖은 올해로 폴백한다" do
      travel_to(Time.zone.parse("2026-12-31 09:00")) do
        [ nil, "", "abc", "1999", "9999" ].each do |raw|
          result = TaxCalculatorService.call(amount_raw: "1000000", payment_year: raw)
          assert_equal 2026, result.payment_year
          assert_equal 33_000, result.withholding_amount
        end
      end
    end

    test "0·음수·비숫자 입력은 InvalidAmount" do
      assert_raises(TaxCalculatorService::InvalidAmount) { TaxCalculatorService.call(amount_raw: "0") }
      assert_raises(TaxCalculatorService::InvalidAmount) { TaxCalculatorService.call(amount_raw: "-100") }
      assert_raises(TaxCalculatorService::InvalidAmount) { TaxCalculatorService.call(amount_raw: "") }
      assert_raises(TaxCalculatorService::InvalidAmount) { TaxCalculatorService.call(amount_raw: "abc") }
    end
  end
end
