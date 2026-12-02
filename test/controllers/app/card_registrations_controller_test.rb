require "test_helper"
require_relative "../../test_helpers/portone_stubbing"
require_relative "../../test_helpers/fake_portone_client"

# 비로그인 카드 등록 전용 페이지(PLAN-5·Q40) — PC QR 스캔 → 휴대폰 카드 등록·콜백.
# 포트원 호출 경로는 with_portone_client로 스텁한다(실호출 금지).
class App::CardRegistrationsControllerTest < ActionDispatch::IntegrationTest
  include PortOneStubbing

  def with_sealed_billing_channel
    with_portone_channel_keys(billing: "test-channel-billing", live: false) { yield }
  end

  def issued_info(user, billing_key)
    FakePortOneClient.issued_billing_key(
      billing_key: billing_key,
      customer_id: user.subscription.reload.pg_customer_key,
      channel_key: "test-channel-billing",
      channel_type: "TEST"
    )
  end

  test "유효한 토큰으로 비로그인 접근 시 200과 noindex, 전용 콜백 URL을 렌더한다 (PLAN-5·Q40)" do
    user = users(:gamma)
    user.create_subscription!(plan: :free)
    plain = CardRegistrationToken.issue_for!(user)

    with_portone_channel_keys(billing: "test-channel-billing") do
      get card_registration_path(token: plain),
          headers: { "User-Agent" => "Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15 KAKAOTALK" }
    end

    assert_response :success
    assert_equal "noindex, nofollow", response.headers["X-Robots-Tag"]
    assert_select "meta[name=robots][content='noindex, nofollow']", count: 1
    assert_select "h1", text: "받을돈 Plus 카드 등록", count: 1
    assert_includes response.body, user.display_name
    assert_select "[data-controller=portone-billing]", count: 1
    assert_select "[data-portone-billing-callback-url-value='#{card_registration_callback_url(token: plain)}']", count: 1
    assert_select "button", text: "카드 등록하기", count: 1
  end

  test "존재하지 않는 토큰·만료 토큰·재발급 무효화 토큰은 410 안내 화면을 반환한다" do
    get card_registration_path(token: "nonexistent-token-value")
    assert_response :gone
    assert_includes response.body, "링크가 만료되었거나 이미 사용되었습니다. PC 화면에서 다시 발급해 주세요."

    user = users(:gamma)
    expired_plain = nil
    travel_to(Time.zone.parse("2026-12-02 10:00:00")) do
      expired_plain = CardRegistrationToken.issue_for!(user, ttl: 24.hours)
    end
    travel_to(Time.zone.parse("2026-12-03 10:00:01")) do
      get card_registration_path(token: expired_plain)
      assert_response :gone
      assert_includes response.body, "링크가 만료되었거나 이미 사용되었습니다. PC 화면에서 다시 발급해 주세요."
    end

    first_plain = CardRegistrationToken.issue_for!(user)
    CardRegistrationToken.issue_for!(user) # 재발급으로 이전 토큰 무효화
    get card_registration_path(token: first_plain)
    assert_response :gone
    assert_includes response.body, "링크가 만료되었거나 이미 사용되었습니다. PC 화면에서 다시 발급해 주세요."
  end

  test "비로그인 콜백 성공(billingKey) 시 빌링키 저장·토큰 소비·완료 화면을 보여주고 재사용을 막는다 (PLAN-5·Q40)" do
    user = users(:gamma)
    subscription = user.create_subscription!(plan: :plus, status: :trialing, trial_ends_at: 10.days.from_now)
    subscription.update!(coupon_id: coupons(:amount_coupon).id)
    plain = CardRegistrationToken.issue_for!(user)
    fake = FakePortOneClient.new(get_billing_key: issued_info(user, "bk_mobile_qr_1"))

    with_sealed_billing_channel do
      with_portone_client(fake) do
        get card_registration_callback_path(token: plain),
            params: { billingKey: "bk_mobile_qr_1", transactionType: "ISSUE_BILLING_KEY" }
      end
    end

    assert_response :see_other
    assert_redirected_to card_registration_path(token: plain)
    subscription.reload
    assert_predicate subscription, :active?
    assert_equal "bk_mobile_qr_1", subscription.pg_billing_key
    assert_nil CardRegistrationToken.lookup(plain)
    assert_predicate CardRegistrationToken.find_by_plain(plain), :used?
    assert_not_nil AuditLog.find_by(action: "coupon_redeemed", target_type: "Subscription", target_id: subscription.id)

    # 완료된 토큰 페이지 재열람 → 완료 안내
    follow_redirect!
    assert_response :success
    assert_select "h1", text: "카드 등록이 완료되었습니다.", count: 1
    assert_includes response.body, "PC 화면으로 돌아가 주세요"
    assert_select "[data-controller=portone-billing]", count: 0

    # 사용 완료 토큰으로 콜백 재호출 → 포트원 API 호출 없이 완료 화면으로만
    replay_fake = FakePortOneClient.new
    with_sealed_billing_channel do
      with_portone_client(replay_fake) do
        get card_registration_callback_path(token: plain), params: { billingKey: "bk_mobile_qr_2" }
      end
    end

    assert_response :see_other
    assert_redirected_to card_registration_path(token: plain)
    assert_equal "bk_mobile_qr_1", subscription.reload.pg_billing_key
    assert_empty replay_fake.calls.values.flatten
  end

  test "비로그인 콜백 성공(billingIssueToken 수동 승인 경로)도 정상 저장·소비된다" do
    user = users(:gamma)
    user.create_subscription!(plan: :free)
    plain = CardRegistrationToken.issue_for!(user)
    fake = FakePortOneClient.new(
      issue_billing_key: { billingKey: "bk_mobile_token_1" },
      get_billing_key: issued_info(user, "bk_mobile_token_1")
    )

    with_sealed_billing_channel do
      with_portone_client(fake) do
        get card_registration_callback_path(token: plain),
            params: { billingKey: "NEEDS_CONFIRMATION", billingIssueToken: "issue_mobile_1" }
      end
    end

    assert_response :see_other
    assert_equal "bk_mobile_token_1", user.subscription.reload.pg_billing_key
    assert_nil CardRegistrationToken.lookup(plain)
  end

  test "비로그인 콜백 사용자 취소 시 재시도 안내를 보여주고 토큰을 유지한다" do
    user = users(:gamma)
    user.create_subscription!(plan: :free)
    plain = CardRegistrationToken.issue_for!(user)
    fake = FakePortOneClient.new

    with_sealed_billing_channel do
      with_portone_client(fake) do
        get card_registration_callback_path(token: plain),
            params: { code: "FAILURE_TYPE_PG", message: "사용자가 빌링키 발급을 취소하였습니다" }
      end
    end

    assert_response :see_other
    assert_redirected_to card_registration_path(token: plain)
    assert_equal "결제창을 닫았습니다. 다시 시도할 수 있습니다.", flash[:alert]
    assert_nil user.subscription.reload.pg_billing_key
    assert_not_nil CardRegistrationToken.lookup(plain) # 재시도 가능
    assert_empty fake.calls.values.flatten
  end

  test "비로그인 콜백 일반 PG 실패 시 오류 안내를 보여주고 토큰을 유지한다" do
    user = users(:gamma)
    user.create_subscription!(plan: :free)
    plain = CardRegistrationToken.issue_for!(user)
    fake = FakePortOneClient.new

    with_sealed_billing_channel do
      with_portone_client(fake) do
        get card_registration_callback_path(token: plain),
            params: { code: "PG_PROVIDER_ERROR", message: "카드 한도가 초과되었습니다" }
      end
    end

    assert_response :see_other
    assert_redirected_to card_registration_path(token: plain)
    assert_equal "카드 등록이 완료되지 않았습니다 (카드 한도가 초과되었습니다)", flash[:alert]
    assert_nil user.subscription.reload.pg_billing_key
    assert_not_nil CardRegistrationToken.lookup(plain)
    assert_empty fake.calls.values.flatten
  end

  test "비로그인 콜백에서 BillingKeyVerifier 검증 실패(타 고객 키) 시 저장되지 않고 토큰도 소비되지 않는다 (PLAN-5 fail-closed)" do
    user = users(:gamma)
    user.create_subscription!(plan: :free)
    plain = CardRegistrationToken.issue_for!(user)
    foreign_info = FakePortOneClient.issued_billing_key(
      billing_key: "bk_foreign_qr_1",
      customer_id: "cust_other_user",
      channel_key: "test-channel-billing",
      channel_type: "TEST"
    )
    fake = FakePortOneClient.new(get_billing_key: foreign_info)

    with_sealed_billing_channel do
      with_portone_client(fake) do
        get card_registration_callback_path(token: plain), params: { billingKey: "bk_foreign_qr_1" }
      end
    end

    assert_response :see_other
    assert_redirected_to card_registration_path(token: plain)
    assert_match(/카드 등록이 완료되지 않았습니다/, flash[:alert])
    assert_predicate user.subscription.reload, :free?
    assert_nil user.subscription.pg_billing_key
    assert_not_nil CardRegistrationToken.lookup(plain)
  end

  test "이미 카드가 등록된 활성 구독의 비로그인 콜백 재호출은 포트원 호출 없이 거부된다 (재등록 가드)" do
    user = users(:epsilon)
    original_period_end = user.subscription.current_period_end
    plain = CardRegistrationToken.issue_for!(user)
    fake = FakePortOneClient.new

    with_sealed_billing_channel do
      with_portone_client(fake) do
        get card_registration_callback_path(token: plain), params: { billingKey: user.subscription.pg_billing_key }
      end
    end

    assert_response :see_other
    assert_redirected_to card_registration_path(token: plain)
    assert_equal "이미 등록된 카드가 있습니다", flash[:alert]
    assert_equal original_period_end, user.subscription.reload.current_period_end
    assert_empty fake.calls.values.flatten
  end

  test "만료·미존재 토큰의 콜백 요청은 410으로 거부되고 포트원을 호출하지 않는다" do
    fake = FakePortOneClient.new

    with_sealed_billing_channel do
      with_portone_client(fake) do
        get card_registration_callback_path(token: "invalid-token"), params: { billingKey: "bk_any" }
      end
    end

    assert_response :gone
    assert_empty fake.calls.values.flatten
  end
end
