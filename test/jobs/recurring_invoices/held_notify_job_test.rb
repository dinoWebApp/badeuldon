require "test_helper"
require_relative "../../test_helpers/fake_solapi_client"
require_relative "../../test_helpers/solapi_stubbing"

module RecurringInvoices
  # 첫 발행 보류 통보 잡 테스트(NOTI-3·Q42) — 재시도·흡수 선언(RateLimit 70초 Q38·모호 실패
  # ApiError 30초·RecordNotFound discard)과 "서비스만 호출" 계약(§4 의존 방향). 잡 계층엔
  # 주입점이 없으므로 with_solapi_client 방어선으로 래퍼 생성 경로를 가로챈다 — stub 없이
  # perform_now를 실행하면 test 환경에서도 실제 솔라피 API를 호출한다(절대 준수).
  class HeldNotifyJobTest < ActiveSupport::TestCase
    include ActiveJob::TestHelper
    include SolapiStubbing

    fixtures :users, :clients

    def setup
      @user = users(:gamma)
      @client = @user.clients.create!(name: "정기거래처", contact_name: "박담당",
                                      phone: "010-1234-5678")
      @schedule = RecurringInvoice.new(
        user: @user, client: @client, day_of_month: 10,
        tax_mode: :separate, withholding_enabled: true
      ).tap do |schedule|
        schedule.items.build(name: "월정액", quantity: 1, unit_price: 100_000)
        schedule.save!
        schedule.update!(next_issue_on: Date.new(2026, 11, 10))
      end
      @log = MessageLog.create!(
        user: @user, recurring_invoice: @schedule, recipient_role: :user,
        origin: :auto, template_key: "noti_recurring_held",
        status: :pending, variables: { "보류사유" => "한도 초과 보류" }
      )
      @fake = FakeSolapiClient.new
    end

    test "재시도·흡수 선언 — RateLimit·ApiError retry_on과 RecordNotFound discard_on이 있다 (Q38)" do
      handlers = HeldNotifyJob.rescue_handlers.map(&:first)
      assert_includes handlers, "Solapi::ApiError::RateLimit"
      assert_includes handlers, "Solapi::ApiError"
      assert_includes handlers, "ActiveRecord::RecordNotFound"
      # 대기 값(70초·30초)은 아래 재시도 enqueue 테스트에서 행동으로 검증한다
    end

    test "perform_now는 서비스를 통해 발송하고 이력을 sent로 갱신한다 (§4 — 잡은 서비스만 호출)" do
      travel_to(Time.zone.parse("2026-11-10 07:00")) do
        with_solapi_client(@fake) do
          HeldNotifyJob.perform_now(@log.id)
        end
      end

      assert_predicate @log.reload, :sent?
      assert_equal 1, @fake.calls.size
      assert_equal "noti_recurring_held", @fake.calls.sole[:template_key]
    end

    test "존재하지 않는 이력 id는 discard_on으로 흡수된다 (RecordNotFound)" do
      assert_nothing_raised do
        with_solapi_client(@fake) do
          HeldNotifyJob.perform_now(999_999_999)
        end
      end
      assert_empty @fake.calls
    end

    test "동일 번호 거부(RateLimit)는 70초 뒤 재시도로 enqueue한다 (Q38)" do
      failing = FakeSolapiClient.new(
        raise_on: { "noti_recurring_held" => Solapi::ApiError.new(
          status: 400, code: "HTTP_400", message: "동일 수신번호 제한 초과"
        ) }
      )

      travel_to(Time.zone.parse("2026-11-10 07:00:00")) do
        with_solapi_client(failing) do
          HeldNotifyJob.perform_now(@log.id)
        end

        retry_entry = enqueued_jobs.sole
        assert_equal "RecurringInvoices::HeldNotifyJob", retry_entry["job_class"]
        assert_equal({ "[Solapi::ApiError::RateLimit]" => 1 }, retry_entry["exception_executions"])
        delay = retry_entry[:at] - Time.current.to_f
        assert_operator delay, :>=, 70
        assert_operator delay, :<=, 81  # 70초 + 기본 jitter(최대 15%)
      end
      assert_equal 1, MessageLog.where(recurring_invoice_id: @schedule.id).count
    end

    test "모호 실패(ApiError 재상승)는 30초 뒤 재시도로 enqueue한다 (Q38)" do
      failing = FakeSolapiClient.new(
        raise_on: { "noti_recurring_held" => Solapi::ApiError.new(
          status: nil, code: "TIMEOUT", message: "read timeout"
        ) }
      )

      travel_to(Time.zone.parse("2026-11-10 07:00:00")) do
        with_solapi_client(failing) do
          HeldNotifyJob.perform_now(@log.id)
        end

        retry_entry = enqueued_jobs.sole
        assert_equal "RecurringInvoices::HeldNotifyJob", retry_entry["job_class"]
        assert_equal({ "[Solapi::ApiError]" => 1 }, retry_entry["exception_executions"])
        delay = retry_entry[:at] - Time.current.to_f
        assert_operator delay, :>=, 30
        assert_operator delay, :<=, 35  # 30초 + 기본 jitter(최대 15%)
      end
    end
  end
end
