require "application_system_test_case"

# AUTH-1.6 — travel_to 안에서 로그인해도 세션이 유지된다(2026-12-09 원격 CI 빨강의 회귀 방지).
# 세션 쿠키 만료는 로그인 응답 시각 + 30일(Authentication::SESSION_COOKIE_MAX_AGE)로 찍히고 브라우저는
# 실제 시계로 그 값을 판정한다. 그래서 여행 시각 + 30일이 실제 시각보다 과거가 되는 날(고정 travel 날짜로
# 로그인하는 시스템 테스트 6파일 14곳이 각각 그날에 해당)엔 로그인 직후 브라우저가 쿠키를 버려 다음 화면이
# 로그인 화면으로 되돌아간다. log_in_as는 제출 동안만 실제 시계를 쓰므로 60일 전으로 여행한 뒤 로그인해도
# 로그인 상태가 남아야 한다. 실제 날짜와 무관하게 항상 "만료가 과거"인 조건을 만들므로, 헬퍼가 여행 시각
# 그대로 제출하면 다른 테스트들의 폭탄 날짜를 기다리지 않고 여기서 바로 실패한다.
class SessionLoginDuringTimeTravelTest < ApplicationSystemTestCase
  fixtures :users, :clients, :invoices, :invoice_items, :subscriptions, :payment_passes

  test "60일 전으로 시계를 옮긴 뒤 로그인하면 다음 화면도 로그인 상태다 (AUTH-1.6)" do
    traveled = 60.days.ago.midday
    travel_to(traveled) do
      log_in_as users(:gamma)

      assert_current_path app_root_path
      visit app_invoices_path
      assert_current_path app_invoices_path
      assert_equal traveled, Time.current, "로그인 뒤 시계는 여행 시각으로 돌아와야 한다"
    end
  end
end
