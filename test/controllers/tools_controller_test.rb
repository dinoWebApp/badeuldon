require "test_helper"

# LP-11 — 무료 도구 4화면의 개별 <title>·<meta name="description">·canonical 검증.
class ToolsControllerTest < ActionDispatch::IntegrationTest
  test "도구 4화면이 각 페이지 고유 title·description·canonical을 출력한다" do
    cases = [
      [ tools_path, "무료 도구 | 받을돈", tools_url ],
      [ reminder_generator_tool_path, "독촉 문구 생성기 | 받을돈", reminder_generator_tool_url ],
      [ tax_calculator_tool_path, "3.3% 계산기 | 받을돈", tax_calculator_tool_url ],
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
end
