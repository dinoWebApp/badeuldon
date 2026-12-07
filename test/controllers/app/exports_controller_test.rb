require "test_helper"

# SEC-4 — 데이터 내보내기(회원별 CSV): GET /app/exports/{invoices,payments,message_logs}.csv
# 인증·프로필 완료 가드(App::BaseController)·소유권 격리·알 수 없는 kind 404를 검증한다.
# CSV 본문 상세(헤더·정렬·열 값)는 Exports::CsvServiceTest 단위 테스트가 담당한다.
class App::ExportsControllerTest < ActionDispatch::IntegrationTest
  fixtures :users, :clients, :invoices

  test "비로그인 내보내기 요청은 로그인 화면으로 리다이렉트된다 (인증 가드)" do
    get app_export_path(:invoices, format: "csv")
    assert_response :redirect
    assert_redirected_to new_session_path
  end

  test "프로필 미완료 회원의 내보내기 요청은 프로필 설정으로 리다이렉트된다 (기존 가드 유지)" do
    sign_in_as users(:alpha)   # alpha — 프로필 미완료(AUTH-1.3)
    get app_export_path(:invoices, format: "csv")
    assert_response :redirect
    assert_redirected_to edit_app_profile_path
  end

  test "프로필 완료 회원이 invoices.csv를 내려받으면 200·text/csv·UTF-8 BOM 본문이다 (SEC-4)" do
    sign_in_as users(:delta)
    get app_export_path(:invoices, format: "csv")
    assert_response :success
    assert_match(%r{text/csv}, response.headers["Content-Type"])
    assert response.body.start_with?("\uFEFF"), "CSV 본문은 UTF-8 BOM으로 시작해야 한다"
    # Content-Disposition — 다운로드용 attachment와 파일명 규약
    assert_match(/attachment/, response.headers["Content-Disposition"])
    assert_match(/badeuldon-invoices-\d{8}\.csv/, response.headers["Content-Disposition"])
    # 본인 청구번호 포함
    assert_includes response.body, "BD-20260901-001"
  end

  test "다른 회원의 청구·입금·발송 이력은 내 CSV에 포함되지 않는다 (소유권 격리)" do
    # gamma(프로필 완료) 소유 데이터를 만들고 delta로 내려받아 미포함을 확인한다
    gamma = users(:gamma)
    client = Client.create!(user: gamma, name: "감마전용거래처", contact_name: "감마담당",
                            phone: "010-0000-0000", email: "gamma-only@example.com")
    invoice = Invoice.create!(
      user: gamma, client: client, status: :issued, issue_number: "BD-GAMMA-001",
      due_on: 5.days.from_now.to_date, tax_mode: :separate, withholding_enabled: false,
      issuer_display_name: "감마발행자", bank_name: "국민은행", account_number: "123-45-678901",
      account_holder: "김감마", subtotal: 50_000, tax_amount: 5_000, withholding_amount: 0,
      total_amount: 55_000, net_amount: 55_000, token: SecureRandom.urlsafe_base64(43),
      token_expires_at: 35.days.from_now.end_of_day, issued_at: Time.current,
      items_attributes: { "0" => { description: "품목", quantity: "1", unit_price: "50000" } }
    )
    Payment.create!(invoice: invoice, amount: 10_000, paid_on: Date.current)
    MessageLog.create!(user: gamma, invoice: invoice, template_key: "issue_notice",
                       recipient_role: :debtor, origin: :auto, status: :sent,
                       phone: "010-0000-0000", scheduled_at: 1.hour.ago, sent_at: 30.minutes.ago)

    sign_in_as users(:delta)
    %w[invoices payments message_logs].each do |kind|
      get app_export_path(kind, format: "csv")
      assert_response :success
      assert_not_includes response.body, "BD-GAMMA-001", "#{kind}.csv에 타 회원 청구번호가 포함되었다"
      assert_not_includes response.body, "감마전용거래처", "#{kind}.csv에 타 회원 거래처명이 포함되었다"
    end
  end

  test "알 수 없는 kind는 404를 반환한다" do
    sign_in_as users(:delta)
    get app_export_path("nope", format: "csv")
    assert_response :not_found
  end
end
