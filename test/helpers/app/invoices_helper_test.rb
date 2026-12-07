require "test_helper"

# 청구서 상세 표현 헬퍼(App::InvoicesHelper — §7 27·25) 단위 테스트.
# ① 동일 수신번호 반복 거부(HTTP_400 + "동일 수신번호") 실패 문구 치환 및 재발송 가능 판정
# ② 최신 약속(this_week·date_selected) 기반 약속 트랙 일정 문구 조립.
class App::InvoicesHelperTest < ActionView::TestCase
  include App::BaseHelper
  include App::InvoicesHelper

  fixtures :users, :clients, :invoices

  test "동일 수신번호 반복 거부 실패는 솔라피 원문 대신 쉬운 안내 문구로 바꾼다 (§7 27)" do
    log = MessageLog.new(
      status: :failed,
      error_code: "HTTP_400",
      error_message: "짧은 시간 안에 동일 수신번호로 반복 발송되어 접수가 거부되었습니다."
    )

    assert message_log_same_number_rate_limited?(log)
    assert_equal "같은 번호로 간 안내가 많아 잠시 거부되었습니다. 잠시 뒤 다시 보내 주세요.",
                 message_log_failure_message(log)
  end

  test "일반 실패와 오류 메시지 없는 실패는 기존 문구 규칙을 유지한다 (§7 27)" do
    timeout_log = MessageLog.new(status: :failed, error_code: "TIMEOUT", error_message: "요청 시간 초과")
    blank_log = MessageLog.new(status: :failed, error_code: "HTTP_500", error_message: nil)

    assert_not message_log_same_number_rate_limited?(timeout_log)
    assert_equal "요청 시간 초과", message_log_failure_message(timeout_log)
    assert_equal "발송에 실패했습니다", message_log_failure_message(blank_log)
  end

  test "재발송 버튼은 동일 번호 거부로 실패한 활성 미수 청구의 채무자 향 단계에서만 참이다 (§7 27)" do
    invoice = invoices(:delta_issued)
    debtor_log = MessageLog.new(
      recipient_role: :debtor, status: :failed,
      error_code: "HTTP_400", error_message: "동일 수신번호 반복 발송 거부"
    )
    user_log = MessageLog.new(
      recipient_role: :user, status: :failed,
      error_code: "HTTP_400", error_message: "동일 수신번호 반복 발송 거부"
    )

    assert message_log_retryable?(
      debtor_log, invoice: invoice, cap_reached: false,
      manual_cap_reached: false, manual_template_key: "confirm_d1"
    )
    assert_not message_log_retryable?(
      user_log, invoice: invoice, cap_reached: false,
      manual_cap_reached: false, manual_template_key: "confirm_d1"
    )
    assert_not message_log_retryable?(
      debtor_log, invoice: invoices(:delta_paid), cap_reached: false,
      manual_cap_reached: false, manual_template_key: "confirm_d1"
    )
    assert_not message_log_retryable?(
      debtor_log, invoice: invoice, cap_reached: true,
      manual_cap_reached: false, manual_template_key: "confirm_d1"
    )
    assert_not message_log_retryable?(
      debtor_log, invoice: invoice, cap_reached: false,
      manual_cap_reached: true, manual_template_key: "confirm_d1"
    )
    assert_not message_log_retryable?(
      debtor_log, invoice: invoice, cap_reached: false,
      manual_cap_reached: false, manual_template_key: nil
    )
  end

  test "최신 약속(this_week·date_selected)이 있으면 약속일 전날·다음 날 일정을 반환한다 (PROMISE-3·§7 25)" do
    older = Promise.new(kind: :date_selected, promised_on: Date.new(2026, 11, 10))
    latest = Promise.new(kind: :date_selected, promised_on: Date.new(2026, 11, 20))
    inquiry = Promise.new(kind: :inquiry, memo: "문의")

    # 컨트롤러 정렬과 동일(최신 우선 배열) — 비-약속(inquiry)은 건너뛰고 최신 약속을 선택한다
    notice = promise_track_schedule_notice([ inquiry, latest, older ])
    assert_equal "다음 안내: 약속일 전날 안내(2026-11-19) · 약속일 다음 날 재요청(2026-11-21)", notice

    assert_nil promise_track_schedule_notice([ inquiry, Promise.new(kind: :refusal) ])
    assert_nil promise_track_schedule_notice([])
  end

  # ── T0 라벨 단일 출처 — 뱃지 라벨은 Invoice.status_label(모델 상수)과 같다(SEC-4 CSV 동일 출처) ──

  test "invoice_badge_spec의 라벨은 Invoice.status_label과 같다 (T0·INV-4)" do
    %w[draft issued viewed promised partially_paid paid voided].each do |status|
      invoice = Invoice.new(status: status, due_on: Date.current)
      spec = invoice_badge_spec(invoice)
      assert_equal Invoice.status_label(status), spec[0], "#{status} 뱃지 라벨 불일치"
    end
  end

  test "만기 경과 issued 계열은 연체 라벨·주황 톤으로 표시된다 (INV-4·DESIGN-2)" do
    invoice = Invoice.new(status: :issued, due_on: Date.current - 1.day)
    label, tone = invoice_badge_spec(invoice)
    assert_equal "연체", label
    assert tone.include?("orange"), "연체는 주황 톤이어야 한다"
  end
end
