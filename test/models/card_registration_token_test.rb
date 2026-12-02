require "test_helper"

# 비로그인 카드 등록 전용 페이지 토큰(PLAN-5·Q40) — 24시간·1회용, 평문 비저장(SHA-256).
class CardRegistrationTokenTest < ActiveSupport::TestCase
  test "정상 발급 시 평문 토큰을 반환하고 DB에는 SHA-256 다이제스트만 저장한다" do
    travel_to(Time.zone.parse("2026-12-02 10:00:00")) do
      user = users(:delta)
      plain = CardRegistrationToken.issue_for!(user)

      assert_kind_of String, plain
      assert_operator plain.length, :>=, 32

      record = CardRegistrationToken.lookup(plain)
      assert_not_nil record
      assert_equal user, record.user
      assert_equal Digest::SHA256.hexdigest(plain), record.token_digest
      assert_not_equal plain, record.token_digest
      assert_equal Time.current + 24.hours, record.expires_at
      assert_nil record.used_at
      assert_predicate record, :usable?
    end
  end

  test "만료 시각이 지나거나 일치하면 lookup은 nil이고 usable?은 false다" do
    issued_at = Time.zone.parse("2026-12-02 10:00:00")
    plain = travel_to(issued_at) { CardRegistrationToken.issue_for!(users(:delta), ttl: 24.hours) }
    record = CardRegistrationToken.find_by!(token_digest: CardRegistrationToken.digest(plain))

    travel_to(issued_at + 24.hours) do
      assert_nil CardRegistrationToken.lookup(plain)
      assert_not_predicate record, :usable?
    end

    travel_to(issued_at + 24.hours + 1.second) do
      assert_nil CardRegistrationToken.lookup(plain)
      assert_not_predicate record, :usable?
    end
  end

  test "consume! 호출 후 lookup은 nil이고 usable?은 false이며 재호출은 멱등이다" do
    issued_at = Time.zone.parse("2026-12-02 10:00:00")
    plain = travel_to(issued_at) { CardRegistrationToken.issue_for!(users(:delta)) }

    first_consumed_at = issued_at + 5.minutes
    record = travel_to(first_consumed_at) do
      token = CardRegistrationToken.lookup(plain)
      token.consume!
      assert_equal first_consumed_at, token.reload.used_at
      assert_not_predicate token, :usable?
      assert_nil CardRegistrationToken.lookup(plain)
      token
    end

    travel_to(issued_at + 10.minutes) do
      assert_nothing_raised { record.consume! }
      assert_equal first_consumed_at, record.reload.used_at
      assert_nil CardRegistrationToken.lookup(plain)
    end
  end

  test "빈 값·미존재 토큰 조회는 nil을 반환한다" do
    assert_nil CardRegistrationToken.lookup(nil)
    assert_nil CardRegistrationToken.lookup("")
    assert_nil CardRegistrationToken.lookup("nonexistent-token")
  end

  test "user·token_digest·expires_at 필수 검증이 동작한다" do
    token = CardRegistrationToken.new
    assert_not token.valid?
    assert_not_empty token.errors[:user]
    assert_not_empty token.errors[:token_digest]
    assert_not_empty token.errors[:expires_at]
  end

  test "같은 회원이 재발급하면 이전 사용 가능 토큰은 무효화되고 다른 회원 토큰은 유지된다" do
    travel_to(Time.zone.parse("2026-12-02 10:00:00")) do
      first_plain = CardRegistrationToken.issue_for!(users(:delta))
      other_plain = CardRegistrationToken.issue_for!(users(:gamma))

      travel 1.minute
      second_plain = CardRegistrationToken.issue_for!(users(:delta))

      assert_nil CardRegistrationToken.lookup(first_plain)
      first_record = CardRegistrationToken.find_by_plain(first_plain)
      assert_not_nil first_record
      assert_predicate first_record, :used?

      assert_not_nil CardRegistrationToken.lookup(second_plain)
      assert_not_nil CardRegistrationToken.lookup(other_plain)
    end
  end

  test "qr_svg_data_uri는 Base64 인코딩된 SVG data URI를 반환한다" do
    uri = CardRegistrationToken.qr_svg_data_uri("https://badeuldon.kr/card_registrations/sample")

    assert uri.start_with?("data:image/svg+xml;base64,")
    decoded = Base64.strict_decode64(uri.delete_prefix("data:image/svg+xml;base64,"))
    assert_includes decoded, "<svg"
  end
end
