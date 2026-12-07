require "test_helper"
require_relative "../../test_helpers/fake_solapi_client"
require_relative "../../test_helpers/reminder_factories"
require_relative "../../test_helpers/solapi_stubbing"

module Reminders
  # 만기 임박 묶음 알림(NOTI-1·Q43) — DueSoonGroupService의 변수 조립·이력 기록·멱등(SEC-5)·
  # 거부/모호 실패 뒤 재시도(같은 행 failed → sent 갱신 — §7 65)·skip(NO_PHONE·NO_TEMPLATE)·
  # 회원 간 간섭 없음(치명 결함 회귀 — 청구·회원 한정 멱등)을 검증한다.
  # 솔라피는 FakeSolapiClient를 client:로 주입하고, credentials 등록 여부 전환 묶음은
  # template_ids: 키워드로 대역에 반영한다(등록 = "noti_due_soon_group" 키 존재 — Q43).
  # 실호출 0(REM-10·AGENTS.md 테스트 전략). 시각은 travel_to로 KST 고정(TIME-1).
  class DueSoonGroupServiceTest < ActiveSupport::TestCase
    include ReminderFactories
    include SolapiStubbing

    fixtures :users, :clients, :invoices, :subscriptions, :payment_passes

    GROUP_TEMPLATE_IDS = { "noti_due_soon_group" => "KA_TEST_GROUP" }.freeze
    RUN_AT = Time.zone.parse("2026-12-07 09:00")                     # 월요일 09시
    SCHEDULED_AT = Time.zone.local(2026, 12, 7, 9, 0)                # 당일 09시 멱등 키
    DUE_TOMORROW = Date.new(2026, 12, 8)                             # 화요일 — "12월 8일(화)"

    def setup
      @fake = FakeSolapiClient.new(template_ids: GROUP_TEMPLATE_IDS)
    end

    def create_pair
      [ create_reminder_invoice(user: users(:delta), client: clients(:delta_main), due_on: DUE_TOMORROW),
        create_reminder_invoice(user: users(:delta), client: clients(:delta_main), due_on: DUE_TOMORROW) ]
    end

    def call_group(invoices, client: @fake, scheduled_at: SCHEDULED_AT)
      DueSoonGroupService.new(invoice_ids: invoices.map(&:id), scheduled_at: scheduled_at,
                              client: client).call
    end

    def group_logs_for(lead)
      MessageLog.where(invoice_id: lead.id, template_key: "noti_due_soon_group",
                       recipient_role: :user)
    end

    # ── 서비스 변수·이력(Q43) ──

    test "묶음 알림은 만기일·건수·거래처수·총액·url 변수로 발송하고 기준 청구에 1행을 남긴다 (Q43·REM-6)" do
      invoices = create_pair

      travel_to(RUN_AT) do
        assert_equal :sent, call_group(invoices)
      end

      lead = invoices.min_by(&:id)
      log = group_logs_for(lead).sole
      assert_predicate log, :sent?
      assert_predicate log, :auto?
      assert_equal SCHEDULED_AT, log.scheduled_at                     # 당일 09시 멱등 키
      assert_equal RUN_AT, log.sent_at
      assert_equal users(:delta).phone, log.phone
      assert_equal "msg_fake_1", log.provider_message_id

      call = @fake.calls.sole
      assert_equal "noti_due_soon_group", call[:template_key]
      assert_equal users(:delta).phone, call[:to]
      assert_equal({ "만기일" => "12월 8일(화)", "건수" => "2", "거래처수" => "1",
                     "금액" => "220,000",                              # 청구 2건 총액(천단위 쉼표)
                     "url" => "badeuldon.kr/app" }, call[:variables])
    end

    # ── 회원 간 간섭 없음(치명 결함 회귀 — 멱등은 청구·회원 한정) ──

    test "다른 회원의 같은 시각 키 sent 이력은 이 회원의 묶음을 막지 않고, 재실행은 duplicate로 흡수된다 (Q43·SEC-5)" do
      invoices = create_pair
      other = create_reminder_invoice(user: users(:gamma), client: clients(:gamma_main),
                                      due_on: DUE_TOMORROW)
      MessageLog.create!(invoice: other, user: other.user, template_key: "noti_due_soon_group",
                         recipient_role: :user, status: :sent, scheduled_at: SCHEDULED_AT,
                         origin: :auto)

      travel_to(RUN_AT) do
        assert_equal :sent, call_group(invoices)                       # 타 회원 이력에 막히지 않는다
        assert_equal 1, @fake.calls.size

        assert_equal :duplicate, call_group(invoices)                  # 같은 묶음 재실행 — 추가 발송 없음
      end
      assert_equal 1, @fake.calls.size
      assert_equal 1, group_logs_for(invoices.min_by(&:id)).count
    end

    # ── 거부(RateLimit) 뒤 재시도 — 같은 행 failed → sent 갱신(§7 65) ──

    test "동일 번호 거부(RateLimit)는 failed 기록 후 재상승하고 재시도 성공 시 같은 행이 sent로 갱신된다 (Q38·§7 65)" do
      invoices = create_pair
      flaky = FakeSolapiClient.new(
        template_ids: GROUP_TEMPLATE_IDS,
        raise_on: { "noti_due_soon_group" => Solapi::ApiError.new(status: 400, code: "HTTP_400",
                                                                  message: "동일 수신번호로 1분 내 3통 초과") }
      )

      travel_to(RUN_AT) do
        error = assert_raises(Solapi::ApiError::RateLimit) do
          call_group(invoices, client: flaky)
        end
        assert_predicate error, :rate_limited?
      end

      lead = invoices.min_by(&:id)
      log = group_logs_for(lead).sole
      assert_predicate log, :failed?
      assert_equal "HTTP_400", log.error_code
      assert_equal "동일 수신번호로 1분 내 3통 초과", log.error_message

      travel_to(RUN_AT + 70.seconds) do
        assert_equal :sent, call_group(invoices)                       # 대역 성공 — 재시도
      end
      assert_equal 1, group_logs_for(lead).count                       # 행 수 불변 — 같은 행 갱신
      assert_predicate log.reload, :sent?
      assert_nil log.error_code
      assert_nil log.error_message
    end

    # ── 모호 실패(TIMEOUT) 뒤 재시도 — 이중 발송 없음(§7 65·Q38) ──

    test "모호 실패(TIMEOUT)는 failed 기록 후 재상승하고 재시도 성공 시 같은 행이 sent로 갱신된다 (§11.2·§7 65)" do
      invoices = create_pair
      ambiguous = FakeSolapiClient.new(
        template_ids: GROUP_TEMPLATE_IDS,
        raise_on: { "noti_due_soon_group" => Solapi::ApiError.new(status: nil, code: "TIMEOUT",
                                                                  message: "read timeout") }
      )

      travel_to(RUN_AT) do
        error = assert_raises(Solapi::ApiError) do
          call_group(invoices, client: ambiguous)
        end
        assert_predicate error, :retryable?
      end

      lead = invoices.min_by(&:id)
      log = group_logs_for(lead).sole
      assert_predicate log, :failed?
      assert_equal "TIMEOUT", log.error_code

      travel_to(RUN_AT + 30.seconds) do
        assert_equal :sent, call_group(invoices)
      end
      assert_equal 1, group_logs_for(lead).count                       # 이중 발송 없음(SEC-5)
      assert_predicate log.reload, :sent?
      assert_nil log.error_code
      assert_nil log.error_message
      assert_equal 1, @fake.calls.size
    end

    test "확정 실패(HTTP_400 — 거부 아님)는 failed 기록 후 재상승하지 않고 :failed를 반환한다 (잡 불변식)" do
      invoices = create_pair
      failing = FakeSolapiClient.new(
        template_ids: GROUP_TEMPLATE_IDS,
        raise_on: { "noti_due_soon_group" => Solapi::ApiError.new(status: 400, code: "HTTP_400",
                                                                  message: "템플릿 불일치") }
      )

      travel_to(RUN_AT) do
        assert_equal :failed, call_group(invoices, client: failing)
      end

      log = group_logs_for(invoices.min_by(&:id)).sole
      assert_predicate log, :failed?
      assert_equal "HTTP_400", log.error_code
    end

    # ── skip 경로(P4 — 모든 시도는 기록) ──

    test "번호 없는 회원은 skipped+NO_PHONE으로 기록한다 (Q43)" do
      invoices = create_pair
      users(:delta).update_columns(phone: "")

      travel_to(RUN_AT) do
        assert_equal :skipped, call_group(invoices)
      end

      log = group_logs_for(invoices.min_by(&:id)).sole
      assert_predicate log, :skipped?
      assert_equal "NO_PHONE", log.error_code
      assert_nil log.error_message
      assert_empty @fake.calls
    end

    test "등록 전 템플릿(MISSING_TEMPLATE)은 skipped+NO_TEMPLATE으로 흡수하고 정상 종료한다 (Q15·NOTI-3)" do
      invoices = create_pair
      unregistered = FakeSolapiClient.new(
        template_ids: {},
        raise_on: { "noti_due_soon_group" => Solapi::ApiError.new(status: nil, code: "MISSING_TEMPLATE",
                                                                  message: "등록 전 템플릿") }
      )

      travel_to(RUN_AT) do
        assert_equal :skipped, call_group(invoices, client: unregistered)
      end

      log = group_logs_for(invoices.min_by(&:id)).sole
      assert_predicate log, :skipped?
      assert_equal "NO_TEMPLATE", log.error_code
      assert_equal "등록 전 템플릿", log.error_message
    end

    # ── 화면 라벨(Q43 — App::RemindersHelper::TEMPLATE_LABELS) ──

    test "묶음 템플릿의 U1 라벨은 「만기 임박 알림(묶음)」이다 (Q43·REM-6)" do
      assert_equal "만기 임박 알림(묶음)",
                   App::RemindersHelper::TEMPLATE_LABELS.fetch("noti_due_soon_group")
    end
  end
end
