require "test_helper"

# Q57 — 원천징수 세율 단일 출처(WithholdingRate) 테스트. 2026-12-31 이전 지급분 천분율 33·
# 2027-01-01 이후 지급분 천분율 22(소득세법 제129조 개정). 경계 날짜와 nil(오늘 기준) 폴백·
# 라벨·선택지·연도 옵션을 검증한다. 외부 API 호출 없음.
class WithholdingRateTest < ActiveSupport::TestCase
  test "per_mille_for — 경계: 2026-12-31은 33·2027-01-01부터 22다" do
    assert_equal 33, WithholdingRate.per_mille_for(Date.new(2026, 12, 31))
    assert_equal 22, WithholdingRate.per_mille_for(Date.new(2027, 1, 1))
    assert_equal 22, WithholdingRate.per_mille_for(Date.new(2028, 6, 1))
  end

  test "per_mille_for(nil) — 오늘 날짜 기준 폴백" do
    travel_to(Time.zone.parse("2026-12-31 09:00")) do
      assert_equal 33, WithholdingRate.per_mille_for(nil)
    end
    travel_to(Time.zone.parse("2027-01-01 00:00")) do
      assert_equal 22, WithholdingRate.per_mille_for(nil)
    end
  end

  test "상수 — 기준일·선택지 옵션이다" do
    assert_equal Date.new(2027, 1, 1), WithholdingRate::REDUCED_START_ON
    assert_equal [ 33, 22 ], WithholdingRate::OPTIONS
  end

  test "label — 33은 3.3%·22는 2.2%다" do
    assert_equal "3.3%", WithholdingRate.label(33)
    assert_equal "2.2%", WithholdingRate.label(22)
  end

  test "option_label — 지급 시기 선택지 문구다" do
    assert_equal "2026년 지급분(3.3%)", WithholdingRate.option_label(33)
    assert_equal "2027년 이후 지급분(2.2%)", WithholdingRate.option_label(22)
  end

  test "year_options — [연도, 천분율] 쌍 목록이다" do
    assert_equal [ [ 2026, 33 ], [ 2027, 22 ] ], WithholdingRate.year_options
  end
end
