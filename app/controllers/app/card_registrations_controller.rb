# 비로그인 카드 등록 전용 페이지(PLAN-5·Q40) — PC에서 KG이니시스 공동인증서 제약 때문에
# 막히는 카드 등록을 24시간·1회용 토큰(QR/URL)으로 휴대폰에서 로그인 없이 완료한다.
# 성공 콜백은 App::SubscriptionsController::CardCallback(UpgradeService + BillingKeyVerifier)을
# 그대로 재사용하며, 완료 즉시 토큰을 consume!해 재사용을 막는다.
# 전 경로 noindex(SURF-3)이며 토큰·빌링키 값은 로그에 남기지 않는다.
class App::CardRegistrationsController < ApplicationController
  include AllowAllBrowsers
  include App::SubscriptionsController::CardCallback

  layout "application"

  allow_unauthenticated_access only: %i[ show callback ]
  rate_limit to: 30, within: 10.minutes, by: -> { ClientIp.of(request) }, only: %i[ show callback ]

  before_action :set_noindex_header

  USER_CANCEL_MESSAGE = "결제창을 닫았습니다. 다시 시도할 수 있습니다."

  def show
    token_record = CardRegistrationToken.find_by_plain(params[:token])
    @state = resolve_token_state(token_record)
    load_ready_context(token_record.user) if @state == :ready
    render :show, status: (@state == :invalid ? :gone : :ok)
  end

  def callback
    token_record = CardRegistrationToken.find_by_plain(params[:token])
    return render_unavailable_callback(token_record) unless token_record&.usable?
    return redirect_callback_failure(card_callback_alert(user_cancel_message: USER_CANCEL_MESSAGE)) if card_callback_missing_or_failed?

    execute_card_registration!(user: token_record.user)
    token_record.consume!
    redirect_to card_registration_path(token: params[:token]), status: :see_other
  rescue Subscriptions::UpgradeService::UpgradeError => e
    redirect_callback_failure(e.message)
  end

  private

  def set_noindex_header
    response.set_header("X-Robots-Tag", "noindex, nofollow")
  end

  def resolve_token_state(token_record)
    return :invalid if token_record.nil?

    subscription = token_record.user.subscription
    if token_record.usable?
      active_card_registered?(subscription) ? :completed : :ready
    elsif completed_token?(token_record)
      :completed
    else
      :invalid
    end
  end

  def completed_token?(token_record)
    token_record.present? && token_record.used? && active_card_registered?(token_record.user.subscription)
  end

  def active_card_registered?(subscription)
    subscription.present? && subscription.pg_billing_key.present? &&
      (subscription.active? || subscription.trialing?)
  end

  def load_ready_context(user)
    @subscription = user.subscription || user.create_subscription!(plan: :free)
    @display_name = user.display_name.presence || user.email
    @portone_store_id = Rails.application.credentials.dig(:portone, :store_id)
    @portone_channel_key_billing = PortOne::ChannelKey.billing
    @portone_customer_name = user.display_name
    @portone_customer_phone = user.phone
    @portone_customer_email = user.email
    @portone_billing_issue_id = SecureRandom.uuid
    @callback_url = card_registration_callback_url(token: params[:token])
  end

  def render_unavailable_callback(token_record)
    if completed_token?(token_record)
      redirect_to card_registration_path(token: params[:token]), status: :see_other
    else
      @state = :invalid
      render :show, status: :gone
    end
  end

  def redirect_callback_failure(message)
    redirect_to card_registration_path(token: params[:token]), status: :see_other, alert: message
  end
end
