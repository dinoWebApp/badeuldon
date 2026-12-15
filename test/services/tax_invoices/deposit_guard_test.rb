require "test_helper"
require_relative "../../test_helpers/fake_baro_bill_client"

# TAX-1 ⑨(Q53) — 결제 전 바로빌 예치금 확인(TaxInvoices::DepositGuard) 서비스 테스트.
# 잔액 < 원가면 차단(:shortage)·10건 미만이면 사전 안내(:low_balance)·확인 실패도 fail-closed
# (:error)·TEST_GUARD는 삼키지 않고 전파한다. 결과 60초 캐시·종류별 24시간 1회 소유자 관리자
# 알림을 검증한다. 바로빌은 FakeBaroBillClient 주입(실호출 금지), 캐시는 MemoryStore 주입.
class TaxInvoices::DepositGuardTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include ActionMailer::TestHelper

  setup do
    @user = users(:gamma)   # 청구서 fixture 없는 사용자
    @cache = ActiveSupport::Cache::MemoryStore.new
    ActionMailer::Base.deliveries.clear   # 메일 단언은 이 테스트가 보낸 분만 센다(누적 방지)
  end

  # 기본 단가(110 + 11 = 121원) 대비 잔액을 바꿔 가드를 만든다.
  def guard_with_balance(balance, cache: @cache)
    TaxInvoices::DepositGuard.new(
      user: @user, cache: cache,
      client: FakeBaroBillClient.new(returns: { partner_balance: balance })
    )
  end

  test "잔액 여유(:ok)는 차단하지 않고 관리자 메일도 보내지 않는다" do
    guard = guard_with_balance(11_000)

    assert_not guard.blocked?

    assert_equal 121, guard.send(:check!)[:required]           # 세금계산서 110 + 휴폐업 11
    assert_no_enqueued_emails
  end

  test "잔액이 발행 1건 원가 미만이면 차단하고 소유자 관리자에게 부족 메일을 보낸다" do
    guard = guard_with_balance(100)

    assert_emails 2 do                                         # owner fixture 2명(ops·newbie)
      perform_enqueued_jobs do
        assert guard.blocked?
      end
    end
    assert_equal 2, ActionMailer::Base.deliveries.count
    ActionMailer::Base.deliveries.each do |mail|
      assert_equal "[받을돈 관리자] 바로빌 예치금 부족 — 세금계산서 발행 결제 차단", mail.subject
    end
  end

  test "잔액이 10건 원가 미만이면 차단은 아니고 부족 예정 메일을 보낸다" do
    guard = guard_with_balance(605)                            # 5건 분

    perform_enqueued_jobs do
      assert_not guard.blocked?
    end

    subjects = ActionMailer::Base.deliveries.map(&:subject)
    assert_equal [ "[받을돈 관리자] 바로빌 예치금 부족 예정" ] * 2, subjects
  end

  test "경계: 잔액이 원가와 같으면(121원) 차단하지 않고 10건 원가면 :ok다" do
    assert_not guard_with_balance(121).blocked?                # < 비교 — 같으면 차단 아님
    assert_not guard_with_balance(1_210).blocked?
  end

  test "ApiError면 fail-closed로 차단하고 :error 상태를 만든다" do
    guard = TaxInvoices::DepositGuard.new(
      user: @user, cache: @cache,
      client: FakeBaroBillClient.new(raise_on: { partner_balance:
        BaroBill::ClientService::ApiError.new(code: "-10002", message: "권한 없음") })
    )

    assert guard.blocked?

    assert_equal :error, guard.send(:check!)[:kind]
    assert_equal "-10002", guard.send(:check!)[:code]
  end

  test "예상 못 한 StandardError도 fail-closed로 차단한다" do
    guard = TaxInvoices::DepositGuard.new(
      user: @user, cache: @cache,
      client: FakeBaroBillClient.new(raise_on: { partner_balance: NoMethodError.new("boom") })
    )

    assert guard.blocked?

    assert_equal "NoMethodError", guard.send(:check!)[:code]
  end

  test "TEST_GUARD ApiError는 차단 상태로 삼키지 않고 그대로 전파한다" do
    guard = TaxInvoices::DepositGuard.new(
      user: @user, cache: @cache,
      client: FakeBaroBillClient.new(raise_on: { partner_balance:
        BaroBill::ClientService::ApiError.new(code: "TEST_GUARD", message: "실호출 차단") })
    )

    assert_raises(BaroBill::ClientService::ApiError) { guard.blocked? }
    assert_nil @cache.read(TaxInvoices::DepositGuard::STATE_KEY)  # 상태 미기록
  end

  test "60초 캐시 — 재호출은 바로빌을 다시 부르지 않고 만료 뒤 재조회한다" do
    client = FakeBaroBillClient.new(returns: { partner_balance: 11_000 })
    guard = TaxInvoices::DepositGuard.new(user: @user, cache: @cache, client: client)

    assert_not guard.blocked?
    assert_not guard.cached_blocked?
    travel 59.seconds do
      assert_not guard.blocked?                                # 캐시 유효 — 클라이언트 미호출
    end
    assert_equal 1, client.calls[:partner_balance].size
    assert_equal 2, client.calls[:unit_cost].size

    travel 61.seconds do
      assert_not guard.blocked?                                # 캐시 만료 — 재조회
    end
    assert_equal 2, client.calls[:partner_balance].size
  end

  test "cached_blocked?는 캐시만 읽고 클라이언트를 호출하지 않는다" do
    client = FakeBaroBillClient.new(returns: { partner_balance: 100 })
    TaxInvoices::DepositGuard.new(user: @user, cache: @cache, client: client).blocked?

    fresh = TaxInvoices::DepositGuard.new(
      user: @user, cache: @cache,
      client: FakeBaroBillClient.new(raise_on: { partner_balance: NoMethodError.new("호출되면 안 된다") })
    )

    assert fresh.cached_blocked?
  end

  test "알림은 종류별로 24시간에 1회만 보낸다 — 캐시 만료 재조회에도 종류가 같으면 추가 0건" do
    guard = guard_with_balance(100)
    perform_enqueued_jobs do
      assert_emails(2) { guard.blocked? }
    end

    travel 61.seconds do                                       # 상태 캐시는 만료 — 재조회·재알림 판정
      assert_no_enqueued_emails { guard.blocked? }
    end

    travel 25.hours do
      perform_enqueued_jobs do
        assert_emails(2) { guard.blocked? }                    # 24시간 경과 — 다시 1회씩
      end
    end
  end
end
