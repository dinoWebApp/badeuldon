require "test_helper"

module Reminders
  class PrenoticeJobTest < ActiveSupport::TestCase
    include ActiveJob::TestHelper

    def with_prenotice_service(stub_service)
      original = Reminders::PrenoticeService.method(:new)
      Reminders::PrenoticeService.define_singleton_method(:new) { |*| stub_service }
      yield
    ensure
      Reminders::PrenoticeService.define_singleton_method(:new, original)
    end

    test "PartialFailureError 발생 시 5분 뒤 재시도로 enqueue한다 (Q38)" do
      failing_service = Object.new
      failing_service.define_singleton_method(:call) do
        raise Reminders::PrenoticeService::PartialFailureError, "1건 실패"
      end

      travel_to(Time.zone.parse("2026-11-10 09:00:00")) do
        with_prenotice_service(failing_service) do
          PrenoticeJob.perform_now
        end

        retry_entry = enqueued_jobs.sole
        assert_equal "Reminders::PrenoticeJob", retry_entry["job_class"]
        delay = retry_entry[:at] - Time.current.to_f
        assert_operator delay, :>=, 300
        assert_operator delay, :<=, 346  # 5분 + 기본 jitter(최대 15%)
      end
    end

    test "Solapi::ApiError 발생 시 5분 뒤 재시도로 enqueue한다 (Q38)" do
      failing_service = Object.new
      failing_service.define_singleton_method(:call) do
        raise Solapi::ApiError.new(status: nil, code: "TIMEOUT", message: "read timeout")
      end

      travel_to(Time.zone.parse("2026-11-10 09:00:00")) do
        with_prenotice_service(failing_service) do
          PrenoticeJob.perform_now
        end

        retry_entry = enqueued_jobs.sole
        assert_equal "Reminders::PrenoticeJob", retry_entry["job_class"]
        delay = retry_entry[:at] - Time.current.to_f
        assert_operator delay, :>=, 300
        assert_operator delay, :<=, 346
      end
    end
  end
end
