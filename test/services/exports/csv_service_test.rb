require "test_helper"

# SEC-4 — Exports::CsvService 단위 테스트. 소유권 스코프·UTF-8 BOM·헤더·열 값·
# 최신순(id 내림차순 — 리뷰 결함 수정 회귀)·발송 이력 최소 수집(SEC-3)을 검증한다.
# 외부 발송 경로 없음 — MessageLog 행은 직접 생성한다(잡 실행 금지).
class Exports::CsvServiceTest < ActiveSupport::TestCase
  fixtures :users, :clients, :invoices

  setup do
    @user = users(:delta)
    @client = clients(:delta_main)
  end

  test "KINDS 밖 kind는 UnknownKind를 raise한다 (SEC-4)" do
    Exports::CsvService::KINDS   # 서비스 파일 로드(autoload) — UnknownKind는 Exports 모듈에 정의됨
    assert_raises(Exports::UnknownKind) { Exports::CsvService.call(user: @user, kind: "nope") }
    assert_raises(Exports::UnknownKind) { Exports::CsvService.call(user: @user, kind: "") }
    assert_equal %w[invoices payments message_logs], Exports::CsvService::KINDS
  end

  test "invoices.csv — BOM·헤더·날짜 형식·상태 라벨(연체·대기 중)·최신순 정렬 (SEC-4)" do
    travel_to(Time.zone.parse("2026-10-12 09:00")) do
      invoice = create_delta_invoice(issue_number: "BD-NEW-001", status: :issued)

      body = Exports::CsvService.call(user: @user, kind: "invoices")
      rows = parse_csv(body)

      assert body.start_with?("\uFEFF"), "본문은 UTF-8 BOM으로 시작해야 한다"
      assert_equal Exports::CsvService.invoices_headers, rows.first
      assert_equal [ "청구번호", "상태", "거래처명", "발행일", "만기일", "공급가액", "부가세",
                     "원천징수액", "청구 총액", "입금 합계", "잔액" ], rows.first
      # 최신순 — 가장 최근 생성(id 최대) 청구가 첫 데이터 행
      assert_equal "BD-NEW-001", rows.second[0], "첫 데이터 행은 최신 청구(id 내림차순)여야 한다"
      # 열 값 — 발행일·만기일은 %Y-%m-%d, 금액·잔액
      new_row = rows.second
      assert_equal invoice.issued_at.in_time_zone("Seoul").strftime("%Y-%m-%d"), new_row[3]
      assert_equal invoice.due_on.strftime("%Y-%m-%d"), new_row[4]
      assert_equal "50000", new_row[5]
      assert_equal invoice.total_amount.to_s, new_row[8]
      assert_equal "0", new_row[9]   # 입금 없음 → 입금 합계 0
      assert_equal invoice.total_amount.to_s, new_row[10]
      # 상태 라벨 — issued 계열이 만기 경과 시 연체(delta_overdue·delta_issued), 미경과는 대기 중
      overdue_idx = rows.index { |row| row[0] == "BD-20260801-001" }
      assert_equal "연체", rows[overdue_idx][1]
      issued_idx = rows.index { |row| row[0] == "BD-20260901-001" }
      assert_equal "연체", rows[issued_idx][1], "만기 경과 issued 청구는 연체로 표기된다(Invoice#overdue?)"
      due_soon_idx = rows.index { |row| row[0] == "BD-20261001-001" }
      assert_equal "대기 중", rows[due_soon_idx][1]
    end
  end

  test "invoices.csv — 입금 합계는 그 청구의 입금 합계와 같고 잔액은 차감 값이다 (PAY-2)" do
    travel_to(Time.zone.parse("2026-10-12 09:00")) do
      invoice = create_delta_invoice(issue_number: "BD-PAY-SUM-001", status: :issued)
      Payment.create!(invoice: invoice, amount: 10_000, paid_on: Date.current, note: "1차 입금")
      Payment.create!(invoice: invoice, amount: 15_000, paid_on: Date.current, note: "2차 입금")

      rows = parse_csv(Exports::CsvService.call(user: @user, kind: "invoices"))
      row = rows.find { |r| r[0] == "BD-PAY-SUM-001" }
      assert_equal "25000", row[9], "입금 합계는 2건 입금의 합이어야 한다"
      assert_equal "30000", row[10], "잔액은 총액 − 입금 합계여야 한다"
    end
  end

  test "payments.csv — 열 값·최신순 정렬·거래처명 파생 (SEC-4)" do
    travel_to(Time.zone.parse("2026-10-12 09:00")) do
      invoice = create_delta_invoice(issue_number: "BD-PAY-CSV-001", status: :issued)
      older = Payment.create!(invoice: invoice, amount: 5_000, paid_on: 2.days.ago.to_date, note: "먼저 입금")
      newer = Payment.create!(invoice: invoice, amount: 7_000, paid_on: Date.current, note: "=1+1 수식 비고")

      rows = parse_csv(Exports::CsvService.call(user: @user, kind: "payments"))
      assert_equal Exports::CsvService.payments_headers, rows.first
      # 최신순 — 마지막 생성 입금이 첫 데이터 행
      assert_equal newer.amount.to_s, rows.second[3]
      assert_equal older.amount.to_s, rows.third[3]
      newer_row = rows.second
      assert_equal Date.current.strftime("%Y-%m-%d"), newer_row[0]
      assert_equal "BD-PAY-CSV-001", newer_row[1]
      assert_equal @client.name, newer_row[2]
      assert_equal "=1+1 수식 비고", newer_row[4], "비고는 가공 없이 그대로 출력된다(수식 주입 선행 ' 미부착 판정)"
      assert_equal newer.created_at.in_time_zone("Seoul").strftime("%Y-%m-%d %H:%M"), newer_row[5]
    end
  end

  test "거래처명·비고가 수식 의심 문자로 시작해도 선행 ' 없이 그대로 출력된다 (동작 기록)" do
    travel_to(Time.zone.parse("2026-10-12 09:00")) do
      tricky_client = Client.create!(user: @user, name: "=cmd|' /c calc'!A0", contact_name: "공격자",
                                     phone: "010-9999-9999")
      invoice = Invoice.create!(
        user: @user, client: tricky_client, status: :issued, issue_number: "BD-TRICKY-001",
        due_on: 5.days.from_now.to_date, tax_mode: :separate, withholding_enabled: false,
        issuer_display_name: "테스트발행자", bank_name: "신한은행", account_number: "110-234-567890",
        account_holder: "김델타", subtotal: 50_000, tax_amount: 5_000, withholding_amount: 0,
        total_amount: 55_000, net_amount: 55_000, token: SecureRandom.urlsafe_base64(43),
        token_expires_at: 35.days.from_now.end_of_day, issued_at: Time.current,
        items_attributes: { "0" => { description: "품목", quantity: "1", unit_price: "50000" } }
      )
      Payment.create!(invoice: invoice, amount: 1_000, paid_on: Date.current, note: "+8571113534")

      invoice_rows = parse_csv(Exports::CsvService.call(user: @user, kind: "invoices"))
      row = invoice_rows.find { |r| r[0] == "BD-TRICKY-001" }
      assert_equal "=cmd|' /c calc'!A0", row[2], "거래처명은 가공 없이 그대로 출력된다"

      payment_rows = parse_csv(Exports::CsvService.call(user: @user, kind: "payments"))
      assert_equal "+8571113534", payment_rows.second[4], "비고도 선행 ' 없이 그대로 출력된다"
    end
  end

  test "message_logs.csv — 전화번호·변수·접수 번호 미포함·사유 규칙·KST 시각·최신순 (SEC-3·SEC-4)" do
    travel_to(Time.zone.parse("2026-10-12 09:00")) do
      invoice = create_delta_invoice(issue_number: "BD-LOG-CSV-001", status: :issued)
      sent = MessageLog.create!(user: @user, invoice: invoice, template_key: "issue_notice",
                                recipient_role: :debtor, origin: :auto, status: :sent,
                                phone: "010-5555-9999", variables: { amount: "55,000원" }.to_json,
                                provider_message_id: "SOLAPI-SECRET-123",
                                scheduled_at: Time.zone.parse("2026-10-12 08:00"),
                                sent_at: Time.zone.parse("2026-10-12 08:00:20"))
      failed = MessageLog.create!(user: @user, invoice: invoice, template_key: "final_d14",
                                  recipient_role: :debtor, origin: :auto, status: :failed,
                                  error_code: "ERR503", phone: "010-5555-9999",
                                  scheduled_at: Time.zone.parse("2026-10-12 08:30"), sent_at: nil)
      skipped = MessageLog.create!(user: @user, invoice: invoice, template_key: "confirm_d1",
                                   recipient_role: :debtor, origin: :manual, status: :skipped,
                                   error_code: "REFUSED", phone: "010-5555-9999",
                                   scheduled_at: Time.zone.parse("2026-10-12 08:45"), sent_at: nil)

      body = Exports::CsvService.call(user: @user, kind: "message_logs")
      rows = parse_csv(body)
      assert_equal Exports::CsvService.message_logs_headers, rows.first
      # SEC-3 최소 수집 — 수신 전화번호·변수값·솔라피 접수 번호는 내보내지 않는다
      assert_not_includes body, "010-5555-9999"
      assert_not_includes body, "SOLAPI-SECRET-123"
      assert_not_includes body, "55,000원"
      # 최신순 — 마지막 생성(skipped)이 첫 데이터 행
      assert_equal "제외", rows.second[7]
      # 사유 규칙 — skipped → 한국어 사유, failed → 발송 실패(코드), sent → 빈 값
      assert_equal MessageLog.skip_reason_label("REFUSED"), rows.second[8]
      failed_row = rows.find { |r| r[4] == "최종 안내(만기 14일 후)" }
      assert_equal "발송 실패(ERR503)", failed_row[8]
      sent_row = rows.find { |r| r[4] == "발행 안내" }
      assert_equal "", sent_row[8]
      assert_equal "발송됨", sent_row[7]
      # KST 시각 — UTC 저장값이 KST로 표기된다(08:00 KST = 23:00 전일 UTC)
      assert_equal "2026-10-12 08:00", sent_row[0]
      assert_equal "2026-10-12 08:00", sent_row[1]
      assert_equal "BD-LOG-CSV-001", sent_row[2]
      assert_equal @client.name, sent_row[3]
      assert_equal "거래처", sent_row[5]
      assert_equal "자동", sent_row[6]
      skipped_row = rows.second
      assert_equal "직접", skipped_row[6]
      # 로컬 변수 참조 유지(sent·failed·skipped 생성 확인) — 소유권 스코프는 @user 전용
      assert_equal sent.user, @user
      assert_equal failed.user, @user
      assert_equal skipped.user, @user
    end
  end

  private

  def create_delta_invoice(issue_number:, status:)
    Invoice.create!(
      user: @user, client: @client, status: status, issue_number: issue_number,
      due_on: 5.days.from_now.to_date, tax_mode: :separate, withholding_enabled: false,
      issuer_display_name: "테스트발행자", bank_name: "신한은행", account_number: "110-234-567890",
      account_holder: "김델타", subtotal: 50_000, tax_amount: 5_000, withholding_amount: 0,
      total_amount: 55_000, net_amount: 55_000, token: SecureRandom.urlsafe_base64(43),
      token_expires_at: 35.days.from_now.end_of_day, issued_at: Time.current,
      items_attributes: { "0" => { description: "품목", quantity: "1", unit_price: "50000" } }
    )
  end

  def parse_csv(body)
    CSV.parse(body.delete_prefix("\uFEFF"))
  end
end
