require "test_helper"

# 약속 라벨 헬퍼(App::PromisesHelper — §7 67 BLOCKER 회귀) 단위 테스트.
# refusal 포함 5종 라벨 반환과 미등록 kind 입력 시 KeyError(500) 대신 humanize 폴백을 고정한다.
class App::PromisesHelperTest < ActionView::TestCase
  include App::PromisesHelper

  StubPromise = Struct.new(:kind)

  test "약속 종류 5종(refusal 포함)은 한글 라벨을 반환한다 (PROMISE-1·VIEW-7·§7 67)" do
    assert_equal "이번 주 내에 입금할게요", promise_kind_label(StubPromise.new("this_week"))
    assert_equal "입금 예정일 지정", promise_kind_label(StubPromise.new("date_selected"))
    assert_equal "이미 입금했어요", promise_kind_label(StubPromise.new("paid_report"))
    assert_equal "문의·이의 있어요", promise_kind_label(StubPromise.new("inquiry"))
    assert_equal "추가 안내 수신 거부", promise_kind_label(StubPromise.new("refusal"))
  end

  test "미등록 kind도 KeyError 없이 humanize 문자열로 폴백한다 (§7 67 방어)" do
    assert_equal "Future kind", promise_kind_label(StubPromise.new("future_kind"))
    assert_equal "", promise_kind_label(StubPromise.new(nil))
  end
end
