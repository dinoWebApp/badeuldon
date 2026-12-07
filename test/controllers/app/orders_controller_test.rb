require "test_helper"
require_relative "../../test_helpers/portone_stubbing"
require_relative "../../test_helpers/fake_portone_client"

# 수금 패스 주문(F-PLAN — PLAN-4/5) HTTP 테스트 — create(대기 주문 멱등 생성)·callback
# (포트원 위젯 결과 paymentId·paymentToken 수신 후 승인 확정). 승인 경로는
# PortOne::ClientService.new를 FakePortOneClient로 스텁한다(실호출 금지). 소유권 격리와
# 오류 흡수를 검증한다.
# 시나리오 기준: _workspace/03_implementation.md §1·§3 (수금 패스 구매 플로우).
class App::OrdersControllerTest < ActionDispatch::IntegrationTest
  include PortOneStubbing

  test "비인증 주문 생성은 302로 로그인 화면에 리다이렉트된다 (AUTH-1)" do
    post app_orders_path

    assert_response :redirect
    assert_redirected_to new_session_path
  end

  test "패스 구매는 4,000원 대기 주문을 만들고 체크아웃으로 전환한다 (PLAN-4 정가)" do
    sign_in_as users(:gamma)

    assert_difference -> { users(:gamma).orders.count }, 1 do
      post app_orders_path
    end

    assert_response :redirect
    order = users(:gamma).orders.sole
    assert_redirected_to app_billing_path(checkout: order.pg_order_id)
    assert_predicate order, :pending?
    assert_predicate order, :collection_pass?
    assert_equal 4_000, order.amount                    # 서버 정가 — 클라이언트 값 미사용
  end

  test "대기 주문이 있으면 재사용한다 — 버튼 연타에도 주문이 누적되지 않는다 (멱등)" do
    sign_in_as users(:gamma)
    post app_orders_path
    first_uuid = users(:gamma).orders.sole.pg_order_id

    assert_no_difference -> { users(:gamma).orders.count } do
      post app_orders_path
    end

    assert_equal first_uuid, users(:gamma).orders.sole.pg_order_id
  end

  # ── §7 83 — 다른 품목(내용증명·세금계산서) 대기 주문은 수금 패스 주문으로 재사용되지 않는다 ──
  # 운영 실측 결함: 내용증명 대기 주문(5,000원)이 수금 패스 결제창(4,000원)으로 열렸다.
  # `Order.pass_orders`(product collection_pass + item_type pass) 스코프로 조회를 좁힌 회귀 테스트.

  test "내용증명 대기 주문이 있어도 수금 패스 구매는 새 주문(4,000원)을 만든다 (§7 83)" do
    user = users(:gamma)
    sign_in_as user
    legal_pending = user.orders.create!(product: :collection_pass, item_type: :legal_doc,
                                        amount: Order::LEGAL_DOC_PRICE,
                                        pg_order_id: "order-legal-pending-1")

    assert_difference -> { user.orders.count }, 1 do
      post app_orders_path
    end

    new_order = user.orders.pending.pass_orders.sole
    assert_predicate new_order, :pass?                        # 품목 pass
    assert_equal 4_000, new_order.amount                      # 수금 패스 정가 — 5,000 아님
    assert_not_equal legal_pending.pg_order_id, new_order.pg_order_id
    assert_redirected_to app_billing_path(checkout: new_order.pg_order_id)
    # 내용증명 대기 주문은 그대로 대기 중(상태·금액 불변)
    assert_predicate legal_pending.reload, :pending?
    assert_equal Order::LEGAL_DOC_PRICE, legal_pending.amount
  end

  test "세금계산서 대기 주문이 있어도 수금 패스 구매는 새 주문(4,000원)을 만든다 (§7 83)" do
    user = users(:gamma)
    sign_in_as user
    tax_pending = user.orders.create!(product: :collection_pass, item_type: :tax_invoice,
                                      amount: 300,
                                      pg_order_id: "order-tax-pending-1")

    assert_difference -> { user.orders.count }, 1 do
      post app_orders_path
    end

    new_order = user.orders.pending.pass_orders.sole
    assert_predicate new_order, :pass?
    assert_equal 4_000, new_order.amount                      # 300원 세금계산서 금액 아님
    assert_redirected_to app_billing_path(checkout: new_order.pg_order_id)
    assert_predicate tax_pending.reload, :pending?
    assert_equal 300, tax_pending.amount
  end

  test "수금 패스 대기 주문은 계속 재사용된다 — 멱등 유지 (§7 83)" do
    user = users(:gamma)
    sign_in_as user
    pass_pending = user.orders.create!(product: :collection_pass,
                                       amount: Order.amount_for(:collection_pass),
                                       pg_order_id: "order-pass-pending-1")

    assert_no_difference -> { user.orders.count } do
      post app_orders_path
    end

    assert_redirected_to app_billing_path(checkout: pass_pending.pg_order_id)
    assert_equal "order-pass-pending-1", user.orders.pending.pass_orders.sole.pg_order_id
  end

  test "결제 완료된 내용증명 주문만 있는 회원의 패스 구매는 영향 없이 새 주문을 만든다 (§7 83 방어)" do
    user = users(:gamma)
    sign_in_as user
    user.orders.create!(product: :collection_pass, item_type: :legal_doc,
                        amount: Order::LEGAL_DOC_PRICE, status: :paid,
                        pg_order_id: "order-legal-paid-1")

    assert_difference -> { user.orders.count }, 1 do
      post app_orders_path
    end

    new_order = user.orders.pending.pass_orders.sole
    assert_equal 4_000, new_order.amount
    assert_redirected_to app_billing_path(checkout: new_order.pg_order_id)
  end

  test "F-1: 해결되지 않은 검증 실패 주문이 있는 회원의 패스 구매는 주문 없이 요금제로 되돌려진다" do
    user = users(:gamma)
    sign_in_as user
    blocked_order = user.orders.create!(product: :collection_pass, amount: 4_000,
                                        pg_order_id: "order-pass-verify-failed")
    blocked_order.mark_verification_failed!(reason: "amount_mismatch", detail: "paid=100 expected=4000")

    assert_no_difference -> { user.orders.count } do
      post app_orders_path
    end

    assert_response :redirect
    assert_redirected_to app_billing_path
    assert_equal Order::VERIFICATION_FAILED_REORDER_NOTICE, flash[:alert]
  end

  test "F-1 해제: 검증 실패 주문을 cancelled로 바꾸면(운영 해제 조건) 패스를 다시 구매할 수 있다" do
    user = users(:gamma)
    sign_in_as user
    blocked_order = user.orders.create!(product: :collection_pass, amount: 4_000,
                                        pg_order_id: "order-pass-verify-released")
    blocked_order.mark_verification_failed!(reason: "amount_mismatch", detail: "paid=100 expected=4000")
    blocked_order.update!(status: :cancelled)  # 운영자 콘솔 절차 — failed 해제 뒤 재구매 허용

    assert_difference -> { user.orders.count }, 1 do
      post app_orders_path
    end

    assert_response :redirect
    assert_predicate user.orders.pending.collection_pass.sole, :collection_pass?
  end

  test "포트원 승인 콜백(paymentToken)은 303으로 안내되고 주문 paid·패스 10건을 확정한다 (PLAN-4)" do
    order = users(:gamma).orders.create!(product: :collection_pass, amount: 4_000,
                                         pg_order_id: "order-callback-1")
    # 승인 응답은 실제 스펙대로 pgTxId·paidAt만(대역 기본값) — 확정은 승인 뒤 재조회한 결제 건으로
    fake = FakePortOneClient.new(
      get_payment: FakePortOneClient.paid_payment(id: "order-callback-1", amount: 4_000)
    )
    sign_in_as users(:gamma)

    with_portone_client(fake) do
      get callback_app_orders_path,
          params: { paymentId: order.pg_order_id, paymentToken: "tok_cb_1" }
    end

    assert_response :redirect
    assert_redirected_to app_billing_path
    assert_equal "수금 패스(10건)가 발급되었습니다.", flash[:notice]
    order.reload
    assert_predicate order, :paid?
    assert_equal "order-callback-1", order.pg_payment_id     # paymentId = 주문번호 스냅샷
    assert_equal 1, fake.calls[:get_payment].size            # 승인 성공 뒤 재조회 1회
    pass = users(:gamma).payment_passes.sole
    assert_equal 10, pass.remaining_uses
    assert_not_nil pass.expires_at
  end

  test "paymentToken 없는 콜백(즉시 승인 채널)은 결제 조회로 승인을 확정한다" do
    order = users(:gamma).orders.create!(product: :collection_pass, amount: 4_000,
                                         pg_order_id: "order-callback-instant-1")
    fake = FakePortOneClient.new(
      get_payment: FakePortOneClient.paid_payment(id: "order-callback-instant-1", amount: 4_000)
    )
    sign_in_as users(:gamma)

    with_portone_client(fake) do
      get callback_app_orders_path, params: { paymentId: order.pg_order_id }
    end

    assert_response :redirect
    assert_redirected_to app_billing_path
    assert_equal "수금 패스(10건)가 발급되었습니다.", flash[:notice]
    assert_predicate order.reload, :paid?
    assert_equal 1, users(:gamma).payment_passes.count
    assert_empty fake.calls[:confirm_payment]           # 승인 API 없이 조회 한 번으로 확정
    assert_equal [ { payment_id: "order-callback-instant-1", store_id: nil } ],
                 fake.calls[:get_payment]
  end

  test "승인 실패 콜백은 303 알림으로 흡수되고 주문은 failed로 남는다" do
    order = users(:gamma).orders.create!(product: :collection_pass, amount: 4_000,
                                         pg_order_id: "order-callback-2")
    fake = FakePortOneClient.new(raise_on: { confirm_payment:
                            PortOne::ApiError.new(status: 404, code: "PAYMENT_NOT_FOUND",
                                                  message: "존재하지 않는 결제입니다") })
    sign_in_as users(:gamma)

    with_portone_client(fake) do
      get callback_app_orders_path,
          params: { paymentId: order.pg_order_id, paymentToken: "tok_cb_bad" }
    end

    assert_response :redirect
    assert_redirected_to app_billing_path
    assert_match(/결제 승인에 실패했습니다/, flash[:alert])
    assert_predicate order.reload, :failed?
    assert_empty users(:gamma).payment_passes
  end

  test "code가 PAY_PROCESS_CANCELED인 콜백(사용자 취소)은 취소 안내 notice로 흡수되고 주문이 유지된다" do
    order = users(:gamma).orders.create!(product: :collection_pass, amount: 4_000,
                                         pg_order_id: "order-callback-3")
    sign_in_as users(:gamma)

    get callback_app_orders_path,
        params: { paymentId: order.pg_order_id, code: "PAY_PROCESS_CANCELED",
                  message: "사용자가 결제를 취소했습니다" }

    assert_response :redirect
    assert_redirected_to app_billing_path
    assert_equal "결제를 취소했습니다. 원할 때 다시 진행할 수 있습니다.", flash[:notice]
    assert_nil flash[:alert]
    assert_predicate order.reload, :pending?            # 대기 유지 — 재시도 가능
    assert_empty users(:gamma).payment_passes
  end

  test "FAILURE_TYPE_PG의 사용자 취소 메시지도 취소 분기로 안내한다" do
    order = users(:gamma).orders.create!(product: :collection_pass, item_type: :legal_doc,
                                         amount: Order::LEGAL_DOC_PRICE,
                                         pg_order_id: "order-callback-cancel-pg")
    sign_in_as users(:gamma)

    get callback_app_orders_path,
        params: { paymentId: order.pg_order_id, code: "FAILURE_TYPE_PG",
                  message: "사용자가 결제를 취소하였습니다" }

    assert_response :redirect
    assert_redirected_to "#{app_legal_document_path(order)}?payment_cancelled=1"
    assert_equal "결제를 취소했습니다. 원할 때 다시 진행할 수 있습니다.", flash[:notice]
    assert_predicate order.reload, :pending?
  end

  test "취소가 아닌 PG 오류 콜백은 실패 분기(alert·payment_failed=1)로 안내한다" do
    order = users(:gamma).orders.create!(product: :collection_pass, item_type: :legal_doc,
                                         amount: Order::LEGAL_DOC_PRICE,
                                         pg_order_id: "order-callback-fail-pg")
    sign_in_as users(:gamma)

    get callback_app_orders_path,
        params: { paymentId: order.pg_order_id, code: "FAILURE_TYPE_PG",
                  message: "카드 한도 초과" }

    assert_response :redirect
    assert_redirected_to "#{app_legal_document_path(order)}?payment_failed=1"
    assert_equal "카드 한도 초과", flash[:alert]
    assert_predicate order.reload, :pending?
  end

  test "타인 주문의 콜백은 404로 거부된다 (소유권 격리)" do
    sign_in_as users(:gamma)

    get callback_app_orders_path,
        params: { paymentId: orders(:delta_pass_order).pg_order_id, paymentToken: "tok_steal_1" }

    assert_response :not_found
  end

  # ── §7 85 — 웹훅이 콜백보다 먼저 확정한 주문의 콜백은 오류가 아니라 멱등한 성공으로 합류한다 ──
  # 운영 실측(2026-12-07): 웹훅 13:10:56.22 확정 → 콜백 13:10:56.59로 모든 실결제에서
  # "이미 처리된 결제입니다" 오류 안내가 노출됐다. 이미 paid인 주문의 콜백은 응답 코드와 무관하게
  # 품목별 완료 안내로 리다이렉트해야 하고, 확정 경로(PurchaseService·포트원 API)에 들어가면 안 된다.

  test "웹훅이 먼저 확정한 수금 패스 주문의 콜백(code 없음)은 완료 안내로 합류하고 확정 경로에 들어가지 않는다 (§7 85)" do
    user = users(:gamma)
    order = user.orders.create!(product: :collection_pass, amount: 4_000,
                                pg_order_id: "order-paid-cb-pass")
    order.update!(status: :paid, paid_at: Time.current)
    before_uses = user.payment_passes.sum(:remaining_uses)
    fake = FakePortOneClient.new(
      get_payment: FakePortOneClient.paid_payment(id: "order-paid-cb-pass", amount: 4_000)
    )
    sign_in_as user

    with_portone_client(fake) do
      get callback_app_orders_path, params: { paymentId: order.pg_order_id }
    end

    assert_response :redirect
    assert_redirected_to app_billing_path
    assert_equal "수금 패스(10건)가 발급되었습니다.", flash[:notice]
    assert_nil flash[:alert]
    assert_empty fake.calls[:get_payment]               # 확정 경로 진입 없음 — 포트원 조회 0회
    assert_empty fake.calls[:confirm_payment]
    assert_predicate order.reload, :paid?
    assert_equal before_uses, user.payment_passes.sum(:remaining_uses)  # 이중 발급 없음
  end

  test "웹훅이 먼저 확정한 내용증명 주문의 콜백은 주문 상세로 완료 안내를 내보낸다 (§7 85)" do
    user = users(:gamma)
    order = user.orders.create!(product: :collection_pass, item_type: :legal_doc,
                                amount: Order::LEGAL_DOC_PRICE,
                                pg_order_id: "order-paid-cb-legal")
    order.update!(status: :paid, paid_at: Time.current)
    fake = FakePortOneClient.new(
      get_payment: FakePortOneClient.paid_payment(id: "order-paid-cb-legal", amount: Order::LEGAL_DOC_PRICE)
    )
    sign_in_as user

    with_portone_client(fake) do
      get callback_app_orders_path, params: { paymentId: order.pg_order_id }
    end

    assert_response :redirect
    assert_redirected_to app_legal_document_path(order)
    assert_equal "결제가 완료되었습니다. 내용증명 양식을 내려받을 수 있습니다.", flash[:notice]
    assert_nil flash[:alert]
    assert_empty fake.calls[:get_payment]
    assert_predicate order.reload, :paid?
  end

  test "웹훅이 먼저 확정한 세금계산서 주문의 콜백은 발행 주문 show로 완료 안내를 내보낸다 (§7 85)" do
    user = users(:gamma)
    order = user.orders.create!(product: :collection_pass, item_type: :tax_invoice,
                                amount: 300, pg_order_id: "order-paid-cb-tax")
    order.update!(status: :paid, paid_at: Time.current)
    fake = FakePortOneClient.new(
      get_payment: FakePortOneClient.paid_payment(id: "order-paid-cb-tax", amount: 300)
    )
    sign_in_as user

    with_portone_client(fake) do
      get callback_app_orders_path, params: { paymentId: order.pg_order_id }
    end

    assert_response :redirect
    assert_redirected_to app_tax_invoice_path(order)
    assert_equal "전자세금계산서 발행 결제가 완료되었습니다. 발행 상태를 확인해 주세요.", flash[:notice]
    assert_nil flash[:alert]
    assert_empty fake.calls[:get_payment]
    assert_predicate order.reload, :paid?
  end

  test "이미 결제 완료된 주문에 취소 코드가 섞여 온 콜백도 완료 안내로 합류한다 (§7 85)" do
    user = users(:gamma)
    order = user.orders.create!(product: :collection_pass, amount: 4_000,
                                pg_order_id: "order-paid-cb-cancel-code")
    order.update!(status: :paid, paid_at: Time.current)
    fake = FakePortOneClient.new(
      get_payment: FakePortOneClient.paid_payment(id: "order-paid-cb-cancel-code", amount: 4_000)
    )
    sign_in_as user

    with_portone_client(fake) do
      get callback_app_orders_path,
          params: { paymentId: order.pg_order_id, code: "PAY_PROCESS_CANCELED",
                    message: "사용자가 결제를 취소했습니다" }
    end

    assert_response :redirect
    assert_redirected_to app_billing_path
    assert_equal "수금 패스(10건)가 발급되었습니다.", flash[:notice]
    assert_nil flash[:alert]
    assert_empty fake.calls[:get_payment]
    assert_predicate order.reload, :paid?
  end

  test "콜백 진입 뒤 PurchaseService 실행 전에 웹훅이 확정하는 경합도 완료 안내로 합류한다 (§7 85)" do
    user = users(:gamma)
    order = user.orders.create!(product: :collection_pass, amount: 4_000,
                                pg_order_id: "order-race-cb-pass")
    sign_in_as user

    original = Orders::PurchaseService.instance_method(:call)
    Orders::PurchaseService.define_method(:call) do
      order.update!(status: :paid, paid_at: Time.current)   # 웹훅이 먼저 확정하는 경합 재현
      raise Orders::PurchaseService::PurchaseError, "이미 처리된 결제입니다"
    end
    begin
      get callback_app_orders_path, params: { paymentId: order.pg_order_id }
    ensure
      Orders::PurchaseService.remove_method(:call)
      Orders::PurchaseService.define_method(:call, original)
    end

    assert_response :redirect
    assert_redirected_to app_billing_path
    assert_equal "수금 패스(10건)가 발급되었습니다.", flash[:notice]
    assert_nil flash[:alert]
    assert_predicate order.reload, :paid?
  end
end
