# 원천징수 계산기(LP-11 무료 도구 2종·INV-2·Q57 — 지급 시기별 원천징수 세율(WithholdingRate — 천분율 33/22)·
# 부가세 10%·실수령액). 공급가액 기준으로 계산하는 순수 함수 — 상태·저장 없음(P3).
# 부가세 포함 입력(총액 기준)이면 공급가액을 원 단위로 환산해 계산한다.
module Tools
  class TaxCalculatorService
    Result = Data.define(:supply_amount, :withholding_amount, :tax_amount, :net_amount, :total_amount, :received_amount, :payment_year, :withholding_per_mille)

    class InvalidAmount < StandardError; end

    VAT_RATE = 0.10

    # amount_raw: GET params 원문("1,000,000" 허용)·vat_included: 부가세 포함 총액 입력 여부.
    def self.call(amount_raw:, vat_included: false, payment_year: nil)
      new(amount_raw: amount_raw, vat_included: vat_included, payment_year: payment_year).call
    end

    def initialize(amount_raw:, vat_included:, payment_year: nil)
      @amount_raw = amount_raw.to_s.delete(",")
      @vat_included = ActiveModel::Type::Boolean.new.cast(vat_included)
      @payment_year = payment_year
    end

    def call
      supply = resolve_supply
      raise InvalidAmount, "공급가액은 1원 이상 숫자로 입력해 주세요" unless supply.positive?

      per_mille = WithholdingRate.per_mille_for(Date.new(resolve_payment_year, 1, 1))
      withholding = (supply * per_mille) / 1000  # 원 단위 절사(정수) — INV-2 산식과 동일
      tax = (supply * VAT_RATE).floor
      Result.new(
        supply_amount: supply,
        withholding_amount: withholding,
        tax_amount: tax,
        net_amount: supply - withholding,
        total_amount: supply + tax,
        received_amount: supply + tax - withholding,  # 실수령액 = 청구 총액 − 원천징수(입금 기준, INV-2와 같은 기준)
        payment_year: resolve_payment_year,
        withholding_per_mille: per_mille
      )
    end

    private

    def resolve_supply
      raw = @amount_raw.to_i
      return 0 unless raw.positive?

      @vat_included ? (raw / (1 + VAT_RATE)).round : raw  # 부가세 환산은 반올림(1,100,000→1,000,000)
    end

    # 지급 시기(연도) — 범위 밖·비어 있으면 올해(클라이언트 폼이 보내지 않는 경우의 폴백).
    def resolve_payment_year
      year = @payment_year.to_i
      year.between?(2000, 2100) ? year : Date.current.year
    end
  end
end
