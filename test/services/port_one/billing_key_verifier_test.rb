require "test_helper"
require_relative "../../test_helpers/fake_portone_client"

# 빌링키 확정 검증기(PLAN-5 — 2026-12-01) 단위 테스트. 응답 픽스처는 2026-12-01 운영 실측
# 형태(FakePortOneClient.issued_billing_key — channelGroup 없음·status "ISSUED")를 그대로
# 재현하고, 변형은 테스트 안에서 명시적으로 만든다. 모든 실패 시나리오는 VerificationError의
# reason으로 판정한다(fail-closed — 모르는 형태는 전부 실패).
class PortOne::BillingKeyVerifierTest < ActiveSupport::TestCase
  setup do
    @info = FakePortOneClient.issued_billing_key(billing_key: "bk_issued_1",
                                                 customer_id: "cust_sub_1",
                                                 channel_key: "ch_billing_test",
                                                 channel_type: "TEST")
  end

  def verify(info: @info, billing_key: "bk_issued_1", customer_id: "cust_sub_1",
             channel_key: "ch_billing_test", live_channel: false)
    PortOne::BillingKeyVerifier.verify!(info:, billing_key:, customer_id:,
                                        channel_key:, live_channel:)
  end

  test "실측 형태(발급 완료 건)의 응답은 통과하고 info를 그대로 돌려준다" do
    assert_equal @info, verify
  end

  test "운영 기대값(LIVE 채널·live_channel true)도 통과한다" do
    info = FakePortOneClient.issued_billing_key(billing_key: "bk_live_1",
                                                customer_id: "cust_sub_1",
                                                channel_key: "ch_billing_live",
                                                channel_type: "LIVE")

    assert_equal info, verify(info: info, billing_key: "bk_live_1",
                              channel_key: "ch_billing_live", live_channel: true)
  end

  test "고객(customer.id)이 구독과 다르면 customer_mismatch로 실패한다" do
    info = FakePortOneClient.issued_billing_key(billing_key: "bk_other_customer",
                                                customer_id: "cust_other", channel_key: "ch_billing_test")
    assert_verification_error(:customer_mismatch) { verify(info: info) }
  end

  test "기대 customer_id가 비어 있으면 응답 customer.id가 nil이어도 customer_mismatch로 실패한다 (O-1)" do
    info = @info.merge(customer: {})
    assert_verification_error(:customer_mismatch) { verify(info: info, customer_id: nil) }
    assert_verification_error(:customer_mismatch) { verify(info: info, customer_id: "") }
  end

  test "채널 키가 정기결제 채널과 다르면 channel_mismatch로 실패한다" do
    info = FakePortOneClient.issued_billing_key(billing_key: "bk_other_channel",
                                                customer_id: "cust_sub_1", channel_key: "ch_normal_other")
    assert_verification_error(:channel_mismatch) { verify(info: info) }
  end

  test "채널 type이 환경 기대값과 다르면(LIVE↔TEST) env_mismatch로 실패한다" do
    assert_verification_error(:env_mismatch) do
      verify(info: @info.merge(channels: @info[:channels].map { |c| c.merge(type: "LIVE") }))
    end
    info_live = FakePortOneClient.issued_billing_key(billing_key: "bk_live_2",
                                                     customer_id: "cust_sub_1",
                                                     channel_key: "ch_billing_live",
                                                     channel_type: "TEST") # 운영에서 TEST 채널
    assert_verification_error(:env_mismatch) do
      verify(info: info_live, billing_key: "bk_live_2", channel_key: "ch_billing_live",
             live_channel: true)
    end
  end

  test "삭제 완료 건(deletedAt 존재)은 deleted로 실패한다" do
    info = @info.merge(deletedAt: "2026-12-01T10:00:00Z")
    assert_verification_error(:deleted) { verify(info: info) }
  end

  test "조회한 발급 건의 billingKey가 전달된 키와 다르면 key_mismatch로 실패한다" do
    assert_verification_error(:key_mismatch) { verify(billing_key: "bk_tampered") }
  end

  test "문자열 키 해시·channels가 배열 아님·nil은 malformed로 실패한다" do
    string_keyed = JSON.parse(@info.to_json, symbolize_names: false)
    assert_verification_error(:malformed) { verify(info: string_keyed) }

    assert_verification_error(:channel_mismatch) do
      verify(info: @info.merge(channels: "not-an-array"))
    end
    assert_verification_error(:malformed) { verify(info: nil) }
    assert_verification_error(:malformed) { verify(info: "ISSUED") }
    assert_verification_error(:malformed) { verify(info: []) }
  end

  test "customer·channels가 Hash/Array 외 형태여도 TypeError가 아니라 검증 실패로 떨어진다" do
    assert_verification_error(:customer_mismatch) do
      verify(info: @info.merge(customer: "cust_sub_1"))
    end
    assert_verification_error(:channel_mismatch) do
      verify(info: @info.merge(channels: [ "junk", { key: "ch_other" } ]))
    end
    # type이 없는 채널 항목은 TypeError 없이 env 실패로 떨어진다(fail-closed)
    assert_verification_error(:env_mismatch) do
      verify(info: @info.merge(channels: [ { key: "ch_billing_test" }, "junk" ]))
    end
  end

  private

  def assert_verification_error(reason)
    error = assert_raises(PortOne::BillingKeyVerifier::VerificationError) { yield }
    assert_equal reason, error.reason
    assert_equal PortOne::BillingKeyVerifier::VerificationError::REASON_LABELS.fetch(reason),
                 error.label
  end
end
