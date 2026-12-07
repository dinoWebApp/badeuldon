# ADMIN-4·ADMIN-11(PLAN-9) — 결제·매출 관리. 주문 이력 목록·상세·결제 취소(환불) 실행.
# 실행은 Orders::RefundService가 수행하며(포트원 결제 취소·상품 되돌리기·감사 로그),
# 컨트롤러는 결과에 따라 303/422로만 응답한다. refund 액션은 owner 전용(ADMIN-1 가드 —
# require_owner는 BaseController의 protected 메서드).
class Admin::OrdersController < Admin::BaseController
  before_action :set_order, only: %i[show refund]
  before_action :require_owner, only: :refund

  helper_method :order_status_label, :format_won, :order_product_label

  def index
    # W-3 N+1 방지 — 행별 order.user.subscription(dunning 표기)까지 미리 로딩한다.
    @orders = filtered_orders.includes(user: :subscription).order(created_at: :desc).limit(100)
    @plan_counts = Subscription.group(:status).count
    @expiring_trials = Subscription.trialing.includes(:user) # W-3 N+1 방지
                                           .where(trial_ends_at: Time.current..7.days.from_now)
                                           .order(:trial_ends_at).limit(20)
  end

  def show
  end

  # ADMIN-11·PLAN-9 — 결제 취소(환불) 실행(사유 필수). 성공 시 303 + flash 요약,
  # 실패 시 422으로 show 재렌더(500 금지 — W-1. Q35 PassInUse 차단·서비스 Result 실패·
  # 예기치 않은 예외 모두 422 안내로 수렴).
  def refund
    result = Orders::RefundService.new(admin: current_admin, order: @order,
                                       reason: refund_params[:refund_reason],
                                       ip: ClientIp.of(request)).call
    result.success? ? refund_succeeded(result) : render_refund_failure(result.errors.first)
  rescue Orders::RefundService::PassInUse => e
    render_refund_failure(e.message)
  rescue StandardError => e
    Rails.logger.error("[Admin::OrdersController#refund] #{e.class}: #{e.message}")
    render_refund_failure("환불 실행 중 오류가 발생했습니다. 포트원 콘솔에서 해당 결제의 취소 상태를 확인한 뒤 다시 실행해 주세요.")
  end

  private

  def refund_succeeded(result)
    redirect_to admin_order_path(@order), status: :see_other, notice: result.message
  end

  # W-1 — 실패 응답 공용(422 재렌더). 메시지에 스택·시크릿을 넣지 않는다.
  def render_refund_failure(message)
    flash.now[:alert] = message
    render :show, status: :unprocessable_entity
  end

  def set_order
    @order = Order.find(params[:id])
    # ADMIN-11·Q35 — 실행 폼 노출 플래그·환불 실행 정보·대상 수금 패스·확인창 문구를
    # @변수로 공급한다(뷰에서 모델 클래스 메서드 호출 금지).
    @can_refund = current_admin.owner?
    @refund_info = (@order.metadata || {})["refund"]
    @refund_target_pass = Orders::RefundService.target_pass_for(@order)
    # ADMIN-11·Q35(§7 86) — 차단 대상 주문이면 확인창 첫 문장으로 알리고 실행 버튼을 비활성화한다.
    @refund_blocked = Orders::RefundService.pass_in_use?(@order)
    @refund_effect_summary = build_refund_effect_summary(@order, @refund_target_pass)
    @refund_confirm_message = build_refund_confirm_message(@order, @refund_effect_summary)
    @formatted_metadata = format_order_metadata(@order.metadata)
  end

  def order_status_label(order)
    Orders::RefundService::ORDER_STATUS_LABELS.fetch(order.status.to_s, order.status.humanize)
  end

  def format_won(amount)
    "#{helpers.number_with_delimiter(amount.to_i)}원"
  end

  def order_product_label(order)
    return "Plus 월 구독" if order.plus_monthly?

    helpers.order_item_label(order)
  end

  def build_refund_effect_summary(order, target_pass)
    if order.plus_monthly?
      "해당 회원의 Plus 구독이 즉시 Free로 바뀌고 남은 결제 기간은 소멸됩니다" \
      "(이 주문 금액만 환불 — 다른 결제는 환불되지 않습니다)"
    elsif order.collection_pass? && order.pass?
      if target_pass
        "수금 패스(잔여 #{target_pass.remaining_uses}/#{target_pass.total_uses}건)에서 " \
        "#{PaymentPass::TOTAL_USES}건 차감됩니다(1건 이상 사용한 패스는 환불이 차단됩니다)"
      else
        "수금 패스 #{PaymentPass::TOTAL_USES}건 차감 대상(현재 보유 패스 없음, 잔여 0건)"
      end
    else
      "이미 발급·발행된 문서는 그대로입니다. 환불 뒤에는 회원이 앱에서 다시 내려받을 수 없습니다"
    end
  end

  def build_refund_confirm_message(order, effect_summary)
    # ADMIN-11·Q35(§7 86) — 차단 대상이면 첫 문장부터 사실을 알린다(환불되는 것처럼 읽히지 않게).
    if @refund_blocked
      pass = @refund_target_pass
      return "이 주문은 이미 사용한 수금 패스가 있어 환불할 수 없습니다(잔여 #{pass.remaining_uses}건). " \
             "PG 취소 요청은 보내지 않습니다."
    end

    "환불을 실행할까요? #{format_won(order.amount)}이 포트원으로 전액 즉시 환불되고 " \
    "#{effect_summary}. #{Orders::RefundService::REFUND_SETTLEMENT_NOTICE} 이 작업은 되돌릴 수 없습니다."
  end

  def format_order_metadata(metadata)
    return nil if metadata.blank?

    metadata.is_a?(Hash) || metadata.is_a?(Array) ? JSON.pretty_generate(metadata) : metadata.inspect
  end

  def refund_params
    params.expect(order: [ :refund_reason ])
  end

  # 목록 필터 — status(paid/failed/cancelled)·환불 여부(refunded/not_refunded). 화이트리스트 방식.
  def filtered_orders
    scope = Order.all
    scope = scope.send(params[:status]) if %w[paid failed cancelled].include?(params[:status])
    scope = scope.send(params[:refund]) if %w[refunded not_refunded].include?(params[:refund])
    scope
  end
end
