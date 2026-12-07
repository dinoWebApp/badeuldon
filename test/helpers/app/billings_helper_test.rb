require "test_helper"

# 요금제 상태 문구 헬퍼(App::BillingsHelper — §7 56) 단위 테스트.
# PLAN-5(§7 80) — 해지(cancelled) 분기의 Free 전환 안내는 "기간 종료 다음 날 오전에 자동
# 전환"(매일 06:05 갱신 잡 기준)으로 실제 동작과 맞춘다(D2·2026-12-07 변경 회귀).
class App::BillingsHelperTest < ActionView::TestCase
  include App::BillingsHelper
  include App::BaseHelper # display_date·display_datetime

  setup do
    @user = users(:epsilon) # 구독 테스트 전용 — fixture 구독을 지우고 각 분기 상태를 새로 만든다
    @user.subscription&.destroy
    travel_to(Time.zone.parse("2026-12-01 10:00"))
  end

  teardown { travel_back }

  test "해지 구독 설명은 이용 가능 기간 시각과 다음 날 오전 자동 전환 안내를 함께 담는다 (PLAN-5·§7 80)" do
    subscription = @user.create_subscription!(plan: :plus, status: :cancelled,
                                              pg_billing_key: "tok_helper_cancelled",
                                              current_period_start: Time.zone.parse("2026-11-01 00:00"),
                                              current_period_end: Time.zone.parse("2026-11-30 23:59:59"))

    text = plan_status_description(subscription)

    assert_includes text, "2026-11-30 23:59까지 Plus로 이용할 수 있습니다", "기간 종료 시각 표기는 유지된다"
    assert_includes text, "Free 전환은 그 다음 날 오전에 자동으로 처리됩니다"
  end

  test "체험·Free 이용·만료 분기 문구는 기존 그대로다 (§7 56 회귀)" do
    trialing = @user.create_subscription!(plan: :plus, status: :trialing,
                                          trial_ends_at: Time.zone.parse("2026-12-10 23:59:59"))
    assert_includes plan_status_description(trialing), "2026-12-10까지 무료입니다"
  end

  test "Free 이용 중·만료 분기 문구는 기존 그대로다 (§7 56 회귀)" do
    free = @user.create_subscription!(plan: :free, status: :active)
    assert_includes plan_status_description(free), "월 청구 #{Invoice::FREE_MONTHLY_INVOICE_LIMIT}건"
  end

  test "만료 분기 문구는 기존 그대로다 (§7 56 회귀)" do
    expired = @user.create_subscription!(plan: :free, status: :expired)
    assert_equal "만료되었습니다. 카드를 등록하면 Plus를 다시 이용할 수 있습니다.",
                 plan_status_description(expired)
  end
end
