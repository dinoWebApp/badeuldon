require "test_helper"
require_relative "../../test_helpers/portone_stubbing"

# 요금제 페이지(F-PLAN 표면 ② — /app/billing) — 플랜 배지·상태 문구·플랜 비교·수금 패스 목록·
# 체크아웃 전환·PLAN-6 환불 불가 고지. AUTH-1 비인증 가드.
# 시나리오 기준: PRD §6.10 PLAN-1·2·4·6, _workspace/03_implementation.md §1(신규 뷰). 외부 API 호출 없음.
class App::BillingsControllerTest < ActionDispatch::IntegrationTest
  include PortOneStubbing

  test "비인증 요금제 페이지 접근은 302로 로그인 화면에 리다이렉트된다 (AUTH-1)" do
    get app_billing_path

    assert_response :redirect
    assert_redirected_to new_session_path
  end

  test "Free 사용자는 200으로 플랜 카드·한도 문구·체험 CTA를 렌더한다 (PLAN-1)" do
    sign_in_as users(:gamma)  # 구독 행 없음 — 컨트롤러가 즉석 Free 행 생성(레거시 폴백)

    travel_to(Time.zone.parse("2026-10-15 09:00")) do
      get app_billing_path

      assert_response :success
      assert_select "h1", text: "요금제"
      assert_select "title", "요금제 — 받을돈"                    # 런칭 테스트 §7 13 — 페이지 제목
      assert_select "span", text: "Free 이용 중", count: 1
      assert_select "p", text: /월 청구 3건 · 거래처 5개 한도로 이용 중입니다/, count: 1
      assert_select "button[type=submit]", text: "Plus 14일 무료 체험 시작", count: 1
      # 플랜 비교 카드 — PLAN-2 수치 원문. 카드 등록 안내문(월 9,900원 자동 결제)과 구분해
      # 비교 카드 문단으로 정확히 매칭한다(테스트 키 credentials 구성 시 안내문도 렌더됨).
      assert_select "p", text: /9,900원 \/ 월 · 부가세 포함/, count: 1
      assert_select "li", text: /무제한 청구·거래처/, count: 1
    end
  end

  test "체험 중 배지는 체험 종료일까지의 무료 안내를 렌더한다 (PLAN-2)" do
    travel_to(Time.zone.parse("2026-10-15 09:00")) do
      users(:gamma).create_subscription!(plan: :plus, status: :trialing,
                                         trial_ends_at: Time.zone.parse("2026-10-29 09:00"))
      sign_in_as users(:gamma)
      get app_billing_path

      assert_response :success
      assert_select "span", text: "Plus 체험 중", count: 1
      assert_select "p", text: /까지 무료입니다/, count: 1
      assert_select "button[type=submit]", text: "Plus 14일 무료 체험 시작", count: 0  # 이중 체험 CTA 없음
    end
  end

  test "Plus 이용 중은 해지 버튼과 결제 주기를 렌더하고 체험 CTA가 없다 (PLAN-5)" do
    sign_in_as users(:epsilon)  # subscriptions.yml — plus/active·빌링키 보유

    get app_billing_path

    assert_response :success
    assert_select "span", text: "Plus 이용 중", count: 1
    assert_select "button[type=submit]", text: "Plus 해지", count: 1
    assert_select "p", text: /결제 주기:/, count: 1
    assert_select "button[type=submit]", text: "Plus 14일 무료 체험 시작", count: 0
  end

  test "해지 예정 배지와 만료 배지가 생명주기 상태별로 렌더된다" do
    users(:gamma).create_subscription!(plan: :plus, status: :cancelled,
                                       current_period_end: 5.days.from_now)
    sign_in_as users(:gamma)
    get app_billing_path

    assert_select "span", text: "Plus 해지 예정", count: 1
    assert_select "p", text: /까지 Plus로 이용할 수 있습니다/, count: 1
  end

  test "환불 불가 고지가 렌더된다 (PLAN-6)" do
    sign_in_as users(:gamma)

    get app_billing_path

    assert_response :success
    assert_select "p", text: /구독료·이용권·패스권은 환불되지 않습니다/, count: 1
  end

  test "보유 수금 패스는 잔여·유효기간 요약으로 렌더되고 만료 패스는 제외된다 (PLAN-4)" do
    travel_to(Time.zone.parse("2026-10-15 09:00")) do
      # C-1 — 공용 픽스처 패스(delta_active_pass, 만료 2026-12-30)의 의존 제거:
      # 같은 방식으로 테스트가 직접 만든 90일 패스로 교체해 날짜 폭탄을 없앤다.
      users(:delta).payment_passes.destroy_all
      users(:delta).payment_passes.create!(total_uses: 10, remaining_uses: 7,
                                           expires_at: 30.days.from_now)
      users(:delta).payment_passes.create!(total_uses: 10, remaining_uses: 10,
                                           expires_at: 1.second.ago)  # 만료 — 목록 제외
      users(:delta).payment_passes.create!(total_uses: 10, remaining_uses: 10,
                                           expires_at: 90.days.from_now)
      sign_in_as users(:delta)
      get app_billing_path

      assert_response :success
      assert_select "li", text: /잔여 7\/10 · .*까지/, count: 1
      assert_select "li", text: /잔여 10\/10 · 2027-01-13까지/, count: 1  # 생성 패스(2026-10-15 + 90일)
      assert_select "p", text: "보유한 수금 패스가 없습니다.", count: 0
    end
  end

  test "본인 대기 주문의 체크아웃은 결제 위젯 파셜을 주문 원값으로 렌더한다 (PLAN-5)" do
    order = users(:delta).orders.create!(product: :collection_pass, amount: 4_000,
                                         pg_order_id: "order-checkout-1")
    sign_in_as users(:delta)

    get app_billing_path(checkout: order.pg_order_id)

    assert_response :success
    assert_select "[data-controller=portone-payment]", count: 1
    assert_select "div[data-portone-payment-payment-id-value='order-checkout-1']", count: 1
    assert_select "[data-portone-payment-amount-value='4000']", count: 1
    # §7 83 보강 — 렌더된 위젯의 주문 id가 본인 대기 수금 패스 주문과 일치(품목 pass 보증)
    assert_select "[data-portone-payment-payment-id-value='order-checkout-1']", count: 1
  end

  # ── §7 83 — 품목이 다른 대기 주문(내용증명·세금계산서)은 수금 패스 결제창으로 열리지 않는다 ──
  # 운영 실측 결함: 내용증명 대기 주문(5,000원)이 수금 패스 결제창으로 열려 결제 버튼이 노출됐다.

  test "다른 품목의 대기 주문 체크아웃 파라미터는 결제 위젯 없이 200을 렌더한다 (§7 83)" do
    legal_pending = users(:delta).orders.create!(
      product: :collection_pass, item_type: :legal_doc,
      amount: Order::LEGAL_DOC_PRICE, pg_order_id: "order-legal-pending-2"
    )
    tax_pending = users(:delta).orders.create!(
      product: :collection_pass, item_type: :tax_invoice,
      amount: 300, pg_order_id: "order-tax-pending-2"
    )
    sign_in_as users(:delta)

    get app_billing_path(checkout: legal_pending.pg_order_id)
    assert_response :success
    assert_select "[data-controller=portone-payment]", count: 0   # 결제 버튼 없음

    get app_billing_path(checkout: tax_pending.pg_order_id)
    assert_response :success
    assert_select "[data-controller=portone-payment]", count: 0   # 결제 버튼 없음
  end

  test "타인의 주문·이미 처리된 주문의 체크아웃 파라미터는 파셜을 렌더하지 않는다 (위조 차단)" do
    other_order = users(:epsilon).orders.create!(product: :collection_pass, amount: 4_000,
                                                 pg_order_id: "order-other-1")
    sign_in_as users(:delta)

    get app_billing_path(checkout: other_order.pg_order_id)     # 타인 주문
    assert_response :success
    assert_select "[data-controller=portone-payment]", count: 0

    get app_billing_path(checkout: orders(:delta_pass_order).pg_order_id)  # 이미 paid
    assert_response :success
    assert_select "[data-controller=portone-payment]", count: 0
  end

  # ── PLAN-5 채널 키 선택기 — 위젯 데이터 속성 주입·미설정 fail-closed(리뷰 W-1·Tester §6-3) ──
  # 실제 credentials(로컬=키 有, CI=키 無)에 의존하지 않도록 선택기를 테스트 값으로 고정한다.

  test "채널 키 선택기 값이 결제·카드 등록 위젯 데이터 속성에 그대로 심긴다 (PLAN-5)" do
    order = users(:delta).orders.create!(product: :collection_pass, amount: 4_000,
                                         pg_order_id: "order-channel-key-1")
    sign_in_as users(:delta)

    with_portone_channel_keys(normal: "test-channel-normal-sentinel",
                              billing: "test-channel-billing-sentinel") do
      get app_billing_path(checkout: order.pg_order_id)
    end

    assert_response :success
    assert_select "[data-portone-payment-channel-key-value=test-channel-normal-sentinel]", count: 1
    assert_select "[data-portone-billing-channel-key-value=test-channel-billing-sentinel]", count: 1
    assert_select "button", text: "결제하기", count: 1
  end

  test "채널 키가 없는 환경의 체크아웃은 결제 버튼 대신 안내를 보여주고 위젯 블록은 유지된다 (PLAN-5·W-1)" do
    order = users(:delta).orders.create!(product: :collection_pass, amount: 4_000,
                                         pg_order_id: "order-channel-nil-1")
    sign_in_as users(:delta)

    with_portone_channel_keys(normal: nil) do
      get app_billing_path(checkout: order.pg_order_id)
    end

    assert_response :success
    assert_match "결제 채널이 설정되지 않았습니다", response.body
    assert_select "button", text: "결제하기", count: 0
    assert_select "[data-controller=portone-payment]", count: 1   # 위젯 블록 유지 — W-1 결정 범위
  end

  test "카드 등록 채널 키가 없으면 카드 등록 버튼 대신 안내를 보여준다 (PLAN-5·W-1)" do
    sign_in_as users(:delta)

    with_portone_channel_keys(billing: nil) do
      get app_billing_path
    end

    assert_response :success
    assert_match "결제 채널이 설정되지 않았습니다", response.body
    assert_select "[data-portone-billing-channel-key-value]", count: 0
  end

  # ── PLAN-5·Q40 PC QR 폴링 JSON & 상태별 요금제 문구(§7 56) ───────────────────

  test "요금제 JSON 응답은 카드 등록 여부(card_registered)를 반환한다 (PLAN-5·Q40)" do
    sign_in_as users(:gamma)
    get app_billing_path(format: :json)

    assert_response :success
    assert_equal({ "card_registered" => false }, JSON.parse(response.body))

    sign_in_as users(:epsilon)
    get app_billing_path(format: :json)

    assert_response :success
    assert_equal({ "card_registered" => true }, JSON.parse(response.body))
  end

  test "카드 미등록 회원의 요금제 화면은 PC용 QR 폴링과 모바일용 직접 등록을 CSS 분기로 함께 렌더한다 (Q40)" do
    sign_in_as users(:delta)

    with_portone_channel_keys(billing: "test-channel-billing") do
      get app_billing_path
    end

    assert_response :success
    assert_select "[data-controller=card-registration-poll]", count: 1
    assert_select "button", text: "QR로 카드 등록하기", count: 1
    assert_select "[data-controller=portone-billing]", count: 1
    assert_select "button", text: "카드 등록하기", count: 1
  end

  test "해지(cancelled) 상태에서 카드가 등록돼 있으면 자동 결제 정지 문구를 표시한다 (§7 56)" do
    travel_to(Time.zone.parse("2026-10-15 09:00")) do
      users(:gamma).create_subscription!(
        plan: :plus, status: :cancelled,
        pg_billing_key: "bk_cancelled_1",
        current_period_start: Time.zone.parse("2026-10-01 00:00"),
        current_period_end: Time.zone.parse("2026-10-31 23:59")
      )
      sign_in_as users(:gamma)
      get app_billing_path

      assert_response :success
      assert_select "p", text: "카드 등록: 완료 — 자동 결제 정지(2026-10-31까지 이용)", count: 1
    end
  end

  test "체험 중 카드 등록 완료 상태는 체험 종료일과 이후 자동 결제 문구를 표시한다 (§7 56)" do
    travel_to(Time.zone.parse("2026-10-15 09:00")) do
      users(:gamma).create_subscription!(
        plan: :plus, status: :active,
        pg_billing_key: "bk_trial_card_1",
        trial_ends_at: Time.zone.parse("2026-10-29 09:00"),
        current_period_start: Time.zone.parse("2026-10-29 09:00"),
        current_period_end: Time.zone.parse("2026-11-29 09:00")
      )
      sign_in_as users(:gamma)
      get app_billing_path

      assert_response :success
      assert_select "span", text: "Plus 체험 중", count: 1
      assert_select "p", text: "Plus 체험 중 ~ 2026-10-29, 그 뒤 자동 결제(매월 9,900원)", count: 1
    end
  end

  test "활성 Plus 상태는 다음 결제일을 포함한 자동 결제 이용 중 문구를 표시한다 (§7 56)" do
    sign_in_as users(:epsilon)  # current_period_end: 2026-10-31 23:59:59 +0900

    get app_billing_path

    assert_response :success
    assert_select "p", text: "카드 등록: 완료 — 자동 결제 이용 중(다음 결제일 2026-10-31)", count: 1
  end
end
