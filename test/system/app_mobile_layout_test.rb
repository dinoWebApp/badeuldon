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

  test "월간 수금 추이 막대 그래프 라벨은 360·390px에서 한 줄로 서로 겹치지 않는다 (DESIGN-6·§7 89)" do
    travel_to(Time.zone.parse("2026-11-09 09:00")) do
      # 5글자 인접 최악의 경우(1·2월 "1234만"·"1235만") + 짧은 라벨 + 억 단위 경계
      seed_paid_invoice(due_on: Date.new(2026, 1, 20), amount: 12_340_000,
                        paid_on: Date.new(2026, 1, 12), tax_mode: :included, issue_number: "BD-20260120-mob")
      seed_paid_invoice(due_on: Date.new(2026, 2, 20), amount: 12_345_678,
                        paid_on: Date.new(2026, 2, 13), tax_mode: :included, issue_number: "BD-20260220-mob")
      seed_paid_invoice(due_on: Date.new(2026, 3, 20), amount: 110_000,
                        paid_on: Date.new(2026, 3, 10), tax_mode: :included, issue_number: "BD-20260320-mob")
      seed_paid_invoice(due_on: Date.new(2026, 6, 20), amount: 999_999_999,
                        paid_on: Date.new(2026, 6, 15), tax_mode: :included, issue_number: "BD-20260620-mob")
      Capybara.reset_session!
      log_in_as users(:gamma)

      [ 360, 390 ].each do |width|
        emulate_phone(width)
        visit app_report_path
        wait_for_turbo
        dismiss_unread_notice_dialog
        assert_chart_labels_one_line(width)
      end

      # 390px — 5글자 라벨은 7.5px, 짧은 라벨은 9px(§7 89 축약 크기 계약)
      labels = mobile_amount_labels
      %w[1234만 1235만].each do |text|
        label = labels.find { |l| l["text"] == text }
        assert label, "390px에서 금액 라벨 '#{text}'이(가) 없다: #{labels.map { |l| l['text'] }.inspect}"
        assert_includes label["classes"], "text-[7.5px]",
                        "5글자 라벨 '#{text}'이 text-[7.5px] 클래스를 갖지 않는다: #{label['classes'].inspect}"
      end
      label_11 = labels.find { |l| l["text"] == "11만" }
      assert label_11, "390px에서 금액 라벨 '11만'이(가) 없다: #{labels.map { |l| l['text'] }.inspect}"
      assert_includes label_11["classes"], "text-[9px]",
                      "4글자 라벨 '11만'이 text-[9px] 클래스를 갖지 않는다: #{label_11['classes'].inspect}"

      # 1280px — 에뮬레이션 해제 후 sm 월 라벨(YYYY.MM)만 가시
      clear_emulation
      resize_to(*DESKTOP)
      visit app_report_path
      wait_for_turbo
      dismiss_unread_notice_dialog
      metrics = desktop_month_label_metrics
      assert_equal 12, metrics["total"], "1280px에서 sm 월 라벨(YYYY.MM)이 12개가 아니다: #{metrics.inspect}"
      assert_equal 12, metrics["visible"], "1280px에서 가시적인 sm 월 라벨이 12개가 아니다: #{metrics.inspect}"
      assert_equal 0, metrics["mobileVisible"], "1280px에서 모바일 월 라벨(N월)이 가시적이다: #{metrics.inspect}"
    end
  ensure
    clear_emulation rescue nil # 에뮬레이션 잔여가 뒤 테스트에 남지 않게 한다
  end

  private

  # seed_paid_invoice(due_on:, amount: 100_000, paid_on: nil, tax_mode: :separate, issue_number: "BD-20990101-mob")
  # — 리포트 차트용 paid 청구·입금 생성. 금액이 정확해야 하는 호출은 tax_mode: :included로
  # total_amount = 품목 합계를 보장하고(precise amount), 기본값은 기존 호출과 동일하다.
  def seed_paid_invoice(due_on:, amount: 100_000, paid_on: nil, tax_mode: :separate, issue_number: "BD-20990101-mob")
    user = users(:gamma) # /app 진입 가드 통과(프로필 완료) — 리포트는 자기 데이터만 본다
    invoice = user.invoices.create!(
      client: clients(:gamma_main), due_on: due_on, status: :paid,
      tax_mode: tax_mode, withholding_enabled: false,
      issuer_display_name: "테스트발행자",
      bank_name: "국민은행", account_number: "123-45-678901", account_holder: "테스트",
      issue_number: issue_number, token: SecureRandom.urlsafe_base64(32),
      issued_at: Time.current,
      items_attributes: { "0" => { description: "모바일 품목", quantity: "1", unit_price: amount.to_s } }
    )
    Payment.create!(invoice: invoice.reload, amount: invoice.total_amount, paid_on: paid_on || (due_on + 4))
    invoice
  end

  # manage.window.size 최소가 500px라 그 아래 폭은 CDP 기기 에뮬레이션으로 만든다(§7 89 — 360·390px).
  def emulate_phone(width, height = 780)
    page.driver.browser.execute_cdp(
      "Emulation.setDeviceMetricsOverride",
      width: width, height: height, deviceScaleFactor: 2, mobile: true
    )
  end

  def clear_emulation
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  end

  # /app 진입 시 미읽음 공지 팝업이 뜨면 닫는다(측정 전 화면 정리).
  def dismiss_unread_notice_dialog
    page.execute_script(<<~'JS'.squish)
      (() => {
        const dialog = document.querySelector('dialog[open]');
        if (!dialog) return false;
        const button = Array.from(dialog.querySelectorAll('button, input[type=submit]'))
          .find((el) => (el.textContent || el.value || '').trim() === '확인') || dialog.querySelector('button, input[type=submit]');
        if (!button) return false;
        button.click();
        return true;
      })()
    JS
  end

  # 월간 수금 추이 차트의 모바일 라벨 측정값 — 줄 수·인접 간격·가로 넘침(§7 89)
  def chart_metrics
    page.evaluate_script(<<~'JS'.squish)
      (() => {
        const container = document.querySelector('div[role="img"][aria-label="최근 12개월 월별 수금액 막대 그래프"]');
        const lines = (el) => { const range = document.createRange(); range.selectNodeContents(el); return range.getClientRects().length; };
        const visible = (selector) => Array.from(container.querySelectorAll(selector))
          .filter((el) => el.getClientRects().length > 0);
        const minGap = (els) => Math.min(...els.slice(1).map((el, i) =>
          Math.round((el.getBoundingClientRect().left - els[i].getBoundingClientRect().right) * 100) / 100));
        const amounts = visible('span.sm\\:hidden.text-emerald-800');
        const months = visible('span.sm\\:hidden.text-stone-400');
        return {
          innerWidth: window.innerWidth,
          amountCount: amounts.length,
          amountMaxLines: amounts.length ? Math.max(...amounts.map(lines)) : 0,
          amountMinGap: amounts.length > 1 ? minGap(amounts) : null,
          monthMaxLines: months.length ? Math.max(...months.map(lines)) : 0,
          monthMinGap: months.length > 1 ? minGap(months) : null,
          scrollWidth: document.documentElement.scrollWidth
        };
      })()
    JS
  end

  def assert_chart_labels_one_line(width)
    metrics = chart_metrics
    assert_equal width, metrics["innerWidth"], "뷰포트 폭이 #{width}px가 아니다: #{metrics.inspect}"
    assert_equal 12, metrics["amountCount"], "가시 금액 라벨이 12개가 아니다: #{metrics.inspect}"
    assert_equal 1, metrics["amountMaxLines"], "#{width}px에서 금액 라벨이 두 줄로 꺾였다: #{metrics.inspect}"
    assert_equal 1, metrics["monthMaxLines"], "#{width}px에서 월 라벨이 두 줄로 꺾였다: #{metrics.inspect}"
    assert metrics["amountMinGap"] >= 0, "#{width}px에서 인접 금액 라벨이 겹친다: #{metrics.inspect}"
    assert metrics["monthMinGap"] >= 0, "#{width}px에서 인접 월 라벨이 겹친다: #{metrics.inspect}"
    assert metrics["scrollWidth"] <= metrics["innerWidth"], "#{width}px에서 가로 넘침이 있다: #{metrics.inspect}"
  end

  # 모바일 금액 라벨의 텍스트·클래스 목록(§7 89 — 5글자 7.5px·4글자 이하 9px 단언용)
  def mobile_amount_labels
    page.evaluate_script(<<~'JS'.squish)
      (() => {
        const container = document.querySelector('div[role="img"][aria-label="최근 12개월 월별 수금액 막대 그래프"]');
        return Array.from(container.querySelectorAll('span.sm\\:hidden.text-emerald-800'))
          .filter((el) => el.getClientRects().length > 0)
          .map((el) => ({ text: el.textContent.trim(), classes: Array.from(el.classList) }));
      })()
    JS
  end

  # 1280px — sm 월 라벨(YYYY.MM) 가시 수·모바일 월 라벨 비가시 확인
  def desktop_month_label_metrics
    page.evaluate_script(<<~'JS'.squish)
      (() => {
        const container = document.querySelector('div[role="img"][aria-label="최근 12개월 월별 수금액 막대 그래프"]');
        const smMonths = Array.from(container.querySelectorAll('span.hidden.sm\\:inline'))
          .filter((el) => /^\d{4}\.\d{2}$/.test(el.textContent.trim()));
        return {
          total: smMonths.length,
          visible: smMonths.filter((el) => el.getClientRects().length > 0).length,
          mobileVisible: Array.from(container.querySelectorAll('span.sm\\:hidden.text-stone-400'))
            .filter((el) => el.getClientRects().length > 0).length
        };
      })()
    JS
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
