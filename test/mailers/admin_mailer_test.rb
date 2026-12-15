require "test_helper"

# 운영 알림 메일(AdminMailer.operations_alert — Q52·Q53) 테스트.
# 제목·수신자·본문 줄 본(html·text 양쪽)을 검증한다. 수신자는 fixture의 owner 관리자.
class AdminMailerTest < ActionMailer::TestCase
  test "operations_alert — 제목·owner 수신자·lines 각 줄이 html·text 본문에 반영된다" do
    admin = admins(:ops)
    lines = [ "파트너 예치금 잔액: 100원", "발행 1건 원가: 121원", "확인 시각: 2026-12-15 09:00 KST" ]

    mail = AdminMailer.operations_alert(admin, subject: "[받을돈 관리자] 바로빌 예치금 부족 — 세금계산서 발행 결제 차단",
                                        lines: lines)

    assert_equal [ admin.email ], mail.to
    assert_equal "[받을돈 관리자] 바로빌 예치금 부족 — 세금계산서 발행 결제 차단", mail.subject
    lines.each do |line|
      assert_includes mail.html_part.body.to_s, line
      assert_includes mail.text_part.body.to_s, line
    end
    assert_emails(1) { mail.deliver_now }
  end
end
