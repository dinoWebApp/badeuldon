require "test_helper"
require_relative "../../test_helpers/portone_stubbing"
require_relative "../../test_helpers/fake_portone_client"

# 구독 상태 전환(F-PLAN) HTTP 테스트 — create(체험 시작)·update(카드 등록 위젯 콜백/수동·해지).
# 포트원 호출 경로(카드 등록)는 PortOne::ClientService.new를 FakePortOneClient로 스텁한다
# (실호출 금지). 흐름·가드는 UpgradeService가 담당하므로 응답 코드·리다이렉션·DB 전이를 검증한다.
# 시나리오 기준: PRD §6.10 PLAN-2·PLAN-5, _workspace/03_implementation.md §3.
class App::SubscriptionsControllerTest < ActionDispatch::IntegrationTest
  include PortOneStubbing

  # 카드 등록(빌링키 검증 포함) 요청 — 채널 키·환경 판정을 credentials와 무관하게 밀봉한다
  # (검증기가 ChannelKey.billing·live_channel?을 대조하므로 — PLAN-5 fail-closed).
  def with_sealed_billing_channel
    with_portone_channel_keys(billing: "test-channel-billing", live: false) { yield }
  end

  test "비인증 체험 시작은 302로 로그인 화면에 리다이렉트된다 (AUTH-1)" do
    post app_subscription_path

    assert_response :redirect
    assert_redirected_to new_session_path
  end

  test "Free 사용자의 체험 시작은 303으로 안내되고 Plus 체험 중으로 전환된다 (PLAN-2)" do
    sign_in_as users(:gamma)  # 구독 행 없음 — 서비스가 즉석 Free 생성 후 체험 전환

    post app_subscription_path

    assert_response :redirect
    assert_redirected_to app_billing_path
    assert_equal "Plus 14일 무료 체험이 시작되었습니다.", flash[:notice]
    subscription = users(:gamma).subscription.reload
    assert_predicate subscription, :plus?
    assert_predicate subscription, :trialing?
    assert_not_nil subscription.trial_ends_at
  end

  test "Plus 이용 중 사용자의 재체험 시작은 303 알림으로 거부되고 상태가 유지된다" do
    sign_in_as users(:epsilon)  # plus/active fixture

    post app_subscription_path

    assert_response :redirect
    assert_redirected_to app_billing_path
    assert_match(/이미 Plus를 이용 중입니다/, flash[:alert])
    assert_predicate users(:epsilon).subscription.reload, :active?   # 전이 없음
  end

  # 토큰·키 경로 공용 — 발급 결과 키에 대응하는 실측 형태 조회 응답(검증 통과형)을 만든다.
  def issued_info(billing_key)
    FakePortOneClient.issued_billing_key(billing_key: billing_key,
                                         customer_id: users(:gamma).subscription.reload.pg_customer_key,
                                         channel_key: "test-channel-billing", channel_type: "TEST")
  end

  test "카드 등록(PATCH issue_token)은 303으로 안내되고 빌링키 저장과 즉시 활성화를 확인한다" do
    users(:gamma).create_subscription!(plan: :free)
    fake = FakePortOneClient.new(issue_billing_key: { billingKey: "tok_billing_http_1" },
                                 get_billing_key: issued_info("tok_billing_http_1"))
    sign_in_as users(:gamma)

    with_sealed_billing_channel do
      with_portone_client(fake) do
        patch app_subscription_path, params: { issue_token: "issue_card_1" }
      end
    end

    assert_response :redirect
    assert_redirected_to app_billing_path
    assert_equal "카드가 등록되어 Plus 이용이 활성화되었습니다.", flash[:notice]
    subscription = users(:gamma).subscription.reload
    assert_predicate subscription, :active?
    assert_predicate subscription, :plus?
    assert_equal "tok_billing_http_1", subscription.pg_billing_key
    assert_not_nil subscription.current_period_end
  end

  test "카드 인증 위젯 리다이렉트(SDK 기본 billingKey 쿼리)도 검증 후 활성화된다" do
    users(:gamma).create_subscription!(plan: :plus, status: :trialing,
                                       trial_ends_at: 10.days.from_now)
    fake = FakePortOneClient.new(get_billing_key: issued_info("bk_widget_default_1"))
    sign_in_as users(:gamma)

    with_sealed_billing_channel do
      with_portone_client(fake) do
        get card_callback_app_subscription_path,
            params: { billingKey: "bk_widget_default_1", transactionType: "ISSUE_BILLING_KEY" }
      end
    end

    assert_response :redirect
    assert_redirected_to app_billing_path
    assert_equal "카드가 등록되어 Plus 이용이 활성화되었습니다.", flash[:notice]
    subscription = users(:gamma).subscription.reload
    assert_predicate subscription, :active?
    assert_equal "bk_widget_default_1", subscription.pg_billing_key
  end

  test "수동 승인 모드 리다이렉트(billingIssueToken 쿼리)도 발급 후 활성화된다" do
    users(:gamma).create_subscription!(plan: :plus, status: :trialing,
                                       trial_ends_at: 10.days.from_now)
    fake = FakePortOneClient.new(issue_billing_key: { billingKey: "tok_billing_widget_1" },
                                 get_billing_key: issued_info("tok_billing_widget_1"))
    sign_in_as users(:gamma)

    with_sealed_billing_channel do
      with_portone_client(fake) do
        get card_callback_app_subscription_path,
            params: { billingKey: "NEEDS_CONFIRMATION", billingIssueToken: "issue_widget_1" }
      end
    end

    assert_response :redirect
    assert_redirected_to app_billing_path
    subscription = users(:gamma).subscription.reload
    assert_predicate subscription, :active?
    assert_equal "tok_billing_widget_1", subscription.pg_billing_key
  end

  test "실패·취소 리다이렉트(code 쿼리)는 303 알림으로 흡수되고 저장이 없다" do
    users(:gamma).create_subscription!(plan: :free)
    fake = FakePortOneClient.new
    sign_in_as users(:gamma)

    with_sealed_billing_channel do
      with_portone_client(fake) do
        get card_callback_app_subscription_path,
            params: { code: "PG_PROVIDER_ERROR", message: "사용자가 빌링키 발급을 취소하였습니다" }
      end
    end

    assert_response :redirect
    assert_redirected_to app_billing_path
    assert_equal "카드 등록이 완료되지 않았습니다 (사용자가 빌링키 발급을 취소하였습니다)", flash[:alert]
    subscription = users(:gamma).subscription.reload
    assert_predicate subscription, :free?
    assert_nil subscription.pg_billing_key
    assert_empty fake.calls.values.flatten                # 포트원 호출 없음
  end

  test "토큰·키·code 모두 없는 콜백은 재시도 안내로 흡수되고 저장이 없다" do
    users(:gamma).create_subscription!(plan: :free)
    fake = FakePortOneClient.new
    sign_in_as users(:gamma)

    with_sealed_billing_channel do
      with_portone_client(fake) do
        get card_callback_app_subscription_path
      end
    end

    assert_response :redirect
    assert_redirected_to app_billing_path
    assert_equal "카드 등록 정보가 없습니다. 다시 시도해 주세요", flash[:alert]
    assert_predicate users(:gamma).subscription.reload, :free?
    assert_nil users(:gamma).subscription.pg_billing_key
    assert_empty fake.calls.values.flatten
  end

  test "이미 카드가 등록된 활성 Plus의 card_callback 재호출은 303 알림으로 거부되고 주기가 유지된다 (PLAN-5 C-1)" do
    subscription = users(:epsilon).subscription
    original_period_end = subscription.current_period_end
    fake = FakePortOneClient.new
    sign_in_as users(:epsilon)

    with_sealed_billing_channel do
      with_portone_client(fake) do
        get card_callback_app_subscription_path, params: { billingKey: subscription.pg_billing_key }
      end
    end

    assert_response :see_other
    assert_redirected_to app_billing_path
    assert_equal "이미 등록된 카드가 있습니다", flash[:alert]
    assert_equal original_period_end, subscription.reload.current_period_end
    assert_empty fake.calls.values.flatten
  end

  test "실패 리다이렉트의 긴 message와 HTML 태그는 100자로 절단되어 flash에 담긴다 (W-1)" do
    users(:gamma).create_subscription!(plan: :free)
    fake = FakePortOneClient.new
    sign_in_as users(:gamma)
    long_msg = "<b>경고</b> " + ("가" * 300)

    with_sealed_billing_channel do
      with_portone_client(fake) do
        get card_callback_app_subscription_path, params: { code: "PG_ERROR", message: long_msg }
      end
    end

    assert_response :see_other
    assert_redirected_to app_billing_path
    assert_includes flash[:alert], "<b>경고</b>"          # flash 원문 유지(화면 이스케이프는 레이아웃 <%= alert %>)
    assert_operator flash[:alert].length, :<=, 130        # 접두어 + 100자 절단("…")
    assert_match(/\.\.\.\)\z/, flash[:alert])
    assert_empty fake.calls.values.flatten
  end

  test "실패 리다이렉트(code + billingKey=undefined)는 포트원 조회 없이 실패 안내로 흡수된다 (W-2)" do
    users(:gamma).create_subscription!(plan: :free)
    fake = FakePortOneClient.new
    sign_in_as users(:gamma)

    with_sealed_billing_channel do
      with_portone_client(fake) do
        get card_callback_app_subscription_path,
            params: { code: "FAILURE_TYPE_PG", message: "사용자가 취소했습니다", billingKey: "undefined" }
      end
    end

    assert_response :see_other
    assert_redirected_to app_billing_path
    assert_equal "카드 등록이 완료되지 않았습니다 (사용자가 취소했습니다)", flash[:alert]
    assert_predicate users(:gamma).subscription.reload, :free?
    assert_empty fake.calls.values.flatten
  end

  test "billingKey=NEEDS_CONFIRMATION 단독(토큰 없음)은 빈 요청 안내로 흡수되고 API를 호출하지 않는다 (W-2)" do
    users(:gamma).create_subscription!(plan: :free)
    fake = FakePortOneClient.new
    sign_in_as users(:gamma)

    with_sealed_billing_channel do
      with_portone_client(fake) do
        get card_callback_app_subscription_path, params: { billingKey: "NEEDS_CONFIRMATION" }
      end
    end

    assert_response :see_other
    assert_redirected_to app_billing_path
    assert_equal "카드 등록 정보가 없습니다. 다시 시도해 주세요", flash[:alert]
    assert_predicate users(:gamma).subscription.reload, :free?
    assert_empty fake.calls.values.flatten
  end

  test "미로그인 카드 등록 콜백은 로그인 화면으로 리다이렉트된다 (AUTH-1)" do
    get card_callback_app_subscription_path, params: { billingKey: "bk_anon_1" }

    assert_response :redirect
    assert_redirected_to new_session_path
  end

  test "타 회원 고객의 빌링키(customer 불일치)는 검증 실패로 저장되지 않는다 (PLAN-5 fail-closed)" do
    users(:gamma).create_subscription!(plan: :free)
    other_info = FakePortOneClient.issued_billing_key(
      billing_key: "bk_foreign_customer", customer_id: "cust_of_someone_else",
      channel_key: "test-channel-billing", channel_type: "TEST"
    )
    fake = FakePortOneClient.new(get_billing_key: other_info)
    sign_in_as users(:gamma)

    with_sealed_billing_channel do
      with_portone_client(fake) do
        get card_callback_app_subscription_path, params: { billingKey: "bk_foreign_customer" }
      end
    end

    assert_response :redirect
    assert_redirected_to app_billing_path
    assert_match(/카드 등록이 완료되지 않았습니다/, flash[:alert])
    subscription = users(:gamma).subscription.reload
    assert_predicate subscription, :free?
    assert_nil subscription.pg_billing_key
  end

  test "빌링키 발급 실패는 303 알림으로 흡수되고 구독이 유지된다 (포트원 ApiError)" do
    users(:gamma).create_subscription!(plan: :free)
    fake = FakePortOneClient.new(raise_on: { issue_billing_key:
                            PortOne::ApiError.new(status: 400, code: "PG_PROVIDER_ERROR",
                                                  message: "유효하지 않은 카드입니다") })
    sign_in_as users(:gamma)

    with_portone_client(fake) do
      patch app_subscription_path, params: { issue_token: "issue_bad" }
    end

    assert_response :redirect
    assert_redirected_to app_billing_path
    assert_match(/카드 등록에 실패했습니다/, flash[:alert])
    subscription = users(:gamma).subscription.reload
    assert_predicate subscription, :free?
    assert_nil subscription.pg_billing_key
  end

  test "활성 Plus의 토큰 경로(billingIssueToken 쿼리) 재호출도 거부되고 포트원을 호출하지 않는다 (PLAN-5 C-1)" do
    subscription = users(:epsilon).subscription
    original_period_end = subscription.current_period_end
    fake = FakePortOneClient.new
    sign_in_as users(:epsilon)

    with_sealed_billing_channel do
      with_portone_client(fake) do
        get card_callback_app_subscription_path,
            params: { billingKey: "NEEDS_CONFIRMATION", billingIssueToken: "issue_again_1" }
      end
    end

    assert_response :see_other
    assert_redirected_to app_billing_path
    assert_equal "이미 등록된 카드가 있습니다", flash[:alert]
    assert_equal original_period_end, subscription.reload.current_period_end
    assert_empty fake.calls.values.flatten
  end

  test "공백만 있는 billingKey 쿼리는 빈 요청 안내로 흡수되고 API를 호출하지 않는다" do
    users(:gamma).create_subscription!(plan: :free)
    fake = FakePortOneClient.new
    sign_in_as users(:gamma)

    with_sealed_billing_channel do
      with_portone_client(fake) do
        get card_callback_app_subscription_path, params: { billingKey: " " }
      end
    end

    assert_response :see_other
    assert_redirected_to app_billing_path
    assert_equal "카드 등록 정보가 없습니다. 다시 시도해 주세요", flash[:alert]
    assert_predicate users(:gamma).subscription.reload, :free?
    assert_empty fake.calls.values.flatten
  end

  test "구 쿼리명 issue_token으로 온 카드 등록 콜백도 호환 수용된다" do
    users(:gamma).create_subscription!(plan: :free)
    fake = FakePortOneClient.new(issue_billing_key: { billingKey: "tok_legacy_query_1" },
                                 get_billing_key: issued_info("tok_legacy_query_1"))
    sign_in_as users(:gamma)

    with_sealed_billing_channel do
      with_portone_client(fake) do
        get card_callback_app_subscription_path, params: { issue_token: "issue_legacy_1" }
      end
    end

    assert_response :see_other
    assert_redirected_to app_billing_path
    subscription = users(:gamma).subscription.reload
    assert_predicate subscription, :active?
    assert_equal "tok_legacy_query_1", subscription.pg_billing_key
    assert_equal "issue_legacy_1", fake.calls[:issue_billing_key].sole[:issue_token]
  end

  test "조회(get_billing_key) 실패(404)도 303 알림으로 흡수되고 구독이 유지된다" do
    users(:gamma).create_subscription!(plan: :free)
    fake = FakePortOneClient.new(raise_on: { get_billing_key:
                            PortOne::ApiError.new(status: 404, code: "BILLING_KEY_NOT_FOUND",
                                                  message: "빌링키가 존재하지 않습니다") })
    sign_in_as users(:gamma)

    with_sealed_billing_channel do
      with_portone_client(fake) do
        get card_callback_app_subscription_path, params: { billingKey: "bk_gone_http_1" }
      end
    end

    assert_response :see_other
    assert_redirected_to app_billing_path
    assert_match(/카드 등록에 실패했습니다/, flash[:alert])
    assert_not_includes flash[:alert], "bk_gone_http_1"   # 키 값은 안내에 노출하지 않는다
    subscription = users(:gamma).subscription.reload
    assert_predicate subscription, :free?
    assert_nil subscription.pg_billing_key
  end

  test "타 회원의 빌링키 콜백은 타 회원 구독에 어떤 영향도 남기지 않는다 (PLAN-5 fail-closed)" do
    users(:gamma).create_subscription!(plan: :free)
    epsilon = users(:epsilon)
    epsilon_period_end = epsilon.subscription.current_period_end
    foreign_info = FakePortOneClient.issued_billing_key(
      billing_key: epsilon.subscription.pg_billing_key,
      customer_id: epsilon.subscription.pg_customer_key,
      channel_key: "test-channel-billing", channel_type: "TEST"
    )
    fake = FakePortOneClient.new(get_billing_key: foreign_info)
    sign_in_as users(:gamma)

    with_sealed_billing_channel do
      with_portone_client(fake) do
        get card_callback_app_subscription_path,
            params: { billingKey: epsilon.subscription.pg_billing_key }
      end
    end

    assert_match(/카드 등록이 완료되지 않았습니다/, flash[:alert])
    gamma_subscription = users(:gamma).subscription.reload
    assert_predicate gamma_subscription, :free?
    assert_nil gamma_subscription.pg_billing_key
    # 제3자(epsilon)의 구독은 이 콜백으로 불변이다
    epsilon_subscription = epsilon.subscription.reload
    assert_equal epsilon_period_end, epsilon_subscription.current_period_end
    assert_equal "tok_billing_epsilon_0001", epsilon_subscription.pg_billing_key
    assert_predicate epsilon_subscription, :active?
  end

  test "해지 PATCH는 303으로 안내되고 취소 상태로 전환된다 (PLAN-5)" do
    sign_in_as users(:epsilon)  # plus/active fixture

    patch cancel_app_subscription_path  # 해지 전용 액션(이슈 #5 — update에서 분기 제거)

    assert_response :redirect
    assert_redirected_to app_billing_path
    assert_match(/Plus 구독이 해지되었습니다/, flash[:notice])
    # PLAN-5(§7 80) — Free 전환은 매일 06:05 갱신 잡 처리이므로 "다음 날 오전"으로 안내한다
    assert_match(/결제 기간 종료 다음 날 오전에 Free로 전환됩니다/, flash[:notice])
    subscription = users(:epsilon).subscription.reload
    assert_predicate subscription, :cancelled?
    assert_predicate subscription, :plus?            # 기간 종료까지 Plus 유지
    assert_not_nil subscription.current_period_end
  end

  test "Free 상태의 해지 PATCH는 303 알림으로 거부된다 (이슈 #6 — free/cancelled 방지)" do
    users(:gamma).create_subscription!(plan: :free)
    sign_in_as users(:gamma)

    patch cancel_app_subscription_path

    assert_response :redirect
    assert_redirected_to app_billing_path
    assert_match(/해지할 이용 중인 Plus/, flash[:alert])
    subscription = users(:gamma).subscription.reload
    assert_predicate subscription, :active?
    assert_predicate subscription, :free?
  end

  test "체험 이력이 있는 사용자의 재체험 POST는 303 알림으로 거부된다 (PLAN-2 — 1회 제한)" do
    users(:gamma).create_subscription!(plan: :free, status: :expired, used_trial: true)
    sign_in_as users(:gamma)

    post app_subscription_path

    assert_response :redirect
    assert_redirected_to app_billing_path
    assert_match(/무료 체험은 계정당 1회만/, flash[:alert])
    assert_predicate users(:gamma).subscription.reload, :expired?
  end

  test "체험 중 구독의 해지 PATCH도 303으로 취소 상태로 전환된다 (이슈 #6)" do
    users(:gamma).create_subscription!(plan: :plus, status: :trialing,
                                       trial_ends_at: 10.days.from_now)
    sign_in_as users(:gamma)

    patch cancel_app_subscription_path  # 해지는 전용 PATCH 액션으로(이슈 #5 — update는 카드 등록 전용)

    assert_response :redirect
    assert_redirected_to app_billing_path
    assert_match(/Plus 구독이 해지되었습니다/, flash[:notice])
    assert_predicate users(:gamma).subscription.reload, :cancelled?
  end

  # ── PLAN-5·Q40 PC QR용 1회용 카드 등록 토큰 발행 ────────────────────────────

  test "비인증 토큰 발행 POST는 로그인 화면으로 리다이렉트된다 (AUTH-1)" do
    post card_registration_tokens_app_subscription_path, as: :json

    assert_response :redirect
    assert_redirected_to new_session_path
  end

  test "로그인 회원이 토큰을 발행하면 QR SVG data URI와 URL을 201 JSON으로 반환하고 이전 토큰을 무효화한다 (PLAN-5·Q40)" do
    sign_in_as users(:gamma)

    post card_registration_tokens_app_subscription_path, as: :json
    assert_response :created
    first_body = JSON.parse(response.body)
    assert_match %r{/card_registrations/[^/]+\z}, first_body["url"]
    assert first_body["qr_data_uri"].start_with?("data:image/svg+xml;base64,")
    assert_equal 24, first_body["expires_in_hours"]
    first_token = first_body["url"].split("/").last
    assert_not_nil CardRegistrationToken.lookup(first_token)

    post card_registration_tokens_app_subscription_path, as: :json
    assert_response :created
    second_body = JSON.parse(response.body)
    second_token = second_body["url"].split("/").last

    assert_not_equal first_token, second_token
    assert_nil CardRegistrationToken.lookup(first_token)
    assert_not_nil CardRegistrationToken.lookup(second_token)
  end

  test "이미 카드가 등록된 활성 Plus 회원의 토큰 발행은 422로 거부된다" do
    sign_in_as users(:epsilon)

    post card_registration_tokens_app_subscription_path, as: :json

    assert_response :unprocessable_entity
    body = JSON.parse(response.body)
    assert_equal "이미 등록된 카드가 있습니다", body["error"]
  end
end
