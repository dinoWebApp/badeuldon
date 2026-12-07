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

  # ── T0 라벨 단일 출처 — 헬퍼는 MessageLog 모델 상수에 위임한다(SEC-4 CSV와 동일 출처) ──

  test "message_template_label은 MessageLog.template_label과 같다 (T0)" do
    MessageLog::TEMPLATE_LABELS.each_key do |key|
      assert_equal MessageLog.template_label(key), message_template_label(key), "#{key} 라벨 불일치"
    end
  end

  test "message_log_status_badge는 STATUS_LABELS 라벨로 배지를 렌더한다 (T0·REM-6)" do
    log = MessageLog.new(template_key: "issue_notice")
    MessageLog::STATUS_LABELS.each do |status, label|
      log.status = status
      badge = message_log_status_badge(log)
      assert_includes badge, label, "#{status} 배지에 라벨 '#{label}'이 없다"
    end
  end
end
