require "application_system_test_case"

# DESIGN-5/6(§7 32·35) — 회원 화면(표면 ②) 모바일 레이아웃 E2E:
# ① 사이드바 드로어의 「메뉴 닫기」 버튼·Escape 닫기(Stimulus sidebar — UI 토글만),
# ② 청구 목록·청구 상세 품목·리포트의 표↔카드 목록 이중 렌더(좁은 화면 카드형),
# ③ 390px에서 가로 넘침 없음(scrollWidth ≤ innerWidth)·1280px에서 표 가시.
# 빌드된 CSS(app/assets/builds/tailwind.css)의 hidden/md:hidden·sm:hidden 유틸리티에 의존하므로
# 390px에서는 표(display: none)를 DOM 존재(visible: false)로, 1280px에서는 offsetWidth로 단언한다.
# 시간은 travel_to로 KST 고정(TIME-1)·외부 API 호출 없음(REM-10·PLAN).
class AppMobileLayoutTest < ApplicationSystemTestCase
  fixtures :users, :clients, :invoices, :invoice_items, :subscriptions, :payment_passes

  MOBILE = Selenium::WebDriver::Dimension.new(390, 844)
  DESKTOP = Selenium::WebDriver::Dimension.new(1280, 900)

  setup do
    resize_to(*MOBILE)
    log_in_as users(:delta) # 프로필 완료 + 청구서 fixtures 소유
  end

  test "모바일 드로어는 열기→닫기 버튼·Escape로 닫히고 데스크톱에서는 닫기 버튼이 없다 (DESIGN-6·§7 32)" do
    visit app_root_path
    wait_for_turbo

    # 열기 — 드로어 보임·aria-expanded 전환(초기 닫힘 — connect 시 close)
    assert_no_selector "#app-sidebar", visible: true
    assert_equal "false", find("[data-sidebar-target='toggle']")["aria-expanded"]
    dom_click_button "메뉴 열기"
    assert_selector "#app-sidebar", visible: true
    assert_equal "true", find("[data-sidebar-target='toggle']")["aria-expanded"]

    # 닫기 버튼으로 닫힘 — 버튼은 svg·aria-label만 있어 CSS 셀렉터로 찾아 DOM 클릭한다
    dom_click "button[aria-label='메뉴 닫기']"
    assert_no_selector "#app-sidebar", visible: true
    assert_equal "false", find("[data-sidebar-target='toggle']")["aria-expanded"]

    # Escape로도 닫힘(data-action keydown.escape->sidebar#close) — 컨테이너 내부 요소에서
    # keydown(버블링)을 발생시켜 자극 경로를 검증한다(chromedriver 물리 키 입력 대신
    # KeyboardEvent 발행 — 드로어 열림 상태에서 필터 keydown.escape → close()까지 실제 자극)
    dom_click_button "메뉴 열기"
    assert_selector "#app-sidebar", visible: true
    page.execute_script(
      "document.querySelector(\"#app-sidebar button[data-action='sidebar#close']\")" \
      ".dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }))"
    )
    assert_no_selector "#app-sidebar", visible: true
    assert_equal "false", find("[data-sidebar-target='toggle']")["aria-expanded"]

    # 데스크톱 폭 — 고정 사이드바가 보이고 닫기 버튼(lg:hidden)은 보이지 않는다
    resize_to(*DESKTOP)
    assert_selector "#app-sidebar", visible: true
    assert_selector "button[aria-label='메뉴 닫기']", visible: false
  end

  test "청구 목록은 표와 카드 목록이 같은 청구를 담고 390px에서 가로 넘침이 없다 (DESIGN-6·§7 35)" do
    visit app_invoices_path
    wait_for_turbo

    # 카드 목록 — 거래처명·청구번호·금액·상태 배지·만기일·상세 링크
    invoice = invoices(:delta_issued)
    assert_selector "ul[aria-label='청구서 목록'] li"
    within "ul[aria-label='청구서 목록']" do
      assert_text "델타파트너스"
      assert_text invoice.issue_number
      assert_text "220,000원"
      assert_text "만기일 2026-10-01"
      assert_selector "a[href='#{app_invoice_path(invoice)}']"
    end
    # 표와 카드 목록이 같은 청구번호를 모두 담는다(의도된 이중 렌더 — 390px에서 표는 비가시)
    assert_selector "table", text: invoice.issue_number, visible: false
    assert_no_horizontal_overflow
    # 1280px — 표 가시
    resize_to(*DESKTOP)
    assert_table_visible
  end

  test "청구 상세 품목은 표 1개와 카드 목록이 공존하고 390px에서 가로 넘침이 없다 (DESIGN-6·§7 35)" do
    visit app_invoice_path(invoices(:delta_issued))
    wait_for_turbo

    # 회귀 — 품목 섹션의 table 요소는 정확히 1개(시작 태그 중복 결함 재발 방지).
    # 390px에서 표(sm:block)는 비가시이므로 DOM 기준으로 센다
    within "section", text: "품목", visible: false do
      assert_selector "table", count: 1, visible: false
    end
    # 카드 목록 — 품목명·수량·단가·금액
    within "ul[aria-label='품목 목록']" do
      assert_text "웹 개발"
      assert_text "200,000원"
    end
    assert_no_horizontal_overflow
    resize_to(*DESKTOP)
    assert_table_visible
  end

  test "리포트는 지연 리포트·신고 주기 집계 각각 표와 카드 목록이 공존한다 (DESIGN-6·§7 35)" do
    travel_to(Time.zone.parse("2026-11-09 09:00")) do
      seed_paid_invoice(due_on: Date.new(2026, 11, 5))
      Capybara.reset_session! # delta 세션 종료 — 리포트는 자기 데이터만 보므로 감마로 로그인
      log_in_as users(:gamma)
      visit app_report_path
      wait_for_turbo

      # 표와 카드 목록이 같은 행 제목(거래처명)을 함께 담는다 — 390px에서 표는 비가시
      assert_selector "ul[aria-label='거래처별 지연 리포트'] li", text: "감마파트너스"
      assert_selector "table", text: "감마파트너스", visible: false
      assert_selector "ul[aria-label='신고 주기 집계'] li", visible: false
      assert_no_horizontal_overflow
      resize_to(*DESKTOP)
      assert_table_visible
    end
  end

  private

  def seed_paid_invoice(due_on:)
    user = users(:gamma) # /app 진입 가드 통과(프로필 완료) — 리포트는 자기 데이터만 본다
    invoice = user.invoices.create!(
      client: clients(:gamma_main), due_on: due_on, status: :paid,
      tax_mode: :separate, withholding_enabled: false,
      issuer_display_name: "테스트발행자",
      bank_name: "국민은행", account_number: "123-45-678901", account_holder: "테스트",
      issue_number: "BD-20990101-mob", token: SecureRandom.urlsafe_base64(32),
      issued_at: Time.current,
      items_attributes: { "0" => { description: "모바일 품목", quantity: "1", unit_price: "100000" } }
    )
    Payment.create!(invoice: invoice.reload, amount: invoice.total_amount, paid_on: due_on + 4)
    invoice
  end

  def resize_to(width, height)
    page.driver.browser.manage.window.size = Selenium::WebDriver::Dimension.new(width, height)
  end

  # CSS 셀렉터 요소의 DOM 레벨 클릭(텍스트 없는 아이콘 버튼용 — dom_click_button과 같은 근거)
  def dom_click(css_selector)
    page.execute_script("document.querySelector(arguments[0]).click()", css_selector)
  end

  # evaluate_script는 한 줄만(테스트 지시서 제약) — 가로 넘침 부재 단언
  def assert_no_horizontal_overflow
    assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth"),
           "390px 뷰포트에서 가로 넘침이 있다(scrollWidth > innerWidth)"
  end

  # 데스크톱 폭에서 표가 실제로 차지하는지(offsetWidth > 0) — hidden md:block 가시 단언
  def assert_table_visible
    assert page.evaluate_script(
      "Array.from(document.querySelectorAll('table')).some((t) => t.offsetWidth > 0)"
    ), "데스크톱 폭에서 가시적인 표가 없다"
  end
end
