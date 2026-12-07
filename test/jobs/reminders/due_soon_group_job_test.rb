require "test_helper"
require_relative "../../test_helpers/fake_solapi_client"
require_relative "../../test_helpers/reminder_factories"
require_relative "../../test_helpers/solapi_stubbing"

module Reminders
  # 만기 임박 묶음 알림 발송 잡(NOTI-1·Q43) — 잡 계층 계약 검증. 잡은 서비스만 호출하고(§4),
  # 같은 번호 거부(RateLimit)는 70초, 모호 실패(TIMEOUT)는 30초 뒤 재시도한다(Q38 —
  # retry_on은 아래(나중) 선언이 먼저 매칭되므로 RateLimit이 70초로 나가는 것을 동작으로
  # 확인한다 — deliver_job.rb와 같은 배치). 잡 계층엔 주입점이 없으므로 with_solapi_client
  # 방어선으로 래퍼 생성 경로를 가로챈다 — stub 없이 perform_now를 실행하면 실제 솔라피
  # API를 호출한다(절대 준수).
  class DueSoonGroupJobTest < ActiveSupport::TestCase
    include ActiveJob::TestHelper
    include ReminderFactories
    include SolapiStubbing

    fixtures :users, :clients, :invoices, :subscriptions, :payment_passes

    SCHEDULED_ISO = Time.zone.local(2026, 11, 10, 9, 0).iso8601

    def setup
      @fake = FakeSolapiClient.new(template_ids: { "noti_due_soon_group" => "KA_TEST_GROUP" })
    end

    def create_pair
      [ create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                due_on: Date.new(2026, 11, 10)),
        create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                due_on: Date.new(2026, 11, 10)) ]
    end

    test "동일 번호 거부(RateLimit)는 70초 뒤 재시도로 enqueue한다 (Q38·Q43)" do
      invoice_ids = create_pair.map(&:id)
      flaky = FakeSolapiClient.new(
        template_ids: { "noti_due_soon_group" => "KA_TEST_GROUP" },
        raise_on: { "noti_due_soon_group" => Solapi::ApiError.new(status: 400, code: "HTTP_400",
                                                                  message: "동일 수신번호 제한 초과") }
      )

      travel_to(Time.zone.parse("2026-11-10 09:00:00")) do
        with_solapi_client(flaky) do
          DueSoonGroupJob.perform_now(invoice_ids, SCHEDULED_ISO)
        end

        retry_entry = enqueued_jobs.sole
        assert_equal "Reminders::DueSoonGroupJob", retry_entry["job_class"]
        assert_equal({ "[Solapi::ApiError::RateLimit]" => 1 }, retry_entry["exception_executions"])
        delay = retry_entry[:at] - Time.current.to_f
        assert_operator delay, :>=, 70                                # 30초가 아니라 70초 — 선언 순서 회귀 감지
        assert_operator delay, :<=, 81  # 70초 + 기본 jitter(최대 15%)
      end
    end

    test "모호 실패(TIMEOUT)는 30초 뒤 재시도로 enqueue한다 (Q38·Q43)" do
      invoice_ids = create_pair.map(&:id)
      ambiguous = FakeSolapiClient.new(
        template_ids: { "noti_due_soon_group" => "KA_TEST_GROUP" },
        raise_on: { "noti_due_soon_group" => Solapi::ApiError.new(status: nil, code: "TIMEOUT",
                                                                  message: "read timeout") }
      )

      travel_to(Time.zone.parse("2026-11-10 09:00:00")) do
        with_solapi_client(ambiguous) do
          DueSoonGroupJob.perform_now(invoice_ids, SCHEDULED_ISO)
        end

        retry_entry = enqueued_jobs.sole
        assert_equal "Reminders::DueSoonGroupJob", retry_entry["job_class"]
        assert_equal({ "[Solapi::ApiError]" => 1 }, retry_entry["exception_executions"])
        delay = retry_entry[:at] - Time.current.to_f
        assert_operator delay, :>=, 30
        assert_operator delay, :<=, 35  # 30초 + 기본 jitter(최대 15%)
      end
    end

    test "존재하지 않는 청구만 담은 실행은 discard_on으로 흡수되고 발송 호출이 없다 (RecordNotFound)" do
      assert_nothing_raised do
        with_solapi_client(@fake) do
          DueSoonGroupJob.perform_now([ 999_999_999 ], SCHEDULED_ISO)
        end
      end
      assert_empty @fake.calls
    end

    test "스칼라 인자(청구 id 배열·ISO8601 예정 시각)로 서비스를 호출해 발송한다 (§11.2 잡 인자 규약)" do
      invoice_ids = create_pair.map(&:id)

      travel_to(Time.zone.parse("2026-11-10 09:00:00")) do
        with_solapi_client(@fake) do
          DueSoonGroupJob.perform_now(invoice_ids, SCHEDULED_ISO)
        end
      end

      log = MessageLog.where(invoice_id: invoice_ids.min, template_key: "noti_due_soon_group",
                             recipient_role: :user).sole
      assert_predicate log, :sent?
      assert_equal Time.zone.local(2026, 11, 10, 9, 0), log.scheduled_at   # ISO8601 파싱 유지
      assert_equal 1, @fake.calls.size
    end
  end
end
