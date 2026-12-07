require "test_helper"
require_relative "../../test_helpers/fake_solapi_client"
require_relative "../../test_helpers/solapi_stubbing"
require_relative "../../test_helpers/reminder_factories"

# NOTI-2 주간 다이제스트 잡(Q44 — 2026-12-07 확정) 테스트 — 발행 이력 없는 회원 조기 스킵,
# 개별 사용자 같은 번호 거부(RateLimit)는 세고 나머지를 모두 처리한 뒤 루프 종료 시 1회
# 재상승(retry_on 대상), retry_on 선언(70초·4회 — Q38), 주 단위 멱등 재실행(:duplicate —
# 이미 보낸 사용자는 재호출 없음). 솔라피 실호출 금지 — 반드시 with_solapi_client 대역 안에서
# perform_now 한다(REM-10·AGENTS.md 테스트 안전 규칙).
class Noti::WeeklyDigestJobTest < ActionDispatch::IntegrationTest
  include SolapiStubbing
  include ReminderFactories

  fixtures :users, :clients

  RATE_LIMIT = Solapi::ApiError.new(status: 400, code: "HTTP_400",
                                    message: "동일 수신번호로 인해 발송이 거부되었습니다").freeze

  # 특정 수신번호 1명만 같은 번호 거부를 일으키는 대역 — 나머지 사용자는 정상 경로로 처리된다.
  class SelectiveRateLimitClient < FakeSolapiClient
    def initialize(target_phone:)
      super()
      @target_phone = target_phone
    end

    def send_alimtalk(template_key:, to:, variables: {})
      raise RATE_LIMIT if to.to_s == @target_phone

      super
    end
  end

  # 2026-11-16 = 월요일(TIME-1 KST) — Q44 발송 시각(월요일 09:30)과 동일 조건.
  def digest_monday
    Time.zone.parse("2026-11-16 09:30")
  end

  def period_start
    digest_monday.beginning_of_week - 7.days
  end

  def create_issued_invoice_for(user)
    client = user.clients.first || user.clients.create!(name: "잡테스트거래처", contact_name: "이담당",
                                                        phone: "010-9999-0000")
    invoice = create_reminder_invoice(user: user, client: client,
                                      due_on: Date.new(2026, 11, 20), with_link: false)
    invoice.update_columns(issued_at: digest_monday - 3.days)
    invoice
  end

  def digest_log(user)
    MessageLog.find_by(user_id: user.id, template_key: "noti2_weekly_digest",
                       scheduled_at: period_start)
  end

  test "발행 이력 없는 회원은 잡 대상 중 조기 스킵되고 이력이 남지 않는다 (Q44)" do
    fake = FakeSolapiClient.new(raise_on: {
      "noti2_weekly_digest" => Solapi::ApiError.new(status: 400, code: "MISSING_TEMPLATE",
                                                    message: "템플릿을 찾을 수 없습니다")
    })
    travel_to(digest_monday) do
      with_solapi_client(fake) do
        Noti::WeeklyDigestJob.perform_now
      end

      # gamma·epsilon은 발행 청구서 0건 — 이력 미생성, delta만 NO_TEMPLATE 기록된다
      assert_nil digest_log(users(:gamma))
      assert_nil digest_log(users(:epsilon))
      assert_predicate digest_log(users(:delta)), :skipped?
      assert_equal "NO_TEMPLATE", digest_log(users(:delta)).error_code
      assert_empty fake.successful_calls
    end
  end

  test "한 명이 같은 번호 거부되면 나머지를 모두 처리하고 70초 뒤 재시도를 예약한다 (Q44)" do
    travel_to(digest_monday) do
      create_issued_invoice_for(users(:epsilon))          # 거부 대상 외 유효 사용자(epsilon)
      fake = SelectiveRateLimitClient.new(target_phone: users(:delta).phone)

      error = nil
      # retry_on은 예외를 삼키고 재시도를 예약하므로 — perform_now의 결과는 "재시도 enqueue"로
      # 단정한다(Q44 — 거부는 삼키지 않고 70초 뒤 잡 재시도로 넘어간다).
      with_solapi_client(fake) do
        assert_enqueued_with(job: Noti::WeeklyDigestJob) do
          Noti::WeeklyDigestJob.perform_now
        end
      end
      retry_at = ActiveJob::Base.queue_adapter.enqueued_jobs.last[:at]
      assert_not_nil retry_at
      assert_operator retry_at, :>, digest_monday.to_f, "재시도는 70초 뒤로 예약돼야 한다"

      # 거부된 delta는 failed 기록(재시도 대상), epsilon은 정상 발송 처리됐다
      assert_predicate digest_log(users(:delta)), :failed?
      assert_predicate digest_log(users(:epsilon)), :sent?
    end
  end

  test "retry_on이 Solapi::ApiError::RateLimit·70초·4회로 선언돼 있다 (Q38·Q44)" do
    source = File.read(Rails.root.join("app/jobs/noti/weekly_digest_job.rb"))
    assert_match(
      /retry_on Solapi::ApiError::RateLimit, wait: 70\.seconds, attempts: 4/,
      source, "Q44 — 같은 번호 거부 재시도 선언(wait 70초·4회)이 잡에 필요하다"
    )
    assert_includes Noti::WeeklyDigestJob.rescue_handlers.map(&:first), "Solapi::ApiError::RateLimit"
  end

  test "재실행에서 이미 보낸 사용자는 duplicate로 흡수되고 발송 호출이 없다 (SEC-5·Q44)" do
    no_template = Solapi::ApiError.new(status: 400, code: "MISSING_TEMPLATE",
                                       message: "템플릿을 찾을 수 없습니다")
    travel_to(digest_monday) do
      with_solapi_client(FakeSolapiClient.new(raise_on: { "noti2_weekly_digest" => no_template })) do
        Noti::WeeklyDigestJob.perform_now
      end
      first_log_ids = MessageLog.where(template_key: "noti2_weekly_digest").pluck(:id)

      fake2 = FakeSolapiClient.new(raise_on: { "noti2_weekly_digest" => no_template })
      with_solapi_client(fake2) do
        Noti::WeeklyDigestJob.perform_now
      end

      assert_equal first_log_ids.sort, MessageLog.where(template_key: "noti2_weekly_digest")
                                                 .pluck(:id).sort     # 이력 누적 없음
      assert_empty fake2.calls                                        # 재호출 0건
    end
  end
end
