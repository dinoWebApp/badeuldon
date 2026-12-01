# 구독 상태 전환(F-PLAN) — create: 체험 시작, update: 카드 등록(빌링키 확정 — 위젯 GET 콜백과
# 수동 PATCH가 빌링키·발급 토큰 유무로 수렴), cancel: 해지(PATCH 전용). 흐름·가드는
# Subscriptions::UpgradeService가 담당하고 컨트롤러는 진입·응답만 한다.
#
# 쿠폰 예약은 가입 시(추천 코드 → Sales::AttachFirstChargeCouponService)로 한정한다 —
# 2026-11-20 사용자 판정: 대시보드 수동 쿠폰 등록 경로(구 PATCH coupon_code 분기)는 제외.
# 예약 쿠폰의 실제 소비는 첫 Plus 차감 성공 시 UpgradeService가 한다(ADMIN-4 — Q12).
#
# 이슈 #5 — GET은 CSRF 검증 대상이 아니므로 상태 변경(해지)을 GET이 닿는 경로에 두지 않는다.
# card_callback(GET)은 카드 인증 결과(빌링키 발급 토큰) 수신 전용이고, 해지는 CSRF 토큰 검증
# 대상인 PATCH 전용 액션으로만 수행된다.
class App::SubscriptionsController < App::BaseController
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
    if issue_token.blank? && (billing_key.blank? || params[:code].present?)
      return redirect_to app_billing_path, status: :see_other, alert: card_callback_alert
    end

    Subscriptions::UpgradeService.new(user: Current.user, action: :register_card,
                                      billing_key: billing_key, issue_token: issue_token).call
    record_coupon_redeemed_audit
    redirect_to app_billing_path, status: :see_other,
                notice: "카드가 등록되어 Plus 이용이 활성화되었습니다."
  rescue Subscriptions::UpgradeService::UpgradeError => e
    redirect_to app_billing_path, status: :see_other, alert: e.message
  end

  # 해지(PLAN-5) — Plus 이용 중만 허용(이슈 #6 — Free 해지 불가). 기간 종료까지 이용 유지.
  def cancel
    Subscriptions::UpgradeService.new(user: Current.user, action: :cancel).call
    redirect_to app_billing_path, status: :see_other,
                notice: "Plus 구독이 해지되었습니다. 현재 결제 기간까지 이용할 수 있습니다."
  rescue Subscriptions::UpgradeService::UpgradeError => e
    redirect_to app_billing_path, status: :see_other, alert: e.message
  end

  private

  # 구독 활성(카드 등록) 성공 + 쿠폰 예약 존재 시 coupon_redeemed 감사(ADMIN-4 추적 — 관리
  # 행위가 아니라 admin 부재로 기록). 실제 used_count 소비는 첫 차감 성공 시점이다.
  def record_coupon_redeemed_audit
    subscription = Current.user.subscription
    return if subscription.blank? || subscription.coupon_id.blank?

    AuditLogs::RecordService.call(action: "coupon_redeemed", target: subscription,
                                  detail: subscription.coupon.code, ip: ClientIp.of(request))
  end

  # 카드 인증 위젯이 돌려준 결과 — SDK의 기본 응답은 billingKey이고 수동 승인 모드만
  # billingIssueToken을 돌려준다(PLAN-5 2026-12-01). 전달 경로는 2종이다(C2): SDK 리다이렉트는
  # 응답 필드명 그대로 billingKey·billingIssueToken 쿼리로, PC 위젯 Promise 폴백(JS 수동 이동)은
  # 같은 쿼리명으로 온다(구 issue_token 쿼리도 호환을 위해 수용). 토큰 경로만 서버가
  # 포트원 /billing-keys/confirm으로 발급한다.
  def issue_token
    @issue_token ||= params[:issue_token].presence || params[:billingIssueToken].presence
  end

  def billing_key
    return @billing_key if defined?(@billing_key)

    raw = params[:billingKey].presence
    @billing_key = (raw == "NEEDS_CONFIRMATION") ? nil : raw
  end

  # 실패·취소 리디렉션 또는 빈 요청의 사용자 안내 — 실패는 SDK가 code·message 쿼리로 전달하고,
  # 값 자체는 안내 문구 외에 저장·로그하지 않는다(P4). message는 길이 제한(100자)으로 절단한다.
  def card_callback_alert
    if params[:code].present?
      detail = params[:message].to_s.squish.truncate(100).presence || params[:code]
      "카드 등록이 완료되지 않았습니다 (#{detail})"
    else
      "카드 등록 정보가 없습니다. 다시 시도해 주세요"
    end
  end
end
