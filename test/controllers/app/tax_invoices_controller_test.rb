require "test_helper"
require_relative "../../test_helpers/baro_bill_stubbing"
require_relative "../../test_helpers/portone_stubbing"
require_relative "../../test_helpers/fake_baro_bill_client"

# 전자세금계산서 발행 컨트롤러(/app/tax_invoices — TAX-1/2·Q21·C-1·C-2) HTTP 통합 테스트.
# AUTH-1 비인증 가드·발행 가드 사슬 안내·C-2 이중 결제 차단·취소 경계·소유권 격리·
# SURF-3 noindex·청구 상세 패널 4분기를 검증한다. 바로빌 SOAP는 스텁(실호출 금지).
# TAX-4 — 이 파일은 스위치 켜짐을 전제로 한다(test_helper 기본 켬 — 꺼짐 케이스는
# tax_invoice_gate_test.rb가 with_tax_invoice_feature(false)로 격리해 검증한다).
class App::TaxInvoicesControllerTest < ActionDispatch::IntegrationTest
  include BaroBillStubbing
  include PortOneStubbing

  setup do
    @user = users(:delta)
    @invoice = invoices(:delta_paid)                       # paid 청구 — 발행 대상
    complete_client_tax_info!(@invoice.client)             # 발행 가능한 거래처 전제(TAX-1 ⑪)
    travel_to(Time.zone.parse("2026-10-12 09:00"))
  end

  teardown do
    travel_back
  end

  def make_ready!
    @user.update!(corp_num: "1234567890", corp_name: "델타디자인", ceo_name: "김델타",
                  corp_addr: "서울시 강남구", contact_name: "김델타",
                  barobill_id: "bd#{format('%018d', @user.id)}", barobill_cert_registered: true)
  end

  def create_tax_order(status: :pending)
    @user.orders.create!(product: :collection_pass, item_type: :tax_invoice,
                         amount: TaxInvoice::ISSUE_FEE, pg_order_id: SecureRandom.uuid,
                         status: status, metadata: { invoice_id: @invoice.id })
  end

  # ── AUTH-1 · SURF-3 ──
  test "비인증 접근은 로그인 화면으로 302 리다이렉트된다 (AUTH-1)" do
    get new_app_tax_invoice_path(invoice_id: @invoice.id)

    assert_response :redirect
    assert_redirected_to new_session_path
  end

  test "설정·발행 화면은 noindex 메타를 출력한다 (SURF-3)" do
    sign_in_as @user

    get app_tax_invoice_setting_path
    assert_response :ok
    assert_match(/noindex/, response.body)
    assert_select "title", "전자세금계산서 발행 설정 — 받을돈"    # 런칭 테스트 §7 13 — 페이지 제목

    make_ready!
    with_baro_bill_client(FakeBaroBillClient.new) do
      get new_app_tax_invoice_path(invoice_id: @invoice.id)
    end
    assert_response :ok
    assert_match(/noindex/, response.body)
    assert_select "title", "전자세금계산서 발행 — 받을돈"
  end

  test "발행 주문 상세 화면은 페이지 제목을 가진다 (런칭 테스트 §7 13)" do
    sign_in_as @user
    make_ready!
    order = create_tax_order

    with_baro_bill_client(FakeBaroBillClient.new) do
      get app_tax_invoice_path(order)
    end

    assert_response :ok
    assert_select "title", "전자세금계산서 발행 — 받을돈"
  end

  # ── new(미리보기) ──
  test "미리보기는 paid 청구 한정이다 — 미수 청구는 목록으로 되돌린다 (TAX-1 가드)" do
    sign_in_as @user
    make_ready!

    get new_app_tax_invoice_path(invoice_id: invoices(:delta_issued).id)

    assert_redirected_to app_invoices_path
    assert_match(/수금이 마감된 청구서만/, flash[:alert])
  end

  test "미리보기는 타인의 청구로 접근할 수 없다 (소유권 격리)" do
    sign_in_as users(:gamma)
    make_ready!

    get new_app_tax_invoice_path(invoice_id: @invoice.id)

    assert_redirected_to app_invoices_path                    # find_by 미일치 — unpaid 경로로 흡수
  end

  # ── create(주문 생성 — 가드 사슬) ──
  test "발행 가능 상태면 300원 주문을 만들고 체크아웃으로 전환한다 (Q21)" do
    sign_in_as @user
    make_ready!

    assert_difference -> { @user.orders.tax_invoices.count }, 1 do
      with_baro_bill_client(FakeBaroBillClient.new) do
        post app_tax_invoices_path, params: { invoice_id: @invoice.id }
      end
    end

    assert_response :redirect
    order = @user.orders.tax_invoices.sole
    assert_redirected_to app_tax_invoice_path(order)
    assert_equal TaxInvoice::ISSUE_FEE, order.amount
    assert_equal @invoice.id, order.metadata["invoice_id"]
  end

  test "가드: 설정 미완료는 발행 설정 안내로 차단되고 주문을 만들지 않는다" do
    sign_in_as @user                                          # delta — 설정 미완료

    assert_no_difference -> { @user.orders.count } do
      post app_tax_invoices_path, params: { invoice_id: @invoice.id }
    end

    # TAX-3 ②(리뷰 C-1) — 가드에 막히면 발행 화면(결제 버튼이 남은 막다른 길)이 아니라
    # 청구서 상세로 되돌린다 — 패널이 같은 사유를 안내한다.
    assert_redirected_to app_invoice_path(@invoice)
    assert_match(/발행 설정을 먼저 완료/, flash[:alert])
  end

  test "가드: 거래처 사업자번호 없음(개인)은 안내로 차단된다" do
    sign_in_as @user
    make_ready!
    clients(:delta_main).update!(business_number: nil)
    @invoice.client.reload

    post app_tax_invoices_path, params: { invoice_id: @invoice.id }

    assert_match(/개인 거래처는 비대상/, flash[:alert])
    assert_empty @user.orders.tax_invoices
  end

  # TAX-1 ⑪(Q55) — 거래처(공급받는자) 대표자명·주소 미입력은 결제 전 차단 핵심 지점이다.
  test "TAX-1 ⑪: 거래처 대표자명·주소 미입력이면 new·create는 청구 상세로 되돌리고 주문을 만들지 않는다" do
    sign_in_as @user
    make_ready!

    with_client_tax_info_incomplete(@invoice.client) do
      get new_app_tax_invoice_path(invoice_id: @invoice.id)
      assert_redirected_to app_invoice_path(@invoice)
      assert_equal TaxInvoice::CLIENT_INFO_INCOMPLETE_NOTICE, flash[:alert]

      assert_no_difference -> { @user.orders.tax_invoices.count } do
        post app_tax_invoices_path, params: { invoice_id: @invoice.id }
      end
      assert_redirected_to app_invoice_path(@invoice)
      assert_equal TaxInvoice::CLIENT_INFO_INCOMPLETE_NOTICE, flash[:alert]
    end
  end

  test "가드: 이미 발행 요청된 청구는 안내로 차단된다 (1건 1발행 — TAX-1)" do
    sign_in_as @user
    make_ready!
    TaxInvoice.create!(invoice: @invoice, user: @user, mgt_num: "TI-DUP-1",
                       supply_total: 100_000, tax_total: 10_000, grand_total: 110_000)

    assert_no_difference -> { @user.orders.count } do
      with_baro_bill_client(FakeBaroBillClient.new) do
        post app_tax_invoices_path, params: { invoice_id: @invoice.id }
      end
    end

    assert_match(/이미 발행 요청된 청구서입니다/, flash[:alert])
  end

  # C-2 — paid 주문 존재(발행 기록 미생성 — SOAP 실패 후 상태)에서 재결제 create 차단.
  test "C-2: paid tax_invoice 주문이 있으면 새 주문을 만들지 않고 기존 주문으로 안내한다" do
    sign_in_as @user
    make_ready!
    paid_order = create_tax_order(status: :paid)
    @user.orders.update_all(status: :paid)

    assert_no_difference -> { @user.orders.count } do
      with_baro_bill_client(FakeBaroBillClient.new) do
        post app_tax_invoices_path, params: { invoice_id: @invoice.id }
      end
    end

    assert_redirected_to app_tax_invoice_path(paid_order)
    assert_match(/이미 결제가 완료되었습니다/, flash[:notice])
    assert_predicate paid_order.reload, :paid?
  end

  # ── show(체크아웃·TAX-2 상태) ──
  test "발행 주문 상세는 본인만 볼 수 있다 — 타인 주문은 404다 (소유권 격리)" do
    sign_in_as users(:gamma)
    order = create_tax_order

    get app_tax_invoice_path(order)

    assert_response :not_found
  end

  test "발행 주문 상세는 결제 실패 안내와 발행 상태를 보여준다 (TAX-2)" do
    sign_in_as @user
    make_ready!
    order = create_tax_order

    with_baro_bill_client(FakeBaroBillClient.new) do
      get app_tax_invoice_path(order, params: { payment_failed: "1" })
    end

    assert_response :ok
    assert_match(/결제가 승인되지 않았습니다/, response.body)
  end

  # ── cancel(발급 취소 — PATCH member) ──
  test "pending 발행의 취소 성공 — canceled 전이 후 청구로 돌아간다 (TAX-1)" do
    sign_in_as @user
    make_ready!
    order = create_tax_order(status: :paid)
    tax_invoice = TaxInvoice.create!(invoice: @invoice, user: @user, mgt_num: "TI-C1",
                                     order_id: order.id, supply_total: 100_000,
                                     tax_total: 10_000, grand_total: 110_000)

    with_baro_bill_client(FakeBaroBillClient.new) do
      patch cancel_app_tax_invoice_path(order)
    end

    assert_redirected_to app_invoice_path(@invoice)
    assert_match(/발급이 취소되었습니다/, flash[:notice])
    assert_predicate tax_invoice.reload, :canceled?
  end

  test "이미 취소된 발행의 재취소는 안내로 차단된다" do
    sign_in_as @user
    order = create_tax_order(status: :paid)
    tax_invoice = TaxInvoice.create!(invoice: @invoice, user: @user, mgt_num: "TI-C2",
                                     order_id: order.id, status: :canceled,
                                     supply_total: 100_000, tax_total: 10_000, grand_total: 110_000)

    with_baro_bill_client(FakeBaroBillClient.new) do
      patch cancel_app_tax_invoice_path(order)
    end

    assert_redirected_to app_tax_invoice_path(order)
    assert_match(/이미 취소된 발행입니다/, flash[:alert])
    assert_predicate tax_invoice.reload, :canceled?
  end

  test "타인의 발행 주문 cancel은 404다 (소유권 격리)" do
    sign_in_as users(:gamma)
    order = create_tax_order(status: :paid)

    patch cancel_app_tax_invoice_path(order)

    assert_response :not_found
  end

  # ── 청구 상세 패널(_tax_invoice_panel — 4분기) ──
  test "패널: 설정 미완료는 설정 안내 분기다" do
    sign_in_as @user                                          # delta — 설정 미완료

    get app_invoice_path(@invoice)

    assert_response :ok
    assert_match(/발행 설정 필요/, response.body)
    assert_match(/발행 설정하기/, response.body)
  end

  test "패널: 발행 가능(ready)이면 발행 버튼과 300원 고지를 보여준다 (Q21)" do
    sign_in_as @user
    make_ready!

    get app_invoice_path(@invoice)

    assert_response :ok
    assert_match(/전자세금계산서 발행/, response.body)
    assert_match(/300/, response.body)
    assert_match(new_app_tax_invoice_path(invoice_id: @invoice.id), response.body)
  end

  test "패널: 개인 거래처는 비대상 안내 분기다" do
    sign_in_as @user
    make_ready!
    clients(:delta_main).update!(business_number: nil)
    @invoice.client.reload

    get app_invoice_path(@invoice)

    assert_match(/발행 비대상/, response.body)
    assert_match(/사업자번호가 등록되어 있지 않습니다/, response.body)
  end

  test "패널: 발행 기록이 있으면 상태·승인번호·내역 링크(W-6)를 보여준다 (TAX-2)" do
    sign_in_as @user
    make_ready!
    order = create_tax_order(status: :paid)
    TaxInvoice.create!(invoice: @invoice, user: @user, mgt_num: "TI-P1", order_id: order.id,
                       status: :issued, nts_send_key: "20261116-888888888-TESTKEY",
                       write_date: Date.new(2026, 10, 10),
                       supply_total: 100_000, tax_total: 10_000, grand_total: 110_000)

    get app_invoice_path(@invoice)

    assert_match(/발행 완료/, response.body)
    assert_match(/20261116-888888888-TESTKEY/, response.body)
    assert_match(app_tax_invoice_path(order), response.body)   # W-6 — 발행 주문 상세 링크
    assert_no_match(/발행 설정 필요/, response.body)
  end

  test "패널: 결제 완료·발행 기록 미생성은 paid_pending 분기로 재결제 버튼을 노출하지 않는다 (C-2)" do
    sign_in_as @user
    make_ready!
    order = create_tax_order(status: :paid)                    # SOAP 실패 시나리오 — 레코드 없음

    get app_invoice_path(@invoice)

    assert_match(/발행 처리 확인/, response.body)
    assert_match(/재결제는 필요 없습니다/, response.body)
    assert_match(app_tax_invoice_path(order), response.body)
    assert_no_match(/전자세금계산서 발행</, response.body)      # 발행 버튼 미노출
  end

  # ── PLAN-9 환불 실행 — 회원 표기(Q27·W-5f) ──

  test "환불된 발행 주문 상세는 환불 안내를 보여주고 다시 발행 요청 링크가 없다 (PLAN-9·W-5f)" do
    sign_in_as @user
    order = create_tax_order(status: :paid)
    order.update!(paid_at: Time.current, status: :cancelled,
                  refunded_at: Time.current, refund_reason: "이중 결제 정정")

    get app_tax_invoice_path(order)

    assert_response :success
    assert_match "이 발행 주문은 환불되었습니다.", response.body
    assert_match "고객지원(문의)으로 연락해 주세요", response.body, "재발행은 고객지원 경로로 안내한다"
    assert_no_match "다시 발행 요청", response.body, "발행 이력 가드에 막혀 막다른 글이 되는 링크는 노출하지 않는다"
  end

  # ── PLAN-5 채널 키 선택기·검증 실패 주문 안내(R2-2) — Tester 단계 ──
  # pending 상세의 위젯 분기는 TAX-4 차단 안내가 없는(설정 완료) 사용자 기준이다 — make_ready!.

  test "채널 키가 없는 환경의 pending 상세는 결제 버튼 대신 안내를 보여준다 (PLAN-5·W-1)" do
    sign_in_as @user
    make_ready!
    order = create_tax_order

    with_baro_bill_client(FakeBaroBillClient.new) do
      with_portone_channel_keys(normal: nil) do
        get app_tax_invoice_path(order)
      end
    end

    assert_response :success
    assert_match "결제 채널이 설정되지 않았습니다", response.body
    assert_select "button", text: "결제하기", count: 0
    assert_select "[data-controller=portone-payment]", count: 1   # 위젯 블록 유지 — W-1 결정 범위
  end

  test "채널 키·연락처가 있으면 결제 버튼과 선택기 키 값을 심고, 연락처가 없으면 등록 안내를 보여준다 (PLAN-5)" do
    sign_in_as @user
    make_ready!
    order = create_tax_order

    with_baro_bill_client(FakeBaroBillClient.new) do
      with_portone_channel_keys(normal: "test-channel-normal-sentinel") do
        get app_tax_invoice_path(order)
      end
    end

    assert_response :success
    assert_select "button", text: "결제하기", count: 1
    assert_select "[data-portone-payment-channel-key-value=test-channel-normal-sentinel]", count: 1

    @user.update!(phone: nil)
    with_baro_bill_client(FakeBaroBillClient.new) do
      with_portone_channel_keys(normal: "test-channel-normal-sentinel") do
        get app_tax_invoice_path(order)
      end
    end

    assert_response :success
    assert_match "결제에는 연락처가 필요합니다", response.body
    assert_select "button", text: "결제하기", count: 0
  end

  test "검증 실패 세금계산서 주문 상세는 문의 안내를 보여주고 재발행 버튼이 없다 (R2-2)" do
    sign_in_as @user
    order = create_tax_order
    order.mark_verification_failed!(reason: "amount_mismatch", detail: "paid=100 expected=300")

    get app_tax_invoice_path(order)

    assert_response :success
    assert_match "결제 확인에 실패했습니다. 다시 결제하지 말고 고객지원(문의)으로 연락해 주세요.", response.body
    assert_match "고객지원에 문의", response.body                # 문의 링크(티켓)
    assert_no_match "다시 발행 요청", response.body              # 재발행 버튼 없음
    assert_no_match "결제가 취소되었거나 실패했습니다", response.body
    assert_no_match "확인하고 있으니", response.body             # F-2 — 자동 확인 중 함축 문구 없음
  end

  test "검증 실패 안내는 payment_failed 파라미터보다 우선이다 (R2-2)" do
    sign_in_as @user
    order = create_tax_order
    order.mark_verification_failed!(reason: "currency_mismatch", detail: "currency=USD expected=KRW")

    get app_tax_invoice_path(order, params: { payment_failed: "1" })

    assert_response :success
    assert_match "결제 확인에 실패했습니다. 다시 결제하지 말고 고객지원(문의)으로 연락해 주세요.", response.body
    assert_no_match "결제가 승인되지 않았습니다", response.body  # 위젯 실패 문구로 덮어쓰지 않는다
  end

  test "일반 결제 실패 세금계산서 주문은 기존 재발행 안내를 유지한다 (R2-2 회귀)" do
    sign_in_as @user
    order = create_tax_order(status: :failed)

    get app_tax_invoice_path(order)

    assert_response :success
    assert_match "결제가 취소되었거나 실패했습니다", response.body
    assert_match "다시 발행 요청", response.body
    assert_no_match "다시 결제하지 말고 고객지원", response.body
  end

  test "F-1: 검증 실패 주문이 있는 청구의 create는 새 주문을 만들지 않고 그 주문으로 되돌린다" do
    sign_in_as @user
    make_ready!
    failed_order = create_tax_order
    failed_order.mark_verification_failed!(reason: "amount_mismatch", detail: "paid=100 expected=300")
    create_tax_order  # 대기 주문이 함께 있어도 검증 실패 주문이 우선이다(paid 가드보다 앞)

    assert_no_difference -> { @user.orders.count } do
      with_baro_bill_client(FakeBaroBillClient.new) do
        post app_tax_invoices_path, params: { invoice_id: @invoice.id }
      end
    end

    assert_response :redirect
    assert_redirected_to app_tax_invoice_path(failed_order)
    assert_equal Order::VERIFICATION_FAILED_REORDER_NOTICE, flash[:alert]
  end

  test "F-3: pending 회복 대기 주문의 payment_failed 착지는 재시도 안내 대신 회복 안내를 보여준다" do
    sign_in_as @user
    make_ready!
    order = create_tax_order
    order.update!(metadata: order.metadata.merge("pending_recovery" => true))

    with_baro_bill_client(FakeBaroBillClient.new) do
      get app_tax_invoice_path(order, params: { payment_failed: "1" })
    end

    assert_response :success
    assert_match "결제 확인이 지연되고 있습니다. 승인 결과는 잠시 후 자동으로 반영됩니다.", response.body
    assert_no_match "결제가 승인되지 않았습니다", response.body  # "다시 시도"로 덮어쓰지 않는다
  end

  # ── TAX-1 ⑦/TAX-2(Q50) — 자기 발행 차단·발행 실패 표시 ──
  test "TAX-1 ⑦: 자기 발행 청구의 new는 청구 상세로 되돌리고 SELF_ISSUED_NOTICE로 차단한다" do
    sign_in_as @user
    make_ready!
    @invoice.client.update!(business_number: "123-45-67890")   # 회원 번호(1234567890)와 동일

    get new_app_tax_invoice_path(invoice_id: @invoice.id)

    assert_redirected_to app_invoice_path(@invoice)
    assert_equal TaxInvoice::SELF_ISSUED_NOTICE, flash[:alert]
  end

  test "TAX-1 ⑦: 자기 발행 청구의 create는 주문을 만들지 않고 청구 상세로 되돌린다" do
    sign_in_as @user
    make_ready!
    @invoice.client.update!(business_number: "123-45-67890")

    assert_no_difference -> { @user.orders.tax_invoices.count } do
      post app_tax_invoices_path, params: { invoice_id: @invoice.id }
    end

    assert_redirected_to app_invoice_path(@invoice)
    assert_equal TaxInvoice::SELF_ISSUED_NOTICE, flash[:alert]
  end

  test "TAX-1 ⑦: pending 주문 상세는 거래처 번호가 회원 번호와 같아지면 결제 위젯 대신 안내를 보여준다" do
    sign_in_as @user
    make_ready!
    order = create_tax_order                                   # 주문 생성 뒤 거래처 정보가 바뀐 상태
    @invoice.client.update!(business_number: "123-45-67890")

    get app_tax_invoice_path(order)

    assert_response :ok
    assert_match(TaxInvoice::SELF_ISSUED_NOTICE, response.body)
    assert_select "button", text: "결제하기", count: 0
  end

  test "TAX-2: failed 기록이 있는 주문 상세는 발행 실패 안내를 보여주고 취소 버튼이 없다" do
    sign_in_as @user
    make_ready!
    order = create_tax_order(status: :paid)
    tax_invoice = TaxInvoice.create!(invoice: @invoice, user: @user, mgt_num: "TI-FAIL-1",
                                     order_id: order.id, status: :failed,
                                     supply_total: 100_000, tax_total: 10_000, grand_total: 110_000)

    get app_tax_invoice_path(order)

    assert_response :ok
    assert_match "발행 실패", response.body
    assert_match "발행에 실패했습니다. 재발행이 필요한 경우 고객지원(문의)으로 연락해 주세요.", response.body
    assert_equal "-", tax_invoice.nts_send_key_display        # 승인번호 란은 "-"(모델 테스트 상세)
    assert_select "button", text: "발급 취소", count: 0        # 발급 취소는 pending 전용
  end

  test "패널: 자기 발행 청구는 발행 비대상 안내와 거래처 정보 수정 링크를 보여주고 발행 링크가 없다 (TAX-1 ⑦)" do
    sign_in_as @user
    make_ready!
    @invoice.client.update!(business_number: "123-45-67890")

    get app_invoice_path(@invoice)

    assert_response :ok
    assert_match "전자세금계산서 발행 비대상", response.body
    assert_match(TaxInvoice::SELF_ISSUED_NOTICE, response.body)
    assert_match "거래처 정보 수정", response.body
    assert_no_match(new_app_tax_invoice_path(invoice_id: @invoice.id), response.body)
  end

  test "TAX-2: failed 기록이 있는 청구 패널은 발행 실패 배지·실패 안내를 보여주고 승인 대기 문구가 없다" do
    sign_in_as @user
    make_ready!
    order = create_tax_order(status: :paid)
    TaxInvoice.create!(invoice: @invoice, user: @user, mgt_num: "TI-FAIL-P", order_id: order.id,
                       status: :failed, supply_total: 100_000, tax_total: 10_000, grand_total: 110_000)

    get app_invoice_path(@invoice)

    assert_response :ok
    assert_match "발행 실패", response.body
    assert_match "발행에 실패했습니다. 재발행이 필요한 경우 고객지원(문의)으로 연락해 주세요.", response.body
    assert_no_match "승인 대기 중", response.body              # failed는 "-" 표기 — 대기 문구 없음
  end

  # ── TAX-1 ⑨(Q53) — 예치금 부족 결제 전 차단 5지점 중 컨트롤러 3지점 ──
  # 잔액 100원(필요액 121원 미만) 대역으로 fail-closed 차단을 검증한다. 정상 경로는
  # 앞 테스트들의 with_baro_bill_client(잔액 여유 11,000원)가 담당한다.

  def with_short_deposit
    with_baro_bill_client(FakeBaroBillClient.new(returns: { partner_balance: 100 })) do
      yield
    end
  end

  test "Q53: 예치금 부족이면 new는 청구 상세로 303 되돌리고 DEPOSIT_SHORTAGE_NOTICE로 차단한다" do
    sign_in_as @user
    make_ready!

    with_short_deposit do
      get new_app_tax_invoice_path(invoice_id: @invoice.id)
    end

    assert_redirected_to app_invoice_path(@invoice)
    assert_equal TaxInvoice::DEPOSIT_SHORTAGE_NOTICE, flash[:alert]
  end

  test "Q53: 예치금 부족이면 create는 주문을 만들지 않고 청구 상세로 되돌린다" do
    sign_in_as @user
    make_ready!

    assert_no_difference -> { @user.orders.tax_invoices.count } do
      with_short_deposit do
        post app_tax_invoices_path, params: { invoice_id: @invoice.id }
      end
    end

    assert_redirected_to app_invoice_path(@invoice)
    assert_equal TaxInvoice::DEPOSIT_SHORTAGE_NOTICE, flash[:alert]
  end

  test "Q53: 예치금 부족이면 pending 주문 상세는 결제 위젯 대신 안내를 보여준다" do
    sign_in_as @user
    make_ready!
    order = create_tax_order

    with_short_deposit do
      get app_tax_invoice_path(order)
    end

    assert_response :ok
    assert_match(TaxInvoice::DEPOSIT_SHORTAGE_NOTICE, response.body)
    assert_select "button", text: "결제하기", count: 0
  end

  test "Q53: CreateOrderService는 예치금 부족에서 주문 없이 Shortage를 던진다" do
    sign_in_as @user
    make_ready!

    error = nil
    with_short_deposit do
      error = assert_raises(TaxInvoices::DepositGuard::Shortage) do
        TaxInvoices::CreateOrderService.call(user: @user, invoice: @invoice)
      end
    end

    assert_equal TaxInvoice::DEPOSIT_SHORTAGE_NOTICE, error.message
    assert_empty @user.orders.tax_invoices
  end

  # ── TAX-1 ⑨(Q53) — 청구 상세 패널 차단 카드(4지점 중 1지점) ──
  # 테스트 캐시는 :null_store라 이 테스트만 MemoryStore로 교체한다(블록 최소화 — 병렬 영향 회피).
  test "Q53: 캐시에 차단 상태가 있으면 패널은 일시 중단 카드를 보여주고 발행 링크가 없다" do
    sign_in_as @user
    make_ready!
    original_cache = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    begin
      TaxInvoices::DepositGuard.new(
        user: @user,
        client: FakeBaroBillClient.new(returns: { partner_balance: 100 }),
        cache: Rails.cache
      ).blocked?

      get app_invoice_path(@invoice)

      assert_response :ok
      assert_match("전자세금계산서 발행 일시 중단", response.body)
      assert_no_match(new_app_tax_invoice_path(invoice_id: @invoice.id), response.body)
    ensure
      Rails.cache = original_cache
    end
  end

  test "Q53: 캐시에 차단 상태가 없으면 패널은 발행 버튼을 그대로 보여준다" do
    sign_in_as @user
    make_ready!
    original_cache = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    begin
      get app_invoice_path(@invoice)

      assert_response :ok
      assert_match(new_app_tax_invoice_path(invoice_id: @invoice.id), response.body)
    ensure
      Rails.cache = original_cache
    end
  end
end
