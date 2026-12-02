require "test_helper"
require_relative "../../test_helpers/fake_portone_client"

# 구독 플로우(F-PLAN — PLAN-2/5) — UpgradeService 단일 진입점(#call + action 디스패치).
# 포트원 API는 FakePortOneClient 주입으로 대체한다(실호출 금지). 체험→활성→해지→만료·갱신의
# 상태 전이는 구현 보고 §3 플로우 기준. 빌링키 발급·차감은 정기결제 채널(channel_key_billing)
# 라우팅과 결제 ID(paymentId = pg_order_id) 전달을 함께 검증한다. 시간은 travel_to로 KST 고정(TIME-1).
class Subscriptions::UpgradeServiceTest < ActiveSupport::TestCase
  setup do
    @user = users(:gamma)
    @billing_channel_key = "test-channel-billing" # 주입값 — 로컬 credentials 유무와 무관하게 밀봉
  end

  # ── start_trial (체험 시작 — PLAN-2) ──

  test "Free 사용자의 체험 시작은 Plus 체험 중 전환과 14일 종료일을 기록한다 (PLAN-2)" do
    @user.create_subscription!(plan: :free)
    fake = FakePortOneClient.new

    travel_to(Time.zone.parse("2026-10-15 09:00")) do
      Subscriptions::UpgradeService.new(user: @user, action: :start_trial, client: fake).call

      subscription = @user.subscription.reload
      assert_predicate subscription, :plus?
      assert_predicate subscription, :trialing?
      assert_equal Time.zone.parse("2026-10-29 09:00"), subscription.trial_ends_at
    end
    assert_empty fake.calls.values.flatten  # 체험 시작은 포트원 호출이 없다
  end

  test "구독 행이 없는 레거시 사용자도 체험 시작이 가능하다 (즉석 Free 생성)" do
    assert_nil @user.subscription  # fixture 사용자 — 구독 행 없음(폴백 대상)

    travel_to(Time.zone.parse("2026-10-15 09:00")) do
      Subscriptions::UpgradeService.new(user: @user, action: :start_trial,
                                        client: FakePortOneClient.new).call

      assert_predicate @user.subscription.reload, :trialing?
    end
  end

  test "Plus 이용 중 사용자의 체험 시작은 거부되고 상태가 유지된다 (이중 체험 차단)" do
    @user.create_subscription!(plan: :plus, status: :active, pg_billing_key: "tok_billing_1")

    error = assert_raises(Subscriptions::UpgradeService::UpgradeError) do
      Subscriptions::UpgradeService.new(user: @user, action: :start_trial,
                                        client: FakePortOneClient.new).call
    end

    assert_match(/이미 Plus/, error.message)
    assert_predicate @user.subscription.reload, :active?   # 전이 없음
  end

  test "체험 이력이 있는 사용자의 재체험 시작은 1회 가드로 거부된다 (PLAN-2 — 이슈 #2)" do
    @user.create_subscription!(plan: :free, status: :expired, used_trial: true)

    error = assert_raises(Subscriptions::UpgradeService::UpgradeError) do
      Subscriptions::UpgradeService.new(user: @user, action: :start_trial,
                                        client: FakePortOneClient.new).call
    end

    assert_match(/무료 체험은 계정당 1회만/, error.message)
    assert_predicate @user.subscription.reload, :expired?  # 전이 없음
  end

  # ── register_card (카드 등록·빌링키 확정 — PLAN-5 2026-12-01) ──
  # SDK 기본 응답은 billingKey, 수동 승인 모드만 billingIssueToken — 두 경로 모두 저장 전에
  # 포트원 재조회 검증(get_billing_key → BillingKeyVerifier)을 거치고 통과 시에만 활성화된다.

  # 토큰·키 경로 공용 — 발급 결과 키에 대응하는 실측 형태 조회 응답을 만든다(운영 실측을
  # FakePortOneClient.issued_billing_key로 재현 — test 환경 기대값 TEST 채널·주입 채널 키).
  def issued_info(billing_key:, fake_channel_key: @billing_channel_key)
    FakePortOneClient.issued_billing_key(billing_key: billing_key,
                                         customer_id: @user.subscription.reload.pg_customer_key,
                                         channel_key: fake_channel_key, channel_type: "TEST")
  end

  test "카드 등록(토큰 경로·체험 없음)은 빌링키 교환·검증 후 즉시 첫 차감해 활성화한다 (Q34 선불)" do
    @user.create_subscription!(plan: :free)
    fake = FakePortOneClient.new(issue_billing_key: { billingKey: "tok_billing_issued" },
                                 get_billing_key: issued_info(billing_key: "tok_billing_issued"))

    travel_to(Time.zone.parse("2026-10-15 09:00")) do
      Subscriptions::UpgradeService.new(user: @user, action: :register_card,
                                        issue_token: "issue_card_1", channel_key: @billing_channel_key, client: fake).call

      subscription = @user.subscription.reload
      assert_predicate subscription, :plus?
      assert_predicate subscription, :active?             # 체험 경유가 아니다 — 즉시 유료 이용
      assert_equal "tok_billing_issued", subscription.pg_billing_key
      assert_equal Time.zone.parse("2026-10-15 09:00"), subscription.current_period_start
      assert_equal Time.zone.parse("2026-11-15 09:00"), subscription.current_period_end
      order = @user.orders.sole
      assert_predicate order, :paid?
      assert_predicate order, :plus_monthly?
      assert_equal 9_900, order.amount
    end
    # 발급 요청 — 정기결제 채널·구독의 포트원 고객 키(customer.id)로 라우팅된다
    assert_equal [ { issue_token: "issue_card_1", channel_key: @billing_channel_key,
                     customer_id: @user.subscription.pg_customer_key, store_id: nil } ],
                 fake.calls[:issue_billing_key]
    # 발급 결과 키를 그대로 재조회한다(검증 입력 — 저장 전 무결성 확인)
    assert_equal [ { billing_key: "tok_billing_issued", store_id: nil } ],
                 fake.calls[:get_billing_key]
    assert_equal 1, fake.calls[:charge_billing_key].size
  end

  test "카드 등록(billingKey 경로·체험 없음)은 검증 후 즉시 첫 차감하며 쿠폰을 소비한다 (Q34·Q12)" do
    subscription = @user.create_subscription!(plan: :free)
    subscription.update!(coupon_id: coupons(:active_coupon).id)
    fake = FakePortOneClient.new(get_billing_key: issued_info(billing_key: "bk_sdk_default_1"))

    travel_to(Time.zone.parse("2026-10-15 09:00")) do
      Subscriptions::UpgradeService.new(user: @user, action: :register_card,
                                        billing_key: "bk_sdk_default_1",
                                        channel_key: @billing_channel_key, client: fake).call

      subscription.reload
      assert_predicate subscription, :active?
      assert_equal "bk_sdk_default_1", subscription.pg_billing_key
      assert_equal Time.zone.parse("2026-10-15 09:00"), subscription.current_period_start
      assert_equal Time.zone.parse("2026-11-15 09:00"), subscription.current_period_end
      assert_nil subscription.coupon_id
      assert_equal 1, coupons(:active_coupon).reload.used_count
      assert_equal 7_920, @user.orders.sole.amount
    end
    assert_empty fake.calls[:issue_billing_key]           # 키 경로 — 토큰 교환 없음
    assert_equal [ { billing_key: "bk_sdk_default_1", store_id: nil } ],
                 fake.calls[:get_billing_key]
    assert_equal 7_920, fake.calls[:charge_billing_key].sole[:amount]
  end

  test "체험 없이 카드 등록 시 첫 차감이 실패하면 주문 failed 기록·비활성 유지되고 재시도할 수 있다 (Q34)" do
    @user.create_subscription!(plan: :free)
    failing_fake = FakePortOneClient.new(
      get_billing_key: issued_info(billing_key: "bk_fail_first"),
      raise_on: { charge_billing_key: PortOne::ApiError.new(status: 400, code: "PG_PROVIDER_ERROR",
                                                            message: "한도 초과") }
    )

    travel_to(Time.zone.parse("2026-10-15 09:00")) do
      error = assert_raises(Subscriptions::UpgradeService::UpgradeError) do
        Subscriptions::UpgradeService.new(user: @user, action: :register_card,
                                          billing_key: "bk_fail_first",
                                          channel_key: @billing_channel_key, client: failing_fake).call
      end

      assert_equal "카드 등록은 됐지만 결제에 실패했습니다. 다시 시도해 주세요.", error.message
      subscription = @user.subscription.reload
      assert_predicate subscription, :free?
      assert_nil subscription.pg_billing_key
      assert_nil subscription.current_period_end
      assert_predicate @user.orders.sole, :failed?

      # 재시도 가능 — 재등록 가드에 막히지 않고 새 카드로 성공한다
      ok_fake = FakePortOneClient.new(get_billing_key: issued_info(billing_key: "bk_retry_ok"))
      Subscriptions::UpgradeService.new(user: @user, action: :register_card,
                                        billing_key: "bk_retry_ok",
                                        channel_key: @billing_channel_key, client: ok_fake).call

      subscription.reload
      assert_predicate subscription, :plus?
      assert_predicate subscription, :active?
      assert_equal "bk_retry_ok", subscription.pg_billing_key
      assert_equal Time.zone.parse("2026-11-15 09:00"), subscription.current_period_end
      assert_equal 1, @user.orders.paid.count
    end
  end

  test "체험 중 카드 등록은 차감 0회·주기 끝이 체험 종료일이고 해지 시 체험 종료일에 만료된다 (Q34)" do
    travel_to(Time.zone.parse("2026-10-15 09:00")) do
      trial_end = Time.zone.parse("2026-10-29 09:00")
      @user.create_subscription!(plan: :plus, status: :trialing, trial_ends_at: trial_end)
      fake = FakePortOneClient.new(get_billing_key: issued_info(billing_key: "bk_trial_prepaid"))

      Subscriptions::UpgradeService.new(user: @user, action: :register_card,
                                        billing_key: "bk_trial_prepaid",
                                        channel_key: @billing_channel_key, client: fake).call

      sub = @user.subscription.reload
      assert_predicate sub, :active?
      assert_equal trial_end, sub.current_period_start
      assert_equal trial_end, sub.current_period_end
      assert_empty fake.calls[:charge_billing_key]
      assert_empty @user.orders

      # 체험 중 해지 → current_period_end == trial_end 유지
      Subscriptions::UpgradeService.new(user: @user, action: :cancel, client: fake).call
      assert_predicate sub.reload, :cancelled?
      assert_equal trial_end, sub.current_period_end
    end

    # 체험 종료 시점 갱신 스윕 → 차감 없이 만료 강등(매출 누수 0)
    renew_fake = FakePortOneClient.new
    travel_to(Time.zone.parse("2026-10-30 06:05")) do
      Subscriptions::UpgradeService.new(user: @user, action: :renew,
                                        channel_key: @billing_channel_key, client: renew_fake).call
    end
    assert_empty renew_fake.calls[:charge_billing_key]
    assert_predicate @user.subscription.reload, :expired?
    assert_predicate @user.subscription, :free?
  end

  test "토큰·키 모두 없는 카드 등록은 거부되고 포트원을 호출하지 않는다" do
    @user.create_subscription!(plan: :free)
    fake = FakePortOneClient.new

    error = assert_raises(Subscriptions::UpgradeService::UpgradeError) do
      Subscriptions::UpgradeService.new(user: @user, action: :register_card,
                                        issue_token: "", billing_key: "", client: fake).call
    end

    assert_match(/카드 등록 정보가 없습니다/, error.message)
    assert_empty fake.calls.values.flatten
    assert_predicate @user.subscription.reload, :active?   # free/active 유지
  end

  test "이미 카드가 등록된 활성 Plus 구독의 재등록은 거부되고 주기·키가 유지된다 (PLAN-5 C-1)" do
    period_end = Time.zone.parse("2026-11-15 09:00")
    @user.create_subscription!(plan: :plus, status: :active, pg_billing_key: "bk_existing_1",
                               current_period_start: Time.zone.parse("2026-10-15 09:00"),
                               current_period_end: period_end)
    fake = FakePortOneClient.new(get_billing_key: issued_info(billing_key: "bk_existing_1"))

    error = assert_raises(Subscriptions::UpgradeService::UpgradeError) do
      Subscriptions::UpgradeService.new(user: @user, action: :register_card,
                                        billing_key: "bk_existing_1",
                                        channel_key: @billing_channel_key, client: fake).call
    end

    assert_equal "이미 등록된 카드가 있습니다", error.message
    assert_empty fake.calls[:get_billing_key]             # 포트원 API 호출 없음
    assert_empty fake.calls[:issue_billing_key]
    subscription = @user.subscription.reload
    assert_equal "bk_existing_1", subscription.pg_billing_key
    assert_equal period_end, subscription.current_period_end
  end

  test "체험 중(키 없음)·해지(키 있음)·만료(Free) 구독은 카드 등록을 허용한다 (PLAN-5 C-1)" do
    travel_to(Time.zone.parse("2026-10-15 09:00")) do
      # 1) trialing (키 없음)
      @user.create_subscription!(plan: :plus, status: :trialing, trial_ends_at: 10.days.from_now)
      fake = FakePortOneClient.new(get_billing_key: issued_info(billing_key: "bk_trial_1"))
      Subscriptions::UpgradeService.new(user: @user, action: :register_card,
                                        billing_key: "bk_trial_1",
                                        channel_key: @billing_channel_key, client: fake).call
      assert_predicate @user.subscription.reload, :active?
      assert_equal "bk_trial_1", @user.subscription.pg_billing_key

      # 2) cancelled (키 있음 — 해지 잔여 기간 중 재등록: 기존 주기 말 유지·즉시 차감 없음)
      existing_end = Time.zone.parse("2026-11-20 09:00")
      @user.subscription.update!(status: :cancelled, current_period_end: existing_end)
      fake = FakePortOneClient.new(get_billing_key: issued_info(billing_key: "bk_reregister_1"))
      Subscriptions::UpgradeService.new(user: @user, action: :register_card,
                                        billing_key: "bk_reregister_1",
                                        channel_key: @billing_channel_key, client: fake).call
      sub = @user.subscription.reload
      assert_predicate sub, :active?
      assert_equal "bk_reregister_1", sub.pg_billing_key
      assert_equal existing_end, sub.current_period_end
      assert_empty fake.calls[:charge_billing_key]

      # 3) expired (Free — 키 없음: 즉시 첫 차감 후 1개월 선불 주기)
      @user.subscription.update!(plan: :free, status: :expired, pg_billing_key: nil,
                                 current_period_start: nil, current_period_end: nil)
      fake = FakePortOneClient.new(get_billing_key: issued_info(billing_key: "bk_expired_1"))
      Subscriptions::UpgradeService.new(user: @user, action: :register_card,
                                        billing_key: "bk_expired_1",
                                        channel_key: @billing_channel_key, client: fake).call
      sub = @user.subscription.reload
      assert_predicate sub, :active?
      assert_equal "bk_expired_1", sub.pg_billing_key
      assert_equal 1, fake.calls[:charge_billing_key].size
    end
  end

  test "검증 실패(고객·채널·환경·삭제)는 거부되고 구독이 유지된다 (fail-closed)" do
    @user.create_subscription!(plan: :free)
    customer_id = @user.subscription.reload.pg_customer_key
    mismatches = {
      customer: FakePortOneClient.issued_billing_key(billing_key: "bk_1", customer_id: "cust_other",
                                                     channel_key: @billing_channel_key),
      channel: FakePortOneClient.issued_billing_key(billing_key: "bk_1", customer_id: customer_id,
                                                    channel_key: "ch_other"),
      deleted: FakePortOneClient.issued_billing_key(billing_key: "bk_1", customer_id: customer_id,
                                                    channel_key: @billing_channel_key)
                               .merge(deletedAt: "2026-12-01T10:00:00Z"),
      env: FakePortOneClient.issued_billing_key(billing_key: "bk_1", customer_id: customer_id,
                                                channel_key: @billing_channel_key,
                                                channel_type: "LIVE") # 비운영 기대값 TEST
    }

    mismatches.each do |reason, info|
      fake = FakePortOneClient.new(get_billing_key: info)

      error = assert_raises(Subscriptions::UpgradeService::UpgradeError) do
        Subscriptions::UpgradeService.new(user: @user, action: :register_card,
                                          billing_key: "bk_1",
                                          channel_key: @billing_channel_key, client: fake).call
      end

      assert_match(/카드 등록이 완료되지 않았습니다/, error.message)
      refute_match(/bk_1/, error.message)                 # 키 값은 안내에 노출하지 않는다
      subscription = @user.subscription.reload
      assert_predicate subscription, :free?               # 플랜 전환 없음
      assert_nil subscription.pg_billing_key
      assert_not_nil reason                               # 사유 분기 존재 확인(문서화 용도)
    end
  end

  test "빌링키 조회 실패 시 거부되고 구독이 유지된다 (포트원 ApiError 전파)" do
    @user.create_subscription!(plan: :free)
    fake = FakePortOneClient.new(raise_on: { get_billing_key:
                            PortOne::ApiError.new(status: 404, code: "BILLING_KEY_NOT_FOUND",
                                                  message: "빌링키가 존재하지 않습니다") })

    error = assert_raises(Subscriptions::UpgradeService::UpgradeError) do
      Subscriptions::UpgradeService.new(user: @user, action: :register_card,
                                        billing_key: "bk_gone", channel_key: @billing_channel_key,
                                        client: fake).call
    end

    assert_match(/카드 등록에 실패했습니다/, error.message)
    assert_predicate @user.subscription.reload, :free?
    assert_nil @user.subscription.pg_billing_key
  end

  test "토큰 경로에서 발급은 성공해도 재조회 검증 실패면 저장하지 않는다 (confirm 후 우회 차단)" do
    @user.create_subscription!(plan: :free)
    foreign_info = FakePortOneClient.issued_billing_key(
      billing_key: "tok_token_path_foreign", customer_id: "cust_of_someone_else",
      channel_key: @billing_channel_key, channel_type: "TEST"
    )
    fake = FakePortOneClient.new(issue_billing_key: { billingKey: "tok_token_path_foreign" },
                                 get_billing_key: foreign_info)

    io = StringIO.new
    original_logger = Rails.logger
    Rails.logger = Logger.new(io)

    begin
      error = assert_raises(Subscriptions::UpgradeService::UpgradeError) do
        Subscriptions::UpgradeService.new(user: @user, action: :register_card,
                                          issue_token: "issue_foreign_1",
                                          channel_key: @billing_channel_key, client: fake).call
      end
    ensure
      Rails.logger = original_logger
    end

    assert_match(/카드 등록이 완료되지 않았습니다/, error.message)
    subscription = @user.subscription.reload
    assert_predicate subscription, :free?
    assert_nil subscription.pg_billing_key
    # 발급(confirm)과 재조회(get_billing_key)는 모두 일어났다 — 저장만 막힌다(fail-closed)
    assert_equal [ { billing_key: "tok_token_path_foreign", store_id: nil } ],
                 fake.calls[:get_billing_key]
    # 로그에는 사유·회원 id만 있고 키·토큰 값은 없다(P4)
    assert_match(/reason=customer_mismatch/, io.string)
    assert_match(/user_id=#{@user.id}/, io.string)
    assert_not_includes io.string, "tok_token_path_foreign"
    assert_not_includes io.string, "issue_foreign_1"
  end

test "토큰 경로에서 발급 성공 뒤 재조회가 ApiError면 거부되고 구독이 유지된다" do
  @user.create_subscription!(plan: :free)
  fake = FakePortOneClient.new(
    issue_billing_key: { billingKey: "tok_retrieve_timeout" },
    raise_on: { get_billing_key:
                PortOne::ApiError.new(status: nil, code: "TIMEOUT", message: "응답 시간 초과") }
  )

  error = assert_raises(Subscriptions::UpgradeService::UpgradeError) do
    Subscriptions::UpgradeService.new(user: @user, action: :register_card,
                                      issue_token: "issue_retrieve_1",
                                      channel_key: @billing_channel_key, client: fake).call
  end

  assert_match(/카드 등록에 실패했습니다/, error.message)
  subscription = @user.subscription.reload
  assert_predicate subscription, :free?
  assert_nil subscription.pg_billing_key
  assert_equal [ { billing_key: "tok_retrieve_timeout", store_id: nil } ],
               fake.calls[:get_billing_key]
end

test "빌링키 발급 실패 시 거부되고 구독이 유지된다 (포트원 ApiError 전파)" do
    @user.create_subscription!(plan: :free)
    fake = FakePortOneClient.new(raise_on: { issue_billing_key:
                            PortOne::ApiError.new(status: 400, code: "PG_PROVIDER_ERROR",
                                                  message: "유효하지 않은 카드입니다") })

    error = assert_raises(Subscriptions::UpgradeService::UpgradeError) do
      Subscriptions::UpgradeService.new(user: @user, action: :register_card,
                                        issue_token: "issue_bad", channel_key: @billing_channel_key, client: fake).call
    end

    assert_match(/카드 등록에 실패했습니다/, error.message)
    assert_match(/유효하지 않은 카드입니다/, error.message)
    subscription = @user.subscription.reload
    assert_predicate subscription, :free?                  # 플랜 전환 없음
    assert_nil subscription.pg_billing_key
  end

  # ── cancel (해지 — PLAN-5) ──

  test "이용 중 Plus의 해지는 취소 상태로 바꾸고 기간 말까지 Plus를 유지한다" do
    @user.create_subscription!(plan: :plus, status: :active, pg_billing_key: "tok_billing_1",
                               current_period_start: Time.zone.parse("2026-10-01 00:00"),
                               current_period_end: Time.zone.parse("2026-10-31 23:59:59"))

    travel_to(Time.zone.parse("2026-10-15 09:00")) do
      Subscriptions::UpgradeService.new(user: @user, action: :cancel,
                                        client: FakePortOneClient.new).call

      subscription = @user.subscription.reload
      assert_predicate subscription, :cancelled?
      assert_predicate subscription, :plus?                      # 기간 유지
      assert_equal Time.zone.parse("2026-10-31 23:59:59"), subscription.current_period_end
    end
  end

  test "Plus가 아닌 구독의 해지는 거부된다 (Free 해지는 넌센스 상태 방지 — 이슈 #6)" do
    @user.create_subscription!(plan: :free)   # free/active

    error = assert_raises(Subscriptions::UpgradeService::UpgradeError) do
      Subscriptions::UpgradeService.new(user: @user, action: :cancel,
                                        client: FakePortOneClient.new).call
    end

    assert_match(/해지할 이용 중인 Plus/, error.message)
    subscription = @user.subscription.reload
    assert_predicate subscription, :active?
    assert_predicate subscription, :free?
  end

  test "체험 중 구독도 해지할 수 있다 (Plus 이용 중 포함 — 이슈 #6)" do
    @user.create_subscription!(plan: :plus, status: :trialing, trial_ends_at: 10.days.from_now)

    Subscriptions::UpgradeService.new(user: @user, action: :cancel,
                                      client: FakePortOneClient.new).call

    assert_predicate @user.subscription.reload, :cancelled?
    assert_predicate @user.subscription, :plus?
  end

  # ── expire (체험 종료 강등 — 멱등) ──

  test "체험 종료 강등은 Free로 복귀시키고 카드 정보를 폐기한다" do
    @user.create_subscription!(plan: :plus, status: :trialing, trial_ends_at: 1.day.ago,
                               pg_billing_key: "tok_billing_1")

    travel_to(Time.zone.parse("2026-10-15 06:00")) do
      Subscriptions::UpgradeService.new(user: @user, action: :expire,
                                        client: FakePortOneClient.new).call

      subscription = @user.subscription.reload
      assert_predicate subscription, :free?
      assert_predicate subscription, :expired?
      assert_nil subscription.pg_billing_key
    end
  end

  test "이미 만료된 구독의 강등은 무변경으로 흡수된다 (잡 재실행 멱등)" do
    @user.create_subscription!(plan: :free, status: :expired)

    result = Subscriptions::UpgradeService.new(user: @user, action: :expire,
                                               client: FakePortOneClient.new).call

    assert_equal @user.subscription.reload, result
    assert_predicate @user.subscription, :expired?
  end

  # ── renew (자동 갱신 — 잡 전용) ──

  test "갱신은 빌링키 차감 후 주문(paid)을 남기고 주기를 1개월 연장한다 (PLAN-2·PLAN-5)" do
    @user.create_subscription!(plan: :plus, status: :active, pg_billing_key: "tok_billing_1",
                               pg_customer_key: "cust_1",
                               current_period_start: Time.zone.parse("2026-10-01 00:00"),
                               current_period_end: Time.zone.parse("2026-10-31 23:59:59"))
    fake = FakePortOneClient.new(
      charge_billing_key: { payment: { id: "payment_renew_1", status: "PAID" } }
    )

    travel_to(Time.zone.parse("2026-11-01 06:05")) do
      Subscriptions::UpgradeService.new(user: @user, action: :renew, channel_key: @billing_channel_key, client: fake).call

      order = @user.orders.sole
      assert_predicate order, :paid?
      assert_predicate order, :plus_monthly?
      assert_equal 9_900, order.amount
      assert_not_nil order.paid_at
      assert_equal({ "payment" => { "id" => "payment_renew_1", "status" => "PAID" } },
                   order.metadata)

      subscription = @user.subscription.reload
      assert_predicate subscription, :active?                # 갱신 — 만료 아님
      # 주기 연장은 이전 주기 종료일을 시작으로 한다
      assert_equal Time.zone.parse("2026-10-31 23:59:59"), subscription.current_period_start
      assert_equal Time.zone.parse("2026-11-30 23:59:59"), subscription.current_period_end
    end
    charge = fake.calls[:charge_billing_key].sole
    assert_equal 9_900, charge[:amount]                      # 서버 원값 차감
    assert_equal "tok_billing_1", charge[:billing_key]
    assert_equal "받을돈 Plus 월 구독", charge[:order_name]
    assert_equal @billing_channel_key, charge[:channel_key]  # 정기결제 채널
    assert_equal @user.orders.sole.pg_order_id, charge[:payment_id]  # 결제 ID = 주문번호
    assert_equal @user.orders.sole.pg_order_id, @user.orders.sole.pg_payment_id
  end

  test "명확한 차감 실패는 실패 주문 기록과 dunning 1단계(D+1) 진입을 한 번에 수행한다 (PLAN-5 — 2026-11-16 확정)" do
    # 구 정책("즉시 만료")은 PLAN-5 dunning 확정으로 폐기 — 명확 실패는 재시도 스케줄에 진입한다.
    @user.create_subscription!(plan: :plus, status: :active, pg_billing_key: "tok_billing_1",
                               current_period_end: Time.zone.parse("2026-10-31 23:59:59"))
    fake = FakePortOneClient.new(raise_on: { charge_billing_key:
                            PortOne::ApiError.new(status: 400, code: "PG_PROVIDER_ERROR",
                                                  message: "PG사 승인이 거절되었습니다",
                                                  pg_code: "F1001", pg_message: "한도초과") })

    error = assert_raises(Subscriptions::UpgradeService::UpgradeError) do
      travel_to(Time.zone.parse("2026-11-01 06:05")) do
        Subscriptions::UpgradeService.new(user: @user, action: :renew, channel_key: @billing_channel_key, client: fake).call
      end
    end

    assert_match(/자동 결제에 실패했습니다/, error.message)
    order = @user.orders.sole
    assert_predicate order, :failed?
    assert_equal({ "code" => "PG_PROVIDER_ERROR", "message" => "PG사 승인이 거절되었습니다",
                   "pg_code" => "F1001", "pg_message" => "한도초과" }, order.metadata)
    subscription = @user.subscription.reload
    assert_predicate subscription, :active?                  # 즉시 강등 아님 — 재시도 대기
    assert_predicate subscription, :plus?
    assert_equal 1, subscription.dunning_stage
    assert_equal Time.zone.parse("2026-11-02 06:05"), subscription.next_retry_at  # D+1
    assert_not_nil subscription.last_payment_failed_at
    assert_equal "tok_billing_1", subscription.pg_billing_key  # 재차감용 빌링키 유지
  end

  test "모호한 차감 실패(타임아웃)는 구독을 유지하고 pending 주문으로 회복을 연다 (이슈 #4)" do
    @user.create_subscription!(plan: :plus, status: :active, pg_billing_key: "tok_billing_1",
                               current_period_end: Time.zone.parse("2026-10-31 23:59:59"))
    fake = FakePortOneClient.new(raise_on: { charge_billing_key:
                            PortOne::ApiError.new(status: nil, code: "TIMEOUT",
                                                  message: "응답 시간 초과") })

    error = assert_raises(Subscriptions::UpgradeService::UpgradeError) do
      travel_to(Time.zone.parse("2026-11-01 06:05")) do
        Subscriptions::UpgradeService.new(user: @user, action: :renew, channel_key: @billing_channel_key, client: fake).call
      end
    end

    assert_match(/자동 결제 확인이 지연되고 있습니다/, error.message)
    order = @user.orders.sole
    assert_predicate order, :pending?                        # 실패 확정 금지 — 실제 성공일 수 있음
    assert_predicate order.metadata["ambiguous"], :present?  # 모호 실패 이력
    subscription = @user.subscription.reload
    assert_predicate subscription, :active?                  # 구독 유지
    assert_equal Time.zone.parse("2026-10-31 23:59:59"), subscription.current_period_end
  end

  test "잔존 pending 갱신 주문은 같은 결제 ID로 재사용된다 (포트원 중복 차감 거부 의존 — 이슈 #4)" do
    @user.create_subscription!(plan: :plus, status: :active, pg_billing_key: "tok_billing_1",
                               current_period_end: Time.zone.parse("2026-10-31 23:59:59"))
    leftover = @user.orders.create!(product: :plus_monthly, amount: 9_900,
                                    pg_order_id: "order-renew-leftover-1")
    fake = FakePortOneClient.new(
      charge_billing_key: { payment: { id: "order-renew-leftover-1", status: "PAID" } }
    )

    travel_to(Time.zone.parse("2026-11-01 06:05")) do
      Subscriptions::UpgradeService.new(user: @user, action: :renew, channel_key: @billing_channel_key, client: fake).call

      assert_equal 1, @user.orders.count                     # 새 주문 누적 없음
      assert_predicate leftover.reload, :paid?
      assert_equal "order-renew-leftover-1", leftover.pg_payment_id
    end
    assert_equal "order-renew-leftover-1", fake.calls[:charge_billing_key].sole[:payment_id]
  end

  test "주기가 남은 이용 중 구독의 갱신은 차감도 주문도 만들지 않는다 (멱등)" do
    @user.create_subscription!(plan: :plus, status: :active, pg_billing_key: "tok_billing_1",
                               current_period_end: 10.days.from_now)
    fake = FakePortOneClient.new

    Subscriptions::UpgradeService.new(user: @user, action: :renew, channel_key: @billing_channel_key, client: fake).call

    assert_empty fake.calls[:charge_billing_key]
    assert_empty @user.orders
    assert_predicate @user.subscription.reload, :active?
  end

  test "웹훅 회복은 pending 갱신 주문을 paid로 확정하고 주기를 연장한다 (settle_renewal — 이슈 #4)" do
    subscription = @user.create_subscription!(plan: :plus, status: :active,
                                              pg_billing_key: "tok_billing_1",
                                              current_period_end: Time.zone.parse("2026-10-31 23:59:59"))
    order = @user.orders.create!(product: :plus_monthly, amount: 9_900,
                                 pg_order_id: "order-renew-pending-1",
                                 metadata: { "ambiguous" => true })
    fake = FakePortOneClient.new

    travel_to(Time.zone.parse("2026-11-02 09:00")) do
      result = Subscriptions::UpgradeService.new(
        user: @user, action: :settle_renewal, order: order,
        payment: { id: "payment_settle_1", status: "PAID" }, client: fake
      ).call

      assert_equal order.reload, result
      assert_predicate order, :paid?
      assert_equal "payment_settle_1", order.pg_payment_id
      subscription.reload
      assert_equal Time.zone.parse("2026-10-31 23:59:59"), subscription.current_period_start
      assert_equal Time.zone.parse("2026-11-30 23:59:59"), subscription.current_period_end
    end
  end

  test "웹훅 회복은 Plus 갱신 주문이 아니면 거부된다 (settle_renewal 가드)" do
    pass_order = @user.orders.create!(product: :collection_pass, amount: 4_000,
                                      pg_order_id: "order-pass-not-renewal-1")

    error = assert_raises(Subscriptions::UpgradeService::UpgradeError) do
      Subscriptions::UpgradeService.new(user: @user, action: :settle_renewal, order: pass_order,
                                        payment: { id: "payment_x", status: "PAID" },
                                        client: FakePortOneClient.new).call
    end

    assert_match(/Plus 갱신 주문이 아닙니다/, error.message)
    assert_predicate pass_order.reload, :pending?
  end

  test "갱신 대상이 아니면(해지·카드 부재) 차감 없이 만료 강등한다" do
    @user.create_subscription!(plan: :plus, status: :cancelled, pg_billing_key: "tok_billing_1",
                               current_period_end: 1.day.ago)
    fake = FakePortOneClient.new

    Subscriptions::UpgradeService.new(user: @user, action: :renew, channel_key: @billing_channel_key, client: fake).call

    assert_empty fake.calls[:charge_billing_key]             # 차감 시도 없음
    assert_predicate @user.subscription.reload, :expired?
    assert_predicate @user.subscription, :free?
  end

  test "이용 중이어도 빌링키가 없으면 갱신 없이 만료 강등한다" do
    @user.create_subscription!(plan: :plus, status: :active,   # 카드 정보 없음
                               current_period_end: 1.day.ago)
    fake = FakePortOneClient.new

    Subscriptions::UpgradeService.new(user: @user, action: :renew, channel_key: @billing_channel_key, client: fake).call

    assert_empty fake.calls[:charge_billing_key]
    assert_predicate @user.subscription.reload, :expired?
  end

  test "알 수 없는 처리는 거부된다 (진입점 가드)" do
    error = assert_raises(Subscriptions::UpgradeService::UpgradeError) do
      Subscriptions::UpgradeService.new(user: @user, action: :teleport,
                                        client: FakePortOneClient.new).call
    end

    assert_match(/알 수 없는 구독 처리/, error.message)
  end
end
