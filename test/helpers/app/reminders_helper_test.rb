require "test_helper"

# 알림톡 템플릿 라벨 헬퍼(App::RemindersHelper — REM-6) 단위 테스트 — Q43 묶음 템플릿 라벨 회귀.
class App::RemindersHelperTest < ActionView::TestCase
  include App::RemindersHelper

  test "묶음 템플릿 noti_due_soon_group은 「만기 임박 알림(묶음)」 라벨을 반환한다 (Q43·REM-6)" do
    assert_equal "만기 임박 알림(묶음)", message_template_label("noti_due_soon_group")
  end

  test "기존 청구별 만기 임박 라벨은 유지되고 미지 키는 원문 폴백이다 (REM-6)" do
    assert_equal "만기 임박 알림", message_template_label("noti_due_soon")
    assert_equal "unknown_key", message_template_label("unknown_key")
  end
end
