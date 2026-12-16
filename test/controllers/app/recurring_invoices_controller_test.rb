require "test_helper"

# 반복 청구 스케줄 CRUD HTTP 경계(INV-7) — 등록 성공(303·next 초기화)·발행일 29일 거부(422)·
# 소유권 격리(타인 스케줄 404)·해지(303·이력 보존 P4)·상세 hold 사유 배너(NOTI-3 — 등록 전
# 알림톡 대체 UI). 전이 가드는 recurring_transitions_test(W-1)가 담당하므로 여기선 제외한다.
class App::RecurringInvoicesControllerTest < ActionDispatch::IntegrationTest
  fixtures :users, :clients

  setup do
    @user = users(:gamma)
    sign_in_as @user
    @client = @user.clients.first || @user.clients.create!(name: "CRUD테스트", contact_name: "김담당", phone: "010-3333-4444")
  end

  def valid_params(client_id: @client.id, day: 10)
    {
      recurring_invoice: {
        client_id: client_id, day_of_month: day, tax_mode: "separate",
        withholding_enabled: "1", hold_if_unpaid: "1",
        items_attributes: { "0" => { name: "월정액", quantity: "1", unit_price: "100000" } }
      }
    }
  end

  test "index·new는 200을 반환한다" do
    get app_recurring_invoices_path
    assert_response :ok

    get new_app_recurring_invoice_path
    assert_response :ok
  end

  test "create 성공 — 303·스케줄 생성·next_issue_on 초기화" do
    assert_difference "RecurringInvoice.count", 1 do
      post app_recurring_invoices_path, params: valid_params
    end

    assert_response :see_other
    schedule = RecurringInvoice.order(:id).last
    assert_equal "active", schedule.status
    assert_equal 1, schedule.items.count # 품목 스냅샷 소스 저장
    assert_not_nil schedule.next_issue_on # initialize_next_issue_on!
    assert_equal @user.id, schedule.user_id
  end

  test "create 경계 — day 29는 거부되고 422로 재렌더된다(INV-7 발행일 1~28)" do
    assert_no_difference "RecurringInvoice.count" do
      post app_recurring_invoices_path, params: valid_params(day: 29)
    end

    assert_response :unprocessable_entity
  end

  # ── §7 79 — 반복 청구 폼 서버 오류 문구 회귀 ──

  test "거래처 미선택은 422로 거래처 안내 문구를 role=alert에 보인다 (§7 79)" do
    params = valid_params
    params[:recurring_invoice].delete(:client_id)

    assert_no_difference "RecurringInvoice.count" do
      post app_recurring_invoices_path, params: params
    end
    assert_response :unprocessable_entity

    assert_select "[role=alert]" do |alert|
      assert_includes alert.to_html, "거래처를 선택해 주세요."
    end
    assert_not_includes response.body, "올바르지 않은 값입니다"
  end

  test "발행일 29일은 422로 1~28일 안내 문구를 role=alert에 보인다 (§7 79)" do
    assert_no_difference "RecurringInvoice.count" do
      post app_recurring_invoices_path, params: valid_params(day: 29)
    end
    assert_response :unprocessable_entity

    assert_select "[role=alert]" do |alert|
      assert_includes alert.to_html, "발행일은 1~28일 중에서 선택해 주세요."
    end
    assert_not_includes response.body, "올바르지 않은 값입니다"
  end

  test "품목명을 비운 행은 품목 오류 1줄로 보이고 연관 :invalid 문구가 없다 (§7 79)" do
    params = valid_params
    params[:recurring_invoice][:items_attributes]["0"][:name] = ""

    assert_no_difference "RecurringInvoice.count" do
      post app_recurring_invoices_path, params: params
    end
    assert_response :unprocessable_entity

    alert = assert_select "[role=alert]"
    assert_includes response.body, "품목명을 입력해 주세요."
    assert_not_includes response.body, "올바르지 않은 값입니다"
    # 품목 오류는 1줄 — name blank 1건만 목록에 노출된다
    assert_equal 1, response.body.scan("품목명을 입력해 주세요.").size
  end

  test "품목명 비움·수량 0 행은 수량 안내 문구로 보인다 (§7 79 — all_blank 거부 회피 경로)" do
    params = valid_params
    params[:recurring_invoice][:items_attributes]["0"] = { name: "", quantity: "0", unit_price: "100000" }

    assert_no_difference "RecurringInvoice.count" do
      post app_recurring_invoices_path, params: params
    end
    assert_response :unprocessable_entity

    assert_select "[role=alert]" do |alert|
      assert_includes alert.to_html, "수량은 1 이상의 정수로 입력해 주세요."
    end
    assert_not_includes response.body, "올바르지 않은 값입니다"
  end

  test "타인 소유 스케줄 조회는 404로 격리된다" do
    other_user = users(:delta)
    other_client = other_user.clients.first || other_user.clients.create!(name: "타인거래처", contact_name: "이담당", phone: "010-5555-6666")
    schedule = RecurringInvoice.create!(
      user: other_user, client: other_client, day_of_month: 5,
      items_attributes: [ { name: "외주", quantity: 1, unit_price: 50_000 } ]
    )

    get app_recurring_invoice_path(schedule)

    assert_response :not_found # show_exceptions = :rescuable — 미들웨어가 404 렌더
  end

  test "cancel — 303·cancelled 전이·발행 이력은 보존된다(P4)" do
    schedule = RecurringInvoice.create!(
      user: @user, client: @client, day_of_month: 10,
      items_attributes: [ { name: "월정액", quantity: 1, unit_price: 100_000 } ]
    )
    schedule.update!(last_issued_on: Date.new(2026, 10, 10))

    patch cancel_app_recurring_invoice_path(schedule)

    assert_response :see_other
    assert_equal "cancelled", schedule.reload.status
    assert_equal Date.new(2026, 10, 10), schedule.reload.last_issued_on # 이력 보존 — 해지는 전이만
  end

  test "상세 화면은 hold 사유 배너를 렌더한다(NOTI-3 — 사유 기록 시)" do
    schedule = RecurringInvoice.create!(
      user: @user, client: @client, day_of_month: 10,
      items_attributes: [ { name: "월정액", quantity: 1, unit_price: 100_000 } ]
    )
    schedule.hold!("직전 청구가 미수 상태여서 이번 달 발행을 보류했습니다.")

    get app_recurring_invoice_path(schedule)

    assert_response :ok
    assert_match "이번 달 발행이 보류되었습니다", response.body
    assert_match "직전 청구가 미수 상태", response.body
  end

  test "상세 화면은 사유가 없으면 배너를 렌더하지 않는다" do
    schedule = RecurringInvoice.create!(
      user: @user, client: @client, day_of_month: 10,
      items_attributes: [ { name: "월정액", quantity: 1, unit_price: 100_000 } ]
    )

    get app_recurring_invoice_path(schedule)

    assert_response :ok
    assert_no_match "이번 달 발행이 보류되었습니다", response.body
  end

  test "해지된 반복 청구는 목록·상세에서 다음 발행일 대신 해지됨과 날짜를 표시하고 금액은 원으로 표기한다 (§7 20·INV-7)" do
    travel_to(Time.zone.parse("2026-10-15 10:00")) do
      schedule = RecurringInvoice.create!(
        user: @user, client: @client, day_of_month: 20,
        items_attributes: [ { name: "월정액", quantity: 2, unit_price: 150_000 } ]
      )
      schedule.update!(status: :cancelled)

      get app_recurring_invoice_path(schedule)
      assert_response :ok
      assert_select "h2", text: "다음 발행일", count: 0
      assert_includes response.body, "해지됨 — 2026-10-15"
      assert_includes response.body, "150,000원"
      assert_includes response.body, "300,000원"
      assert_not_includes response.body, "₩"

      get app_recurring_invoices_path
      assert_response :ok
      assert_includes response.body, "해지됨 — 2026-10-15"
      assert_includes response.body, "300,000원"
      assert_not_includes response.body, "₩"
    end
  end

  test "반복 청구 신규 폼의 원천징수 기본값은 프리랜서이면 켜지고 사업자이면 꺼진다 (§7 20·INV-2)" do
    @user.update!(business_type: :freelancer)
    get new_app_recurring_invoice_path
    assert_response :ok
    assert_select "input[type=checkbox][name='recurring_invoice[withholding_enabled]'][checked]", count: 1

    @user.update!(business_type: :business)
    get new_app_recurring_invoice_path
    assert_response :ok
    assert_select "input[type=checkbox][name='recurring_invoice[withholding_enabled]']:not([checked])", count: 1
  end

  # ── Q57 — 반복 청구 세율(빈 값 = 자동(만기일 기준)·33 = 3.3% 고정·22 고정은 거부) ──

  test "신규 폼은 원천징수 세율 선택지(자동 기본·3.3% 고정)를 보인다 (Q57)" do
    get new_app_recurring_invoice_path
    assert_response :ok
    assert_select "label", text: "원천징수 표기 적용"
    assert_select "input[type=radio][name='recurring_invoice[withholding_rate_per_mille]'][value=''][checked]", count: 1
    assert_select "input[type=radio][name='recurring_invoice[withholding_rate_per_mille]'][value='33'][checked]", count: 0
    assert_select "*", text: /자동\(만기일 기준\)/
    assert_select "*", text: /3\.3% 고정/
  end

  test "생성 — 세율 빈 값은 nil(자동)·33은 고정으로 저장되고 22은 422다 (Q57)" do
    post app_recurring_invoices_path, params: valid_params
    assert_response :see_other
    assert_nil RecurringInvoice.order(:id).last.withholding_rate_per_mille

    params = valid_params
    params[:recurring_invoice][:withholding_rate_per_mille] = "33"
    post app_recurring_invoices_path, params: params
    assert_response :see_other
    assert_equal 33, RecurringInvoice.order(:id).last.withholding_rate_per_mille

    assert_no_difference "RecurringInvoice.count" do
      params = valid_params
      params[:recurring_invoice][:withholding_rate_per_mille] = "22"
      post app_recurring_invoices_path, params: params
    end
    assert_response :unprocessable_entity
  end

  test "상세 — 세율 표시는 자동·고정·미적용 3종으로 나뉜다 (Q57)" do
    auto = RecurringInvoice.create!(
      user: @user, client: @client, day_of_month: 10, withholding_enabled: true,
      items_attributes: [ { name: "월정액", quantity: 1, unit_price: 100_000 } ]
    )
    get app_recurring_invoice_path(auto)
    assert_response :ok
    assert_includes response.body, "원천징수 적용(자동 — 만기일 기준)"

    fixed = RecurringInvoice.create!(
      user: @user, client: @client, day_of_month: 10, withholding_enabled: true,
      withholding_rate_per_mille: 33,
      items_attributes: [ { name: "월정액", quantity: 1, unit_price: 100_000 } ]
    )
    get app_recurring_invoice_path(fixed)
    assert_response :ok
    assert_includes response.body, "원천징수 적용(3.3% 고정)"

    off = RecurringInvoice.create!(
      user: @user, client: @client, day_of_month: 10, withholding_enabled: false,
      items_attributes: [ { name: "월정액", quantity: 1, unit_price: 100_000 } ]
    )
    get app_recurring_invoice_path(off)
    assert_response :ok
    assert_includes response.body, "원천징수 미적용"
  end
end
