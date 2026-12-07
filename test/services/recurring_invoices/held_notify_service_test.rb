require "test_helper"
require_relative "../../test_helpers/fake_solapi_client"
require_relative "../../test_helpers/solapi_stubbing"

module RecurringInvoices
  # 첫 발행 보류 통보 서비스 테스트(NOTI-3·§7 81 Q42) — 스케줄 대상 pending 이력의 발송·
  # 스킵 흡수(SCHEDULE_REMOVED·NO_PHONE·NO_TEMPLATE)·동일 번호 거부 승격(Q38)·모호 실패
  # 재상승·확정 실패 기록. 솔라피는 client: 주입 + with_solapi_client 이중 대역으로 실호출을
  # 차단한다(REM-10 — test 환경도 운영 credentials를 읽으므로 절대 준수).
  class HeldNotifyServiceTest < ActiveSupport::TestCase
    include SolapiStubbing

    fixtures :users, :clients

    def setup
      @user = users(:gamma) # 프로필 완료 — phone "010-9876-5432"
      @client = @user.clients.create!(name: "정기거래처", contact_name: "박담당",
                                      phone: "010-1234-5678")
      @schedule = create_schedule
      @log = MessageLog.create!(
        user: @user, recurring_invoice: @schedule, recipient_role: :user,
        origin: :auto, template_key: RecurringInvoices::HeldNotifyService::TEMPLATE_KEY,
        status: :pending, variables: { "보류사유" => "이번 달 발행 한도를 초과해 이번 달 발행을 보류했습니다" }
      )
      @fake = FakeSolapiClient.new
    end

    def create_schedule
      RecurringInvoice.new(
        user: @user, client: @client, day_of_month: 10,
        tax_mode: :separate, withholding_enabled: true
      ).tap do |schedule|
        schedule.items.build(name: "월정액", quantity: 1, unit_price: 100_000)
        schedule.save!
        schedule.update!(next_issue_on: Date.new(2026, 11, 10))
      end
    end

    def call_service(fake = @fake)
      with_solapi_client(fake) do
        HeldNotifyService.new(message_log_id: @log.id, client: fake).call
      end
    end

    test "정상 발송 — 이력이 sent로 갱신되고 스케줄 기준 변수로 대역을 호출한다 (P4·Q42)" do
      travel_to(Time.zone.parse("2026-11-10 07:00")) do
        assert_equal :sent, call_service
      end

      log = @log.reload
      assert_predicate log, :sent?
      assert log.sent_at.present?
      assert_equal @user.phone, log.phone
      assert_equal "msg_fake_1", log.provider_message_id
      assert_nil log.error_code
      assert_nil log.error_message
      assert_equal 1, @fake.calls.size
      call = @fake.calls.sole
      assert_equal "noti_recurring_held", call[:template_key]
      assert_equal @user.phone, call[:to]
      assert_equal({
        "거래처명" => "정기거래처",
        "보류사유" => "이번 달 발행 한도를 초과해 이번 달 발행을 보류했습니다",
        "url" => "badeuldon.kr/app/recurring_invoices/#{@schedule.id}"
      }, call[:variables])
      assert_equal call[:variables], log.variables
    end

    test "보류사유 변수는 이력에 없으면 스케줄 last_skip_reason으로 대체한다 (Q42)" do
      @log.update!(variables: nil)
      @schedule.update!(last_skip_reason: "직전 청구가 아직 입금되지 않아 이번 달 발행을 보류했습니다")

      call_service

      assert_equal "직전 청구가 아직 입금되지 않아 이번 달 발행을 보류했습니다",
                   @fake.calls.sole[:variables]["보류사유"]
    end

    test "이미 sent인 이력은 duplicate으로 종료하고 대역을 호출하지 않는다 (P4 멱등)" do
      @log.update!(status: :sent, sent_at: Time.current)

      assert_equal :duplicate, call_service
      assert_empty @fake.calls
      assert_equal 1, MessageLog.where(recurring_invoice_id: @schedule.id).count
    end

    test "스케줄이 삭제됐으면 skipped(SCHEDULE_REMOVED)로 흡수하고 호출하지 않는다 (P4)" do
      @schedule.destroy
      @log.reload # 외래 키 없음 — 이력은 남는다

      assert_equal :skipped, call_service
      assert_predicate @log.reload, :skipped?
      assert_equal "SCHEDULE_REMOVED", @log.error_code
      assert_nil @log.error_message
      assert_empty @fake.calls
    end

    test "회원 전화번호가 없으면 skipped(NO_PHONE)로 흡수하고 호출하지 않는다" do
      @user.update_column(:phone, nil)

      assert_equal :skipped, call_service
      assert_predicate @log.reload, :skipped?
      assert_equal "NO_PHONE", @log.error_code
      assert_nil @log.error_message
      assert_empty @fake.calls
    end

    test "템플릿 미등록(MISSING_TEMPLATE)은 skipped(NO_TEMPLATE)로 기록하고 정상 종료한다 (Q15 선례)" do
      failing = FakeSolapiClient.new(
        raise_on: { "noti_recurring_held" => Solapi::ApiError.new(
          status: nil, code: "MISSING_TEMPLATE", message: "등록되지 않은 템플릿"
        ) }
      )

      assert_equal :skipped, call_service(failing)
      assert_predicate @log.reload, :skipped?
      assert_equal "NO_TEMPLATE", @log.error_code
      assert_equal "등록되지 않은 템플릿", @log.error_message
      assert_equal 1, failing.calls.size # 시도 자체는 기록된다(호출이 먼저 일어남)
    end

    test "동일 번호 거부(rate_limited?)는 failed 기록 후 RateLimit으로 재상승하고 재시도로 같은 행이 sent가 된다 (Q38)" do
      failing = FakeSolapiClient.new(
        raise_on: { "noti_recurring_held" => Solapi::ApiError.new(
          status: 400, code: "HTTP_400", message: "동일 수신번호 제한 초과"
        ) }
      )

      travel_to(Time.zone.parse("2026-11-10 07:00")) do
        assert_raises(Solapi::ApiError::RateLimit) { call_service(failing) }
      end
      log = @log.reload
      assert_predicate log, :failed?
      assert_equal "HTTP_400", log.error_code
      assert_equal 1, MessageLog.where(recurring_invoice_id: @schedule.id).count

      # 재시도(성공 대역) — 같은 행이 갱신돼 sent·오류 필드가 비운다(§7 65 선례)
      travel_to(Time.zone.parse("2026-11-10 07:02")) do
        assert_equal :sent, call_service
      end
      log = @log.reload
      assert_predicate log, :sent?
      assert_nil log.error_code
      assert_nil log.error_message
      assert_equal 1, MessageLog.where(recurring_invoice_id: @schedule.id).count
    end

    test "확정 실패(retryable? false — HTTP_400 거부 아님)는 failed 기록 후 재상승 없이 :failed다" do
      failing = FakeSolapiClient.new(
        raise_on: { "noti_recurring_held" => Solapi::ApiError.new(
          status: 400, code: "HTTP_400", message: "잘못된 요청 파라미터"
        ) }
      )

      assert_nothing_raised do
        assert_equal :failed, call_service(failing)
      end
      log = @log.reload
      assert_predicate log, :failed?
      assert_equal "HTTP_400", log.error_code
      assert_equal @user.phone, log.phone
    end

    test "모호 실패(TIMEOUT — retryable? true)는 failed 기록 후 ApiError를 재상승하고 재시도로 같은 행이 sent가 된다" do
      failing = FakeSolapiClient.new(
        raise_on: { "noti_recurring_held" => Solapi::ApiError.new(
          status: nil, code: "TIMEOUT", message: "read timeout"
        ) }
      )

      travel_to(Time.zone.parse("2026-11-10 07:00")) do
        assert_raises(Solapi::ApiError) { call_service(failing) }
      end
      log = @log.reload
      assert_predicate log, :failed?
      assert_equal "TIMEOUT", log.error_code
      assert_equal 1, MessageLog.where(recurring_invoice_id: @schedule.id).count

      travel_to(Time.zone.parse("2026-11-10 07:01")) do
        assert_equal :sent, call_service
      end
      log = @log.reload
      assert_predicate log, :sent?
      assert_nil log.error_code
      assert_nil log.error_message
      assert_equal "msg_fake_1", log.provider_message_id
      assert_equal 1, MessageLog.where(recurring_invoice_id: @schedule.id).count
    end
  end
end
