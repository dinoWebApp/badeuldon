# 수금 패스 주문(F-PLAN — PLAN-4/5) — create: 단건 결제 대기 주문 생성 후 위젯 체크아웃으로
# 전환, callback: 포트원 위젯 결과(paymentId·paymentToken)를 받아 Orders::PurchaseService로
# 승인 확정. 결제 금액·주문 id는 서버가 생성한 값을 기준으로 한다(콜백 파라미터 금액은 신뢰
# 하지 않음).
class App::OrdersController < App::BaseController
  # PLAN-4 — 수금 패스 10건 4,000원 단건 결제. 해결되지 않은 검증 실패 주문이 있는 회원의
  # 재구매는 막는다(F-1 — 마감 리뷰 2026-11-25: 상세 화면 밖의 결제창 진입 차단 — 잘못 걸러진
  # 정상 결제라면 이중 결제). 수금 패스 대기 주문이 이미 있으면 재사용해 버튼 연타에도 주문이
  # 누적되지 않는다(멱등). 내용증명·세금계산서 대기 주문은 품목이 다르므로 재사용하지 않는다
  # (§7 83 — `Order.pass_orders`).
  def create
    blocked_order = Order.verification_failed_for(Current.user, item_type: :pass)
    return redirect_pass_verification_failed if blocked_order

    @order = Current.user.orders.pending.pass_orders.first ||
             Current.user.orders.create!(product: :collection_pass,
                                         amount: Order.amount_for(:collection_pass),
                                         pg_order_id: SecureRandom.uuid)
    redirect_to app_billing_path(checkout: @order.pg_order_id), status: :see_other
  end

  # 포트one 위젯 결과 수신 — 실패(code 존재)는 안내로 흡수하고, 성공만 승인 확정을 시도한다.
  # 성공 응답의 paymentToken은 수동 승인 채널에서만 온다(즉시 승인 채널은 조회로 확정).
  def callback
    # §7 85 — 포트원은 결제 즉시 웹훅을 보내므로 웹훅이 이 콜백보다 먼저 주문을 확정하는 일이 흔하다
    # (2026-12-07 실측 — 웹훅 13:10:56.22 확정, 콜백 13:10:56.59). 이미 결제 완료(paid)인 주문의 콜백은
    # 응답 코드와 무관하게 정상 완료 안내로 합류한다(멱등 — paid는 검증을 거친 확정 상태다).
    return redirect_paid_order if current_user_order.paid?

    if payment_cancelled?
      redirect_to post_payment_redirect_path(order: current_user_order, cancelled: true),
                  status: :see_other,
                  notice: "결제를 취소했습니다. 원할 때 다시 진행할 수 있습니다."
    elsif payment_failed?
      redirect_to post_payment_redirect_path(order: current_user_order, failed: true),
                  status: :see_other,
                  alert: params[:message].presence || "결제가 승인되지 않았습니다. 다시 시도해 주세요."
    else
      order = Orders::PurchaseService.new(order: current_user_order, payment_token: payment_token).call
      redirect_to post_payment_redirect_path(order: order), status: :see_other, notice: payment_notice(order)
    end
  rescue Orders::PurchaseService::PurchaseError => e
    # 입구 검사 뒤에 웹훅이 확정한 경합 — 같은 완료 안내로 합류한다.
    return redirect_paid_order if current_user_order.paid?

    redirect_to post_payment_redirect_path(order: current_user_order, failed: true),
                status: :see_other, alert: e.message
  end

  private

  # F-1 — 해결되지 않은 검증 실패 주문이 있는 회원의 수금 패스 재구매 차단. 요금제 화면으로
  # 되돌려 안내한다. 해제 조건(운영): 주문 상태를 runner로 cancelled 등으로 바꾸면 다시
  # 구매할 수 있다(Order.verification_failed_for 주석 참조).
  def redirect_pass_verification_failed
    redirect_to app_billing_path, status: :see_other,
                alert: Order::VERIFICATION_FAILED_REORDER_NOTICE
  end

  # LEGAL-2 — 주문 품목별 결과 착지점. 수금 패스·구독 주문은 기존대로 요금제 화면,
  # 내용증명 주문은 해당 주문 상세(결제 상태·다운로드 버튼), 세금계산서 주문은 발행 주문 상세
  # (결제 상태·발행 상태 — TAX-2)로 돌려보낸다(Phase 6 C-1).
  def post_payment_redirect_path(order:, failed: false, cancelled: false)
    if order.legal_doc?
      path = app_legal_document_path(order)
      if cancelled
        "#{path}?payment_cancelled=1"
      elsif failed
        "#{path}?payment_failed=1"
      else
        path
      end
    elsif order.tax_invoice?
      app_tax_invoice_path(order)
    else
      app_billing_path
    end
  end

  # 품목별 완료 안내 문구(Phase 6 C-1 — tax_invoice 주문이 패스 문구로 떨어지지 않게 분기).
  def payment_notice(order)
    if order.legal_doc?
      "결제가 완료되었습니다. 내용증명 양식을 내려받을 수 있습니다."
    elsif order.tax_invoice?
      "전자세금계산서 발행 결제가 완료되었습니다. 발행 상태를 확인해 주세요."
    else
      "수금 패스(#{PaymentPass::TOTAL_USES}건)가 발급되었습니다."
    end
  end

  # §7 85 — 이미 결제 완료된 주문의 콜백 착지(품목별 완료 안내·착지 화면은 정상 경로와 같다).
  def redirect_paid_order
    order = current_user_order
    redirect_to post_payment_redirect_path(order: order), status: :see_other, notice: payment_notice(order)
  end

  # 소유권 격리 — 본인 주문만 승인 대상이 된다(타인 paymentId 위조 콜백 차단).
  def current_user_order
    Current.user.orders.find_by!(pg_order_id: params[:paymentId])
  end

  def payment_cancelled?
    return true if params[:code] == "PAY_PROCESS_CANCELED"
    return true if params[:code] == "FAILURE_TYPE_PG" && params[:message].to_s.include?("취소")

    false
  end

  def payment_failed?
    params[:code].present?
  end

  def payment_token
    params[:paymentToken].presence
  end
end
