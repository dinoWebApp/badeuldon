require "base64"
require "digest"

# 비로그인 카드 등록 전용 페이지(PLAN-5·Q40) — 24시간·1회용.
# PC 요금제 화면에서 발급한 QR·URL로 휴대폰에서 로그인 없이 카드 등록(빌링키 발급)만
# 수행할 때 사용한다. 평문 토큰은 DB에 저장하지 않고 SHA-256 다이제스트만 보관한다.
class CardRegistrationToken < ApplicationRecord
  DEFAULT_TTL = 24.hours

  belongs_to :user

  validates :token_digest, presence: true, uniqueness: true
  validates :expires_at, presence: true

  # 원문 토큰을 발급하고 SHA-256 해시만 저장한다. 호출자에게 원문(plain_token)을 반환한다.
  # 같은 회원의 사용 가능한 이전 토큰은 무효화(used_at)해 한 번에 하나만 유효하게 유지한다.
  def self.issue_for!(user, ttl: DEFAULT_TTL)
    plain_token = SecureRandom.urlsafe_base64(32)
    now = Time.current
    transaction do
      revoke_active_for!(user, at: now)
      create!(
        user: user,
        token_digest: digest(plain_token),
        expires_at: now + ttl
      )
    end
    plain_token
  end

  # 같은 회원의 아직 사용 가능한 이전 토큰을 일괄 무효화한다.
  def self.revoke_active_for!(user, at: Time.current)
    where(user: user, used_at: nil)
      .where("expires_at > ?", at)
      .update_all(used_at: at, updated_at: at)
  end

  # 사용 가능한 토큰(미사용 && 만료 시각이 미래)만 조회한다. 만료·사용 완료·공백은 nil.
  def self.lookup(plain_token)
    return nil if plain_token.blank?

    where(token_digest: digest(plain_token), used_at: nil)
      .where("expires_at > ?", Time.current)
      .first
  end

  # 상태(만료·사용 완료) 구분 안내를 위해 다이제스트 일치 행을 상태 무관 조회한다.
  def self.find_by_plain(plain_token)
    return nil if plain_token.blank?

    find_by(token_digest: digest(plain_token))
  end

  # 토큰 URL용 QR SVG data URI(PLAN-5·Q40) — rqrcode 재사용(관리자 TOTP와 동일 젬).
  def self.qr_svg_data_uri(url)
    svg = RQRCode::QRCode.new(url).as_svg(
      color: "1c1917",
      fill: "ffffff",
      module_size: 4,
      standalone: true,
      use_path: true,
      viewbox: true
    )
    "data:image/svg+xml;base64,#{Base64.strict_encode64(svg)}"
  end

  def self.digest(plain_token)
    Digest::SHA256.hexdigest(plain_token.to_s)
  end

  def usable?
    used_at.nil? && expires_at.present? && expires_at > Time.current
  end

  def used?
    used_at.present?
  end

  def expired?
    expires_at.blank? || expires_at <= Time.current
  end

  # 1회용 소비 — 최초 호출 시점의 시각을 기록하며, 이미 소비된 토큰은 그대로 유지한다(멱등).
  def consume!
    return self if used_at.present?

    with_lock do
      return self if used_at.present?

      update!(used_at: Time.current)
    end
    self
  end
end
