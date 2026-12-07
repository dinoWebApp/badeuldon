# 구독 상태 전환(F-PLAN) — create: 체험 시작, update: 카드 등록(빌링키 확정 — 위젯 GET 콜백과
# 수동 PATCH가 빌링키·발급 토큰 유무로 수렴), create_card_registration_token: PC QR 토큰 발급,
# cancel: 해지(PATCH 전용). 흐름·가드는 Subscriptions::UpgradeService가 담당하고 컨트롤러는
# 진입·응답만 한다.
#
# 쿠폰 예약은 가입 시(추천 코드 → Sales::AttachFirstChargeCouponService)로 한정한다 —
# 2026-11-20 사용자 판정: 대시보드 수동 쿠폰 등록 경로(구 PATCH coupon_code 분기)는 제외.
# 예약 쿠폰의 실제 소비는 첫 Plus 차감 성공 시 UpgradeService가 한다(ADMIN-4 — Q12).
#
# 이슈 #5 — GET은 CSRF 검증 대상이 아니므로 상태 변경(해지)을 GET이 닿는 경로에 두지 않는다.
# card_callback(GET)은 카드 인증 결과(빌링키 발급 토큰) 수신 전용이고, 해지는 CSRF 토큰 검증
# 대상인 PATCH 전용 액션으로만 수행된다.
class App::SubscriptionsController < App::BaseController
  # 로그인 콜백(SubscriptionsController#update)과 비로그인 QR 콜백(CardRegistrationsController#callback)이
  # 동일한 카드 등록 확정·검증·감사 경로를 공유한다(PLAN-5·Q40 — 중복 구현 방지).
  module CardCallback
    extend ActiveSupport::Concern

    private

    def execute_card_registration!(user:)
      # 즉시 첫 차감 경로(Q34)에서는 서비스가 같은 호출 안에서 쿠폰을 소비해
      # subscription.coupon_id를 nil로 만든다 — 성공 뒤 판정하면 감사가 사라지므로
      # 호출 전에 적용 쿠폰을 스냅샷해 성공 뒤 그것으로 기록한다(ADMIN-4).
      reserved_coupon_code = user.subscription&.coupon&.code
      Subscriptions::UpgradeService.new(
        user: user,
        action: :register_card,
        billing_key: card_callback_billing_key,
        issue_token: card_callback_issue_token
      ).call
      record_coupon_redeemed_audit(user, reserved_coupon_code: reserved_coupon_code)
    end

    def record_coupon_redeemed_audit(user, reserved_coupon_code: nil)
      coupon_code = reserved_coupon_code || user.subscription&.coupon&.code
      return if coupon_code.blank?

      AuditLogs::RecordService.call(action: "coupon_redeemed", target: user.subscription,
                                    detail: coupon_code, ip: ClientIp.of(request))
    end

    def card_callback_missing_or_failed?
      card_callback_issue_token.blank? && (card_callback_billing_key.blank? || params[:code].present?)
    end

    # 카드 인증 위젯이 돌려준 결과 — SDK의 기본 응답은 billingKey이고 수동 승인 모드만
    # billingIssueToken을 돌려준다(PLAN-5 2026-12-01). 전달 경로는 2종이다(C2): SDK 리다이렉트는
    # 응답 필드명 그대로 billingKey·billingIssueToken 쿼리로, PC 위젯 Promise 폴백(JS 수동 이동)은
    # 같은 쿼리명으로 온다(구 issue_token 쿼리도 호환을 위해 수용). 토큰 경로만 서버가
    # 포트원 /billing-keys/confirm으로 발급한다.
    def card_callback_issue_token
      @card_callback_issue_token ||= params[:issue_token].presence || params[:billingIssueToken].presence
    end

    def card_callback_billing_key
      return @card_callback_billing_key if defined?(@card_callback_billing_key)

      raw = params[:billingKey].presence
      @card_callback_billing_key = (raw == "NEEDS_CONFIRMATION" || raw == "undefined") ? nil : raw
    end

    def card_callback_user_cancelled?
      params[:code].to_s.include?("CANCEL") || params[:message].to_s.include?("취소")
    end

    # 실패·취소 리디렉션 또는 빈 요청의 사용자 안내 — 실패는 SDK가 code·message 쿼리로 전달하고,
    # 값 자체는 안내 문구 외에 저장·로그하지 않는다(P4). message는 길이 제한(100자)으로 절단한다.
    def card_callback_alert(user_cancel_message: nil)
      if params[:code].present?
        return user_cancel_message if user_cancel_message.present? && card_callback_user_cancelled?

        detail = params[:message].to_s.squish.truncate(100).presence || params[:code]
        "카드 등록이 완료되지 않았습니다 (#{detail})"
      else
        "카드 등록 정보가 없습니다. 다시 시도해 주세요"
      end
    end
  end

  include CardCallback

  def create
    Subscriptions::UpgradeService.new(user: Current.user, action: :start_trial).call
    redirect_to app_billing_path, status: :see_other,
                notice: "Plus 14일 무료 체험이 시작되었습니다."
  rescue Subscriptions::UpgradeService::UpgradeError => e
    redirect_to app_billing_path, status: :see_other, alert: e.message
  end

  # 카드 등록 전용 — 토큰·키 모두 없는 요청(악성 GET 링크·사용자 취소 포함)은 서비스 가드로
  # 거부되며 상태 변경으로 이어지지 않는다. coupon_code 파라미터는 받지 않는다(위 판정 주석).
  def update
    if card_callback_missing_or_failed?
      return redirect_to app_billing_path, status: :see_other, alert: card_callback_alert
    end

    execute_card_registration!(user: Current.user)
    redirect_to app_billing_path, status: :see_other,
                notice: "카드가 등록되어 Plus 이용이 활성화되었습니다."
  rescue Subscriptions::UpgradeService::UpgradeError => e
    redirect_to app_billing_path, status: :see_other, alert: e.message
  end

  # PC 요금제 화면 QR용 24시간·1회용 토큰 발급(PLAN-5·Q40).
  # 같은 회원의 이전 사용 가능 토큰은 issue_for!에서 일괄 무효화한다.
  def create_card_registration_token
    return render_card_already_registered if active_card_registered?(Current.user.subscription)

    url = card_registration_url(token: CardRegistrationToken.issue_for!(Current.user))
    payload = { url: url, qr_data_uri: CardRegistrationToken.qr_svg_data_uri(url), expires_in_hours: 24 }
    respond_to do |format|
      format.json { render json: payload, status: :created }
      format.html { redirect_to app_billing_path, status: :see_other }
    end
  end

  # 해지(PLAN-5) — Plus 이용 중만 허용(이슈 #6 — Free 해지 불가). 기간 종료까지 이용 유지.
  def cancel
    Subscriptions::UpgradeService.new(user: Current.user, action: :cancel).call
    redirect_to app_billing_path, status: :see_other,
                notice: "Plus 구독이 해지되었습니다. 결제 기간 종료 다음 날 오전에 Free로 전환됩니다."
  rescue Subscriptions::UpgradeService::UpgradeError => e
    redirect_to app_billing_path, status: :see_other, alert: e.message
  end

  private

  def active_card_registered?(subscription)
    subscription.present? && subscription.pg_billing_key.present? &&
      (subscription.active? || subscription.trialing?)
  end

  def render_card_already_registered
    respond_to do |format|
      format.json { render json: { error: "이미 등록된 카드가 있습니다" }, status: :unprocessable_entity }
      format.html { redirect_to app_billing_path, status: :see_other, alert: "이미 등록된 카드가 있습니다" }
    end
  end
end
