require "test_helper"

# LP-11 — 무료 도구 4화면의 개별 <title>·<meta name="description">·canonical 검증.
class ToolsControllerTest < ActionDispatch::IntegrationTest
  test "도구 4화면이 각 페이지 고유 title·description·canonical을 출력한다" do
    cases = [
      [ tools_path, "무료 도구 | 받을돈", tools_url ],
      [ reminder_generator_tool_path, "독촉 문구 생성기 | 받을돈", reminder_generator_tool_url ],
      [ tax_calculator_tool_path, "원천징수 계산기 | 받을돈", tax_calculator_tool_url ],
      [ invoice_template_tool_path, "청구서 양식 PDF | 받을돈", invoice_template_tool_url ]
    ]

    cases.each do |path, expected_title, expected_canonical|
      get path
      assert_response :success
      assert_select "head title", text: expected_title, count: 1
      assert_select "head link[rel='canonical'][href='#{expected_canonical}']", count: 1
      assert_no_match %r{name="robots"}, response.body
    end
  end

  test "쿼리 파라미터가 붙은 도구 페이지의 canonical은 쿼리를 제외한 clean URL이다" do
    get tax_calculator_tool_path(amount: "1000000")
    assert_response :success
    assert_select "head link[rel='canonical'][href='#{tax_calculator_tool_url}']", count: 1
  end

  # ── LP-11 무료 도구 화면(§7 2·§7 5) — 가입 없이 사용·강조 값 실수령액 ──

  test "원천징수 계산기 결과는 청구 총액·실수령액을 강조하고 보조 줄에 공급가액 기준 순액을 보인다 (§7 5)" do
    get tax_calculator_tool_path(amount: "1000000", payment_year: "2026")   # 부가세 미포함 → 총액 1,100,000·실수령 1,067,000
    assert_response :success
    assert_select "dt", text: "청구 총액"
    assert_select "dt", text: "실수령액"
    assert_select "dd[data-role='total']", text: "1,100,000원"
    assert_select "dd[data-role='net']", text: "1,067,000원"
    assert_select "[data-role='net-supply']", text: "967,000원"
    assert_select "dd[data-role='supply']", text: "1,000,000원"
    assert_select "dd[data-role='withholding']", text: "-33,000원"
    assert_select "[data-role='withholding-label']", text: "3.3%"
    assert_select "*", text: /부가세 제외 공급가액 기준 순액/
  end

  test "원천징수 계산기는 부가세 포함 입력 시 실수령액 970,000원(청구 총액 − 원천징수)을 강조한다" do
    get tax_calculator_tool_path(amount: "1000000", vat_included: "true", payment_year: "2026")
    assert_response :success
    assert_select "dd[data-role='total']", text: "1,000,000원"
    assert_select "dd[data-role='net']", text: "970,000원"
    assert_select "[data-role='net-supply']", text: "879,091원"
  end

  # ── Q57 — 지급 시기별 세율(2026: 33‰·2027: 22‰) ──

  test "2027 지급 선택은 22‰로 계산하고 라벨도 2.2%로 보인다 (Q57)" do
    get tax_calculator_tool_path(amount: "1000000", payment_year: "2027")
    assert_response :success
    assert_select "dd[data-role='withholding']", text: "-22,000원"
    assert_select "dd[data-role='net']", text: "1,078,000원"
    assert_select "dd[data-role='total']", text: "1,100,000원"
    assert_select "[data-role='net-supply']", text: "978,000원"
    assert_select "[data-role='withholding-label']", text: "2.2%"
  end

  test "2027 지급·부가세 포함 1,000,000은 실수령액 980,000원·순액 889,091원이다 (Q57)" do
    get tax_calculator_tool_path(amount: "1000000", vat_included: "true", payment_year: "2027")
    assert_response :success
    assert_select "dd[data-role='withholding']", text: "-20,000원"
    assert_select "dd[data-role='net']", text: "980,000원"
    assert_select "[data-role='net-supply']", text: "889,091원"
  end

  test "지급 시기 미선택은 올해가 기본 선택이다 (Q57 — 2026/2027 경계)" do
    travel_to(Time.zone.parse("2026-12-31 09:00")) do
      get tax_calculator_tool_path
      assert_response :success
      assert_select "#payment-year-2026[checked]", count: 1
      assert_select "#payment-year-2027[checked]", count: 0
    end
    travel_to(Time.zone.parse("2027-01-01 00:00")) do
      get tax_calculator_tool_path(amount: "1000000")
      assert_response :success
      assert_select "#payment-year-2027[checked]", count: 1
      assert_select "dd[data-role='withholding']", text: "-22,000원"
      assert_select "dd[data-role='net']", text: "1,078,000원"
    end
  end

  test "계산기 화면에 두 지급 시기 선택지 문구가 있고 옛 '3.3% 계산기' 명칭은 없다 (Q57)" do
    get tax_calculator_tool_path
    assert_response :success
    assert_select "*", text: /2026년 지급분\(3\.3%\)/
    assert_select "*", text: /2027년 이후 지급분\(2\.2%\)/
    assert_no_match(/3\.3% 계산기/, response.body)
  end

  test "독촉 문구 생성기는 빈 입력에서도 자연스러운 문장을 렌더한다 (LP-11, §7 2)" do
    get reminder_generator_tool_path
    assert_response :success
    assert_select "p", minimum: 3
    assert_select "*", text: /담당자님/
    assert_select "*", text: /금액/
    assert_no_match(/가 아직/, response.body)
    assert_no_match(/접어봅니다/, response.body)
    # 결과 문단에는 치환 안 된 토큰 중괄호가 남지 않는다(레이아웃 JSON은 제외 — 결과 p 요소 한정)
    assert_select "div.space-y-4 p" do |paragraphs|
      paragraphs.each do |paragraph|
        assert_not_includes paragraph.text, "{"
      end
    end
  end

  test "독촉 문구 생성기는 입력값을 문장에 반영한다 (LP-11)" do
    get reminder_generator_tool_path(
      tone: "polite", client_name: "가나디자인", amount: "1000000", due_date: "2026-12-01"
    )
    assert_response :success
    assert_select "*", text: /가나디자인 담당자님/
    assert_select "*", text: /1,000,000원/
    assert_select "*", text: /12월 1일 만기의/
  end
end
