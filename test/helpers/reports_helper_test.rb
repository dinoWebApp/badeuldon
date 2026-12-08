require "test_helper"

# ReportsHelper(DASH-5·DESIGN-6) — 모바일 금액 라벨 축약 표기 compact_amount 단위 테스트.
# 모든 결과는 항상 5자 이하(단위 천·만·억, 쉼표 없음)를 계약으로 고정한다.
class ReportsHelperTest < ActionView::TestCase
  include ReportsHelper

  test "0은 '0'으로 표기한다" do
    assert_equal "0", compact_amount(0)
  end

  test "1만 미만은 천 단위 소수 1자리(.0은 생략)로 표기한다" do
    assert_equal "0.5천", compact_amount(500)
    assert_equal "3천", compact_amount(3_000)
    assert_equal "5.5천", compact_amount(5_500)
  end

  test "1만 이상 1억 미만은 정수 만으로 반올림해 표기한다" do
    assert_equal "1만", compact_amount(11_000)
    assert_equal "11만", compact_amount(110_000)
    assert_equal "123만", compact_amount(1_234_567)
    assert_equal "1100만", compact_amount(11_000_000)
    assert_equal "1235만", compact_amount(12_345_678)
  end

  test "1억 이상은 억 단위 소수 1자리(정수부 3자리면 소수 생략)로 표기한다" do
    assert_equal "1.2억", compact_amount(123_456_789)
    assert_equal "123억", compact_amount(12_345_678_901)
  end

  test "모든 경계에서 결과는 5자 이하다" do
    boundaries = [ 9_999, 9_999_999, 99_999_999, 999_999_999, 9_999_999_999, 99_999_999_999 ]
    boundaries.each do |amount|
      result = compact_amount(amount)
      assert_operator result.length, :<=, 5, "compact_amount(#{amount}) = '#{result}' — 5자 초과"
    end
  end
end
