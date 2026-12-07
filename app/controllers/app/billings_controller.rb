# 요금제 페이지(F-PLAN 표면 ②) — 현재 플랜·체험/주기 상태·보유 수금 패스 표시와
# Plus 체험 시작·카드 등록·해지·수금 패스 구매로의 분기 축. 표시에 필요한 @변수를
# 모두 적재하며 구독 행이 없는 기존 사용자도 즉석에서 Free 행을 만들어 일관되게 보여준다.
# JSON 응답은 PC QR 카드 등록 폴링(PLAN-5·Q40)의 완료 감지에 사용한다.
class App::BillingsController < App::BaseController
  def show
    @subscription = Current.user.subscription || Current.user.create_subscription!(plan: :free)
    respond_to do |format|
      format.json { render json: { card_registered: @subscription.pg_billing_key.present? } }
      format.html { load_billing_view_context }
    end
  end

  private

  def load_billing_view_context
    @usable_passes = Current.user.payment_passes.usable.order(expires_at: :asc)
    # ADMIN-4 쿠폰(Q12) — "Plus 첫 결제" 여부(성공한 Plus 결제 존재)를 뷰에 넘긴다(쿼리 호출 뷰 금지).
    @has_paid_plus_order = Current.user.orders.paid.plus_monthly.exists?
    # 수금 패스 결제 대기 주문(구매 버튼 → 위젯 체크아웃 전환) — 위변조 방지로 본인 pending만.
    # 품목이 다른 대기 주문(내용증명·세금계산서)은 결제창으로 열리지 않는다(§7 83)
    @checkout_order = Current.user.orders.pending.pass_orders
                                .find_by(pg_order_id: params[:checkout]) if params[:checkout].present?
    @portone_store_id = Rails.application.credentials.dig(:portone, :store_id)
    # 채널 키는 환경 선택기로만 고른다(PLAN-5 — 운영 라이브 키·그 외 테스트 키).
    @portone_channel_key_normal = PortOne::ChannelKey.normal
    @portone_channel_key_billing = PortOne::ChannelKey.billing
    # B1(KG이니시스 필수 파라미터) — 위젯 customer 정보·빌링키 발급 건 ID. 표시명은 프로필
    # 완료 가드로(AUTH-1.3), 이메일은 가입 가드로(AUTH-1.4) 항상 존재하고 연락처는 선택
    # 입력이라 빈 값은 위젯 JS가 파라미터에서 뺀다. issueId는 발급 건 고유 번호(ASCII UUID).
    @portone_customer_name = Current.user.display_name
    @portone_customer_phone = Current.user.phone
    @portone_customer_email = Current.user.email
    @portone_billing_issue_id = SecureRandom.uuid
  end
end
