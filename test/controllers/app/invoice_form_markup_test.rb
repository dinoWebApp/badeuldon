require "test_helper"

# INV-1 · CLIENT-2 — 청구서 작성 폼 마크업 회귀 테스트.
# 최상위 form에 recalculate 액션이 걸려 있고(입력·변경 버블링), 품목 설명 입력란에
# data-role="description" 표식이 있어 라이브러리 프리필이 동작할 수 있는지 확인한다.
class App::InvoiceFormMarkupTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:gamma)
    sign_in_as @user
  end

  test "청구서 작성 폼은 최상위 form에 recalculate 액션을, 품목 설명에 data-role 표식을 갖는다" do
    get new_app_invoice_path

    assert_response :success
    assert_select "form[data-controller='invoice-form'][data-action*='input->invoice-form#recalculate'][data-action*='change->invoice-form#recalculate']", count: 1
    assert_select "input[data-role='description']", minimum: 1
    assert_select "input[data-role='quantity']", minimum: 1
    assert_select "input[data-role='unitPrice']", minimum: 1
  end
end
