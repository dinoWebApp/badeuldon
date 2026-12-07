require "test_helper"
require_relative "../../test_helpers/fake_solapi_client"
require_relative "../../test_helpers/reminder_factories"
require_relative "../../test_helpers/solapi_stubbing"

module Reminders
  # 스텝 산정·발송 스캔(F-REM) — 기본/약속 트랙·D+1 열람 분기(SHARE-5)·주말 소급 창(REM-3)·
  # PAST_WINDOW 차단·final_d14/promise_overdue 종결(REM-12/13)·Free 자격 skip(REM-8)·
  # 공개 산정 진입점(steps_due_today·restartable?·manual_step_key — C-2·C-3·W-1).
  # 시나리오 기준: PRD §6.6 REM-2/3/4·PROMISE-3·§6.11 PLAN-3·SHARE-5,
  # _workspace/03_implementation.md Rule ID 매핑표, _workspace/05_review.md §Tester 중점 3·4·5.
  # 스캔은 SendService를 동기 호출하고 promise_overdue 성공 훅이 내부 NotifyUserService를
  # 생성하므로(생성자 주입 밖 경로) 발송을 동반하는 call은 with_solapi_client 방어선으로
  # 가로채 실호출 0을 보장한다(REM-10·W-7).
  # 소급 창 산술 주의 — 기준일(2026-11-10 화)에 만기 D-1 nominal이 주말이면 그 스텝은 이미
  # 창 경과라 PAST_WINDOW skip 기록이 스캔마다 먼저 남는다(예: 만기 11-09의 invoice_notice).
  class DispatchServiceTest < ActiveSupport::TestCase
    include ActiveJob::TestHelper
    include ReminderFactories
    include SolapiStubbing

    fixtures :users, :clients, :invoices, :promises, :subscriptions, :payment_passes

    # 기준 시각 — 2026-11-10(화) 14:00(스캔 시각). 주말 소급 검증은 2026-11-09(월).
    TUESDAY_2PM = Time.zone.parse("2026-11-10 14:00")
    MONDAY_2PM = Time.zone.parse("2026-11-09 14:00")

    def setup
      @fake = FakeSolapiClient.new
    end

    # 발송 스캔 실행 후 해당 청구의 채무자 이력 목록(스킵 포함 — P4).
    # 스캔 경로는 SendService를 내부 생성하므로 클래스 생성 경로 방어선(with_solapi_client)으로
    # 가로챈다 — 약속 도과 훅(noti_promise_unkept)까지 함께 커버한다.
    def dispatched_logs_for(invoice)
      perform_enqueued_jobs do
        with_solapi_client(@fake) do
          DispatchService.new.call
        end
      end
      MessageLog.where(invoice_id: invoice.id, recipient_role: :debtor).order(:id)
    end

    def assert_log_shapes(logs, expected)
      assert_equal expected, logs.map { |log| [ log.template_key, log.status, log.error_code ] }
    end

    test "기본 트랙 D-1 — 만기 전날이면 invoice_notice를 발송한다 (REM-2)" do
      invoice = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                        due_on: Date.new(2026, 11, 11))

      travel_to(TUESDAY_2PM) do
        assert_log_shapes dispatched_logs_for(invoice),
                          [ [ "invoice_notice", "sent", nil ] ]
      end
    end

    test "기본 트랙 D+1 — 미열람 청구는 confirm_d1로 분기한다 (REM-4·SHARE-5)" do
      invoice = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                        due_on: Date.new(2026, 11, 9))
      assert_empty invoice.view_events

      travel_to(TUESDAY_2PM) do
        # invoice_notice nominal(일요일)은 이미 창 경과 — PAST_WINDOW 기록 후 D+1 발송
        assert_log_shapes dispatched_logs_for(invoice),
                          [ [ "invoice_notice", "skipped", "PAST_WINDOW" ],
                            [ "confirm_d1", "sent", nil ] ]
      end
    end

    test "기본 트랙 D+1 — 열람 이력이 있으면 confirm_d1_opened로 분기한다 (REM-4·SHARE-5)" do
      invoice = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                        due_on: Date.new(2026, 11, 9))

      travel_to(TUESDAY_2PM) do
        record_view_event(invoice, first: true)
        assert_log_shapes dispatched_logs_for(invoice),
                          [ [ "invoice_notice", "skipped", "PAST_WINDOW" ],
                            [ "confirm_d1_opened", "sent", nil ] ]
      end
    end

    test "D+1 발송 후 분기는 고정된다 — 열림 변화로 다른 분기 템플릿이 재발송되지 않는다 (SEC-5)" do
      invoice = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                        due_on: Date.new(2026, 11, 9))

      travel_to(TUESDAY_2PM) do
        dispatched_logs_for(invoice)                              # 미열람 분기 발송
        record_view_event(invoice, first: true)                   # 발송 후 열람 발생
        assert_log_shapes dispatched_logs_for(invoice),           # 재스캔 — 발송 없음
                          [ [ "invoice_notice", "skipped", "PAST_WINDOW" ],
                            [ "confirm_d1", "sent", nil ] ]
      end
      assert_equal 2, MessageLog.where(invoice_id: invoice.id).count
      assert_equal 1, @fake.calls.size
    end

    test "D+7이면 requeue_d7을 발송하고 창 경과 스텝은 PAST_WINDOW로 기록한다 (REM-2·REM-3)" do
      invoice = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                        due_on: Date.new(2026, 11, 3))

      travel_to(TUESDAY_2PM) do
        assert_log_shapes dispatched_logs_for(invoice),
                          [ [ "invoice_notice", "skipped", "PAST_WINDOW" ],
                            [ "confirm_d1", "skipped", "PAST_WINDOW" ],
                            [ "requeue_d7", "sent", nil ] ]       # final_d14는 미래 — 기록 없음
      end
      assert_equal 1, @fake.calls.size
      assert_equal "requeue_d7", @fake.calls.sole[:template_key]
    end

    test "소급 창 경과 스텝은 이력당 1회만 기록한다 — 재스캔 churn 0 (P4·설계 판단 3)" do
      invoice = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                        due_on: Date.new(2026, 11, 3))

      travel_to(TUESDAY_2PM) do
        DispatchService.new.call
        assert_equal 2, MessageLog.where(invoice_id: invoice.id, error_code: "PAST_WINDOW").count

        DispatchService.new.call                                  # 재스캔(장애 복구 후 상정)
        assert_equal 2, MessageLog.where(invoice_id: invoice.id, error_code: "PAST_WINDOW").count
      end
    end

    test "주말 nominal 스텝(requeue_d7)은 소급 창에서 월요일로 자연 이연된다 (REM-3·Q37)" do
      invoice = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                        due_on: Date.new(2026, 11, 1))      # 일 만기 — D+7=11-08(일), 소급 창 월요일(11-09)

      travel_to(Time.zone.parse("2026-11-09 09:00")) do                     # 같은 날 아침 산정
        assert_equal [ "requeue_d7" ], DispatchService.new.steps_due_today(invoice)
      end

      travel_to(MONDAY_2PM) do
        # D+7 nominal이 일요일(11-08) — 창 종료가 월요일(11-09)이므로 월요일에 발송된다.
        # invoice_notice·confirm_d1의 창은 이미 닫혔다 — PAST_WINDOW.
        assert_log_shapes dispatched_logs_for(invoice),
                          [ [ "invoice_notice", "skipped", "PAST_WINDOW" ],
                            [ "confirm_d1", "skipped", "PAST_WINDOW" ],
                            [ "requeue_d7", "sent", nil ] ]
      end
    end

    test "D+14 최종 안내 발송 성공 시 시퀀스가 종결된다 (REM-12)" do
      invoice = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                        due_on: Date.new(2026, 10, 27))

      travel_to(TUESDAY_2PM) do
        assert_log_shapes dispatched_logs_for(invoice),
                          [ [ "invoice_notice", "skipped", "PAST_WINDOW" ],
                            [ "confirm_d1", "skipped", "PAST_WINDOW" ],
                            [ "requeue_d7", "skipped", "PAST_WINDOW" ],
                            [ "final_d14", "sent", nil ] ]
      end
      assert invoice.reload.sequence_finished?
    end

    test "약속 트랙 — 약속 전날이면 promise_d1만 발송하고 기본 트랙은 대체된다 (PROMISE-3)" do
      invoice = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                        due_on: Date.new(2026, 11, 11))

      travel_to(TUESDAY_2PM) do
        create_promise(invoice, kind: :date_selected, promised_on: Date.new(2026, 11, 11))
        assert_log_shapes dispatched_logs_for(invoice),
                          [ [ "promise_d1", "sent", nil ] ]           # invoice_notice 미발송
      end
    end

    test "약속 도과 재요청 발송 성공 시 종결과 U1 통보가 동반된다 (REM-13·NOTI-1·Q41)" do
      invoice = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                        due_on: Date.new(2026, 11, 9))

      # 약속은 과거에 정상 접수됐다가 도과한 시나리오 — 접수일(월)에 today 약속을 만든다.
      travel_to(MONDAY_2PM) do
        create_promise(invoice, kind: :date_selected, promised_on: Date.new(2026, 11, 9))
      end

      travel_to(TUESDAY_2PM) do
        with_solapi_client(@fake) do
          # Q41 — 스캔은 채무자 발송 잡(scheduled_at nil·follow_up_at nil — 회원 번호 첫 슬롯)만
          # enqueue하고, 회원 통보는 그 잡의 성공 훅이 별도로 enqueue한다.
          assert_enqueued_with job: Reminders::DeliverJob,
                               args: [ invoice.id, "promise_overdue", "debtor", "auto", nil, nil ] do
            DispatchService.new.call
          end
          perform_enqueued_jobs                                        # 채무자 발송 잡 수행
          perform_enqueued_jobs                                        # 성공 훅이 enqueue한 회원 알림 잡(wait 0) 수행
        end

        assert_log_shapes MessageLog.where(invoice_id: invoice.id, recipient_role: :debtor).order(:id),
                          [ [ "promise_d1", "skipped", "PAST_WINDOW" ],
                            [ "promise_overdue", "sent", nil ] ]
      end
      assert invoice.reload.sequence_finished?
      u1_log = MessageLog.where(invoice_id: invoice.id, recipient_role: :user).sole
      assert_equal "noti_promise_unkept", u1_log.template_key
      assert_predicate u1_log, :sent?
      assert_predicate u1_log, :auto?
      assert_nil u1_log.scheduled_at                                  # 이벤트 알림 — 예정 키 없음
    end

    test "promise_overdue 스캔은 뒤따르는 회원 알림의 번호 슬롯을 6번째 인자로 예약한다 (Q41·Q38)" do
      main = clients(:delta_main)
      main.update_columns(phone: users(:delta).phone)                 # 회원 번호 = 거래처 번호
      second = users(:delta).clients.create!(name: "델타세컨드", contact_name: "델이철",
                                             phone: "010-4444-9999")  # 회원 번호와 다른 번호
      same_phone1 = create_reminder_invoice(user: users(:delta), client: main,
                                            due_on: Date.new(2026, 11, 8))
      same_phone2 = create_reminder_invoice(user: users(:delta), client: main,
                                            due_on: Date.new(2026, 11, 8))
      distinct = create_reminder_invoice(user: users(:delta), client: second,
                                         due_on: Date.new(2026, 11, 8))

      travel_to(MONDAY_2PM) do
        [ same_phone1, same_phone2, distinct ].each do |invoice|
          create_promise(invoice, kind: :date_selected, promised_on: Date.new(2026, 11, 9))
        end
      end

      travel_to(TUESDAY_2PM) do
        DispatchService.new.call

        follow_ups = enqueued_jobs.select do |job|
          job["job_class"] == "Reminders::DeliverJob" &&
            [ same_phone1.id, same_phone2.id, distinct.id ].include?(job["arguments"].first)
        end
        assert_equal 3, follow_ups.size
        by_id = follow_ups.index_by { |job| job["arguments"].first }

        # 회원·채무자 번호 같음 — 같은 번호 카운터를 공유해 [채무자 0초, 회원 20초]·[채무자 40초, 회원 60초]
        assert_in_delta 20, (Time.zone.parse(by_id[same_phone1.id]["arguments"][5]) - Time.current), 1
        assert_equal 0, ((by_id[same_phone1.id][:at] - Time.current.to_f).round)
        assert_in_delta 60, (Time.zone.parse(by_id[same_phone2.id]["arguments"][5]) - Time.current), 1
        assert_equal 40, ((by_id[same_phone2.id][:at] - Time.current.to_f).round)
        # 번호 다름 — 채무자는 별도 번호 카운터 0초, 회원 슬롯은 같은 회원 번호 카운터 4번째(80초)
        assert_in_delta 80, (Time.zone.parse(by_id[distinct.id]["arguments"][5]) - Time.current), 1
        assert_equal 0, ((by_id[distinct.id][:at] - Time.current.to_f).round)
      end
    end

    test "promise_overdue 외 단계의 enqueue에는 follow_up_at 인자가 없다 (Q41)" do
      notice = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                       due_on: Date.new(2026, 11, 11))   # invoice_notice nominal 오늘

      travel_to(TUESDAY_2PM) do
        DispatchService.new.call

        job = enqueued_jobs.find { |entry| entry["arguments"].first == notice.id }
        assert_equal "invoice_notice", job["arguments"][1]
        assert_nil job["arguments"][5]
      end
    end

    test "재약속하면 최신 약속 기준으로 무상태 재계산되고 발송済 스텝은 재발송되지 않는다 (PROMISE-3)" do
      invoice = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                        due_on: Date.new(2026, 11, 9))

      travel_to(MONDAY_2PM) do
        create_promise(invoice, kind: :date_selected, promised_on: Date.new(2026, 11, 11))
      end

      travel_to(TUESDAY_2PM) do
        assert_log_shapes dispatched_logs_for(invoice),
                          [ [ "promise_d1", "sent", nil ] ]       # 약속 전날 안내(당일 nominal)

        # 약속일 재지정(재스케줄) — 최신 약속 기준으로 스텝 맵이 재계산된다:
        # promise_d1 nominal(11-19)·promise_overdue nominal(11-21)은 미래이고, promise_d1은
        # 동일 스텝 1회 멱등(설계 판단 11)이라 재발송되지 않는다.
        create_promise(invoice, kind: :date_selected, promised_on: Date.new(2026, 11, 20))
        assert_log_shapes dispatched_logs_for(invoice),
                          [ [ "promise_d1", "sent", nil ] ]
      end
      assert_equal 1, MessageLog.where(invoice_id: invoice.id).count
      assert_equal 1, @fake.calls.size
    end

    test "부분입금 청구는 시퀀스 스텝만 발송한다 — partial_paid는 스캔 스텝에 없다 (PAY-2·Q10)" do
      invoice = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                        due_on: Date.new(2026, 11, 9), status: :partially_paid)

      travel_to(TUESDAY_2PM) do
        invoice.payments.create!(amount: 10_000, paid_on: Date.current)
        assert_log_shapes dispatched_logs_for(invoice),
                          [ [ "invoice_notice", "skipped", "PAST_WINDOW" ],
                            [ "confirm_d1", "sent", nil ] ]
      end
      assert_not_includes @fake.calls.map { |call| call[:template_key] }, "partial_paid"
    end

    test "Free 자격 없는 청구의 자동 스텝은 INELIGIBLE_PLAN skip으로 기록된다 (REM-8)" do
      invoice = create_reminder_invoice(user: users(:gamma), client: clients(:gamma_main),
                                        due_on: Date.new(2026, 11, 9))

      travel_to(TUESDAY_2PM) do
        assert_log_shapes dispatched_logs_for(invoice),
                          [ [ "invoice_notice", "skipped", "PAST_WINDOW" ],
                            [ "confirm_d1", "skipped", "INELIGIBLE_PLAN" ] ]
      end
      assert_empty @fake.calls
    end

    # ── 공개 산정 진입점(C-2·C-3·W-1 — 발송 스캔과 동일 논리) ──

    test "steps_due_today는 연체·도과 단계만 산정한다 — invoice_notice·promise_d1은 제외 (REM-11·C-2)" do
      pending_notice = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                               due_on: Date.new(2026, 11, 10))
      overdue = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                        due_on: Date.new(2026, 11, 9))
      promise_tomorrow = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                                 due_on: Date.new(2026, 11, 9))
      promise_overdue = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                                due_on: Date.new(2026, 11, 9))

      # 도과 시나리오의 약속은 접수일 기준으로 만든다(date_selected는 과거일을 거부한다 — 결정 #3)
      travel_to(MONDAY_2PM) do
        create_promise(promise_overdue, kind: :date_selected, promised_on: Date.new(2026, 11, 9))
      end

      travel_to(TUESDAY_2PM) do
        scanner = DispatchService.new
        create_promise(promise_tomorrow, kind: :date_selected, promised_on: Date.new(2026, 11, 11))

        assert_empty scanner.steps_due_today(pending_notice)   # invoice_notice — 사전통보 밖
        assert_equal [ "confirm_d1" ], scanner.steps_due_today(overdue)
        assert_empty scanner.steps_due_today(promise_tomorrow) # promise_d1 — 사전통보 밖
        assert_equal [ "promise_overdue" ], scanner.steps_due_today(promise_overdue)
      end
    end

    test "steps_due_today는 이미 발송된 단계를 제외한다 (C-2 — 통보·발송 동일 모집단)" do
      invoice = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                        due_on: Date.new(2026, 11, 9))

      travel_to(TUESDAY_2PM) do
        scanner = DispatchService.new
        assert_equal [ "confirm_d1" ], scanner.steps_due_today(invoice)

        MessageLog.create!(invoice: invoice, user: invoice.user, template_key: "confirm_d1",
                           recipient_role: :debtor, status: :sent, origin: :manual)
        assert_empty scanner.steps_due_today(invoice)          # 수동 sent분도 제외(origin 무관)
      end
    end

    test "restartable?는 종결 후 창 내 미발송 스텝 존재로 판정하고 재개 스캔이 이어 발송한다 (C-3·REM-12)" do
      invoice = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                        due_on: Date.new(2026, 10, 27))   # final_d14 nominal 당일
      invoice.update_column(:sequence_finished_at, Time.zone.parse("2026-11-09 14:00"))

      travel_to(TUESDAY_2PM) do
        scanner = DispatchService.new
        assert_equal true, scanner.restartable?(invoice)                  # 창 내 미발송 final_d14

        assert invoice.restart_sequence!                                  # U1 수동 재개(REM-12)
        assert_log_shapes dispatched_logs_for(invoice),
                          [ [ "invoice_notice", "skipped", "PAST_WINDOW" ],
                            [ "confirm_d1", "skipped", "PAST_WINDOW" ],
                            [ "requeue_d7", "skipped", "PAST_WINDOW" ],
                            [ "final_d14", "sent", nil ] ]
      end
      assert invoice.reload.sequence_finished?                            # 재발송 성공 → 재종결
    end

    test "남은 미발송 스텝이 없는 종결 청구는 재개 불가다 (C-3 — 마킹 유지)" do
      invoice = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                        due_on: Date.new(2026, 10, 27))
      MessageLog.create!(invoice: invoice, user: invoice.user, template_key: "final_d14",
                         recipient_role: :debtor, status: :sent)
      invoice.update_column(:sequence_finished_at, Time.zone.parse("2026-11-09 14:00"))

      travel_to(TUESDAY_2PM) do
        # 재개 요청 판정이 false이므로(컨트롤러 restart_reminders 경로) restart_sequence!는
        # 호출되지 않는다 — 여기서는 판정과 마킹 유지만 검증한다.
        assert_equal false, DispatchService.new.restartable?(invoice)
        assert_predicate invoice.reload, :sequence_finished?
      end
    end

    test "상한 도달 청구는 발송 예정 스텝이 있어도 재개 불가다 — steps_due_today가 빈 배열로 수렴 (PLAN-3·Q28·W-3)" do
      invoice = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                        due_on: Date.new(2026, 11, 9))   # D+1 = 11-10 오늘(창 내)

      travel_to(TUESDAY_2PM) do
        scanner = DispatchService.new
        # 수동 issue_notice 4통 — 상한 직전이라 아직 재개 가능 판정이 참(경계 4/5)
        4.times do
          MessageLog.create!(invoice: invoice, user: invoice.user, template_key: "issue_notice",
                             recipient_role: :debtor, status: :sent, origin: :manual)
        end
        assert_equal true, scanner.restartable?(invoice)

        # 5통째 — Q11 집계로 상한 도달. steps_due_today(사전통보 공용 판정)가 빈 배열을
        # 반환해 restartable?도 false → 「안내 다시 보내기」 요청은 "남은 단계가 없다"로 수렴.
        MessageLog.create!(invoice: invoice, user: invoice.user, template_key: "issue_notice",
                           recipient_role: :debtor, status: :sent, origin: :manual)
        assert invoice.reminder_cap_reached?
        assert_empty scanner.steps_due_today(invoice)
        assert_equal false, scanner.restartable?(invoice)
      end
    end

    test "상한 도달 청구의 14시 스캔 자동 단계는 CAP_REACHED skip으로 기록되고 발송이 없다 (PLAN-3·Q28·W-5c)" do
      invoice = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                        due_on: Date.new(2026, 11, 9))   # D+1 = 11-10 오늘(창 내)
      # 수동 발행 안내(issue_notice) 5통 — Q11 집계로 상한 도달. 14시 실제 스캔은 steps_due_today의
      # 상한 수렴을 쓰지 않는다 — SendService 가드가 CAP_REACHED skip 기록을 남겨야 한다(P4).
      5.times do
        MessageLog.create!(invoice: invoice, user: invoice.user, template_key: "issue_notice",
                           recipient_role: :debtor, status: :sent, origin: :manual)
      end

      travel_to(TUESDAY_2PM) do
        # setup의 수동 issue_notice 이력 5건은 스캔 결과가 아니므로 제외하고 본다
        logs = dispatched_logs_for(invoice).where.not(template_key: "issue_notice")
        assert_log_shapes logs,
                          [ [ "invoice_notice", "skipped", "PAST_WINDOW" ],
                            [ "confirm_d1", "skipped", "CAP_REACHED" ] ]
      end
      assert_empty @fake.calls                                        # 솔라피 호출 0
    end

    test "steps_due_today는 상한 직전(4통)에는 오늘 스텝을 돌려주고 도달(5통)하면 빈 배열이다 (PLAN-3·Q28 경계)" do
      invoice = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                        due_on: Date.new(2026, 11, 9))   # D+1 = 11-10 오늘(창 내)

      travel_to(TUESDAY_2PM) do
        scanner = DispatchService.new
        # 3출처 혼합 4통 — 수동 1회성 3 + 자동 시퀀스성 1(Q28 합산). confirm_d1은 미발송으로
        # 둔다 — 오늘 도래 스텝이 경계 판정의 대상이어야 한다.
        3.times do
          MessageLog.create!(invoice: invoice, user: invoice.user, template_key: "issue_notice",
                             recipient_role: :debtor, status: :sent, origin: :manual)
        end
        MessageLog.create!(invoice: invoice, user: invoice.user, template_key: "invoice_notice",
                           recipient_role: :debtor, status: :sent)      # 자동 시퀀스성(origin 기본 auto)
        assert_equal 4, MessageLog.cap_sent_count(invoice.id)
        assert_equal [ "confirm_d1" ], scanner.steps_due_today(invoice) # 상한 직전 — 오늘 스텝 존재

        MessageLog.create!(invoice: invoice, user: invoice.user, template_key: "issue_notice",
                           recipient_role: :debtor, status: :sent, origin: :manual)
        assert invoice.reminder_cap_reached?
        assert_empty scanner.steps_due_today(invoice)                   # 도달 — 사전통보·재개 공용 수렴
      end
    end

    test "manual_step_key는 시점 버킷·약속 트랙·열람 분기·nil 창의 단일 출처다 (W-1·REM-8·C-2)" do
      # 기준일 11-10 — "(내일)" 문구 템플릿은 전날(D-1)에만 선택하고, 그 외 만기 전 구간은
      # SHARE-6 발행 안내(issue_notice — 어느 날 보내도 내용이 참, due >= today 한정)로 대체한다.
      # 약속 트랙에서 만기 도과 + 약속 전날 이전(당일 포함) 창은 참인 템플릿이 없어 nil이다(C-2).
      far_future = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                           due_on: Date.new(2026, 11, 27))    # 만기 17일 전
      day_before = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                           due_on: Date.new(2026, 11, 11))    # 만기 전날(D-1)
      due_today = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                          due_on: Date.new(2026, 11, 10))     # 만기 당일
      opened = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                       due_on: Date.new(2026, 11, 9))
      mid = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                    due_on: Date.new(2026, 11, 3))        # D+7~D+13 구간
      late = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                     due_on: Date.new(2026, 10, 20))      # D+14 이후 구간
      promised = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                         due_on: Date.new(2026, 11, 9))
      promise_tomorrow = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                                 due_on: Date.new(2026, 11, 20))
      promise_far = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                            due_on: Date.new(2026, 11, 20))
      promise_past = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                             due_on: Date.new(2026, 11, 9))
      promise_gap = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                            due_on: Date.new(2026, 11, 9))   # 만기 도과 + 미래 약속
      promise_due_day = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                                due_on: Date.new(2026, 11, 9)) # 약속 당일 + 만기 도과

      travel_to(TUESDAY_2PM) do
        scanner = DispatchService.new
        create_promise(promised, kind: :date_selected, promised_on: Date.new(2026, 11, 11))
        create_promise(promise_tomorrow, kind: :date_selected, promised_on: Date.new(2026, 11, 11))
        create_promise(promise_far, kind: :date_selected, promised_on: Date.new(2026, 11, 20))
        create_promise(promise_gap, kind: :date_selected, promised_on: Date.new(2026, 11, 20))
        # 과거·당일 시나리오 — Promise 검증(약속일은 오늘 이후) 우회를 위해 생성 후 직접 마킹한다
        past_promise = create_promise(promise_past, kind: :date_selected,
                                      promised_on: Date.new(2026, 11, 11))
        past_promise.update_column(:promised_on, Date.new(2026, 11, 8))
        due_day_promise = create_promise(promise_due_day, kind: :date_selected,
                                         promised_on: Date.new(2026, 11, 11))
        due_day_promise.update_column(:promised_on, Date.new(2026, 11, 10))

        assert_equal "issue_notice", scanner.manual_step_key(far_future)  # 만기 17일 전 — 발행 안내
        assert_equal "invoice_notice", scanner.manual_step_key(day_before) # 만기 전날 — "(내일)" 정확
        assert_equal "issue_notice", scanner.manual_step_key(due_today)   # 만기 당일 — 예정 안내
        record_view_event(opened, first: true)
        assert_equal "confirm_d1_opened", scanner.manual_step_key(opened)
        assert_equal "requeue_d7", scanner.manual_step_key(mid)
        assert_equal "final_d14", scanner.manual_step_key(late)
        assert_equal "promise_d1", scanner.manual_step_key(promised)      # 약속일 전날
        assert_equal "promise_d1", scanner.manual_step_key(promise_tomorrow)
        assert_equal "issue_notice", scanner.manual_step_key(promise_far) # 약속일 10일 전 + 만기 전
        assert_equal "promise_overdue", scanner.manual_step_key(promise_past) # 약속일 도과
        assert_nil scanner.manual_step_key(promise_gap)   # 만기 도과 + 미래 약속 — 참인 템플릿 없음
        assert_nil scanner.manual_step_key(promise_due_day) # 약속 당일 + 만기 도과 — 동일 창(C-2)
      end
    end

    # ── scheduled_today_keys(DASH-2·Q31 — 만기 예고 포함 오늘 발송 스텝 전체) ──

    test "scheduled_today_keys는 만기 예고를 포함한 오늘 발송 스텝 전체를 돌려준다 (DASH-2·Q31)" do
      due_tomorrow = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                              due_on: Date.new(2026, 11, 11))

      travel_to(TUESDAY_2PM) do
        scanner = DispatchService.new
        # 내일 만기 — 만기 예고(invoice_notice·D-1)가 오늘 도래. steps_due_today는 사전통보
        # 밖이라 빈 배열 — 두 산정의 차이가 만기 예고 하나다.
        assert_equal [ "invoice_notice" ], scanner.scheduled_today_keys(due_tomorrow)
        assert_empty scanner.steps_due_today(due_tomorrow)
      end
    end

    test "scheduled_today_keys는 어제 만기 미열람 청구에서 confirm_d1만 돌려준다 — 이미 보낸 스텝 제외 (SEC-5)" do
      due_yesterday = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                              due_on: Date.new(2026, 11, 9))

      travel_to(TUESDAY_2PM) do
        scanner = DispatchService.new
        # 만기 예고는 이미 보낸 것으로 둔다(origin 무관 — 수동분도 제외) → 오늘은 D+1 확인 안내만
        MessageLog.create!(invoice: due_yesterday, user: due_yesterday.user, template_key: "invoice_notice",
                           recipient_role: :debtor, status: :sent)
        assert_equal [ "confirm_d1" ], scanner.scheduled_today_keys(due_yesterday)

        MessageLog.create!(invoice: due_yesterday, user: due_yesterday.user, template_key: "confirm_d1",
                           recipient_role: :debtor, status: :sent)
        assert_empty scanner.scheduled_today_keys(due_yesterday)   # 보낸 스텝까지 제외
      end
    end

    test "scheduled_today_keys는 소급 창을 경과한 스텝을 제외한다 (REM-3)" do
      overdue = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                        due_on: Date.new(2026, 10, 25))  # 전 스텝 nominal의 창이 11-09에 종료

      travel_to(TUESDAY_2PM) do
        assert_empty DispatchService.new.scheduled_today_keys(overdue)
      end
    end

    test "scheduled_today_keys는 상한 도달 청구에서 빈 배열이다 (PLAN-3·Q28 — 카드에 거짓 예정 금지)" do
      invoice = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                        due_on: Date.new(2026, 11, 11))   # D-1 = 오늘(창 내)

      travel_to(TUESDAY_2PM) do
        scanner = DispatchService.new
        assert_equal [ "invoice_notice" ], scanner.scheduled_today_keys(invoice)

        5.times do
          MessageLog.create!(invoice: invoice, user: invoice.user, template_key: "issue_notice",
                             recipient_role: :debtor, status: :sent, origin: :manual)
        end
        assert invoice.reminder_cap_reached?
        assert_empty scanner.scheduled_today_keys(invoice)
      end
    end

    test "scheduled_today_keys는 약속 전날 안내를 포함하고 steps_due_today는 제외한다 (DASH-2·REM-11)" do
      invoice = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                        due_on: Date.new(2026, 11, 11))

      travel_to(TUESDAY_2PM) do
        # 약속일 전날(nominal == today — Q37 기준일 당일)
        create_promise(invoice, kind: :date_selected, promised_on: Date.new(2026, 11, 11))
        scanner = DispatchService.new
        assert_equal [ "promise_d1" ], scanner.scheduled_today_keys(invoice)
        assert_empty scanner.steps_due_today(invoice)   # promise_d1은 사전통보(REM-11) 밖
      end
    end

    test "연체 단계에서는 scheduled_today_keys와 steps_due_today가 같은 결과다 (이원화 방지 회귀)" do
      invoice = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                        due_on: Date.new(2026, 11, 9))

      travel_to(TUESDAY_2PM) do
        MessageLog.create!(invoice: invoice, user: invoice.user, template_key: "invoice_notice",
                           recipient_role: :debtor, status: :sent)
        scanner = DispatchService.new
        assert_equal [ "confirm_d1" ], scanner.scheduled_today_keys(invoice)
        assert_equal scanner.scheduled_today_keys(invoice), scanner.steps_due_today(invoice)
      end
    end

    # ── Q38 — 같은 채무자 번호 발송 간격 분산(0·20·40초) ──

    test "같은 채무자 번호 3통은 wait 0·20·40초로 나뉘어 DeliverJob에 enqueue된다 (Q38)" do
      inv1 = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                     due_on: Date.new(2026, 11, 11))
      inv2 = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                     due_on: Date.new(2026, 11, 11))
      inv3 = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                     due_on: Date.new(2026, 11, 11))

      travel_to(TUESDAY_2PM) do
        DispatchService.new.call

        enqueued_for_three = enqueued_jobs.select do |job|
          job["job_class"] == "Reminders::DeliverJob" &&
            [ inv1.id, inv2.id, inv3.id ].include?(job["arguments"].first)
        end
        assert_equal 3, enqueued_for_three.size
        assert_equal [ 0, 20, 40 ],
                     enqueued_for_three.map { |job| (job[:at] - Time.current.to_f).round }.sort
      end
    end

    # ── Q37 — DATE_BOUND_KEYS 기준일 당일만 발송·하루 늦으면 DATE_BOUND_PASSED 1회 ──

    test "DATE_BOUND 키(invoice_notice·confirm_d1·confirm_d1_opened·promise_d1)는 기준일 당일만 발송하고 하루 늦으면 DATE_BOUND_PASSED를 1회 기록한다 (Q37)" do
      # 화요일(11-10) 기준 어제(11-09)가 nominal인 4가지 케이스(소급 창 안이지만 기준일 경과)
      late_notice = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                            due_on: Date.new(2026, 11, 10))   # invoice_notice nominal 11-09
      late_confirm = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                             due_on: Date.new(2026, 11, 8))   # confirm_d1 nominal 11-09
      late_opened = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                            due_on: Date.new(2026, 11, 8))    # confirm_d1_opened nominal 11-09
      record_view_event(late_opened, first: true)
      late_promise = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                             due_on: Date.new(2026, 11, 15))
      # requeue_d7는 소급 창(하루 뒤) 발송 유지
      late_requeue = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                             due_on: Date.new(2026, 11, 2))   # requeue_d7 nominal 11-09

      travel_to(MONDAY_2PM) do
        create_promise(late_promise, kind: :date_selected, promised_on: Date.new(2026, 11, 10))
      end

      travel_to(TUESDAY_2PM) do
        scanner = DispatchService.new
        assert_empty scanner.scheduled_today_keys(late_notice)
        assert_empty scanner.scheduled_today_keys(late_confirm)
        assert_empty scanner.scheduled_today_keys(late_opened)
        assert_empty scanner.scheduled_today_keys(late_promise)
        assert_empty scanner.steps_due_today(late_confirm)
        assert_equal [ "requeue_d7" ], scanner.scheduled_today_keys(late_requeue)

        perform_enqueued_jobs do
          with_solapi_client(@fake) do
            DispatchService.new.call
          end
        end

        assert_log_shapes MessageLog.where(invoice_id: late_notice.id, recipient_role: :debtor),
                          [ [ "invoice_notice", "skipped", "DATE_BOUND_PASSED" ] ]
        assert_equal "DATE_BOUND_PASSED",
                     MessageLog.find_by!(invoice_id: late_confirm.id, template_key: "confirm_d1").error_code
        assert_equal "DATE_BOUND_PASSED",
                     MessageLog.find_by!(invoice_id: late_opened.id, template_key: "confirm_d1_opened").error_code
        assert_log_shapes MessageLog.where(invoice_id: late_promise.id, recipient_role: :debtor),
                          [ [ "promise_d1", "skipped", "DATE_BOUND_PASSED" ] ]
        assert_equal "sent",
                     MessageLog.find_by!(invoice_id: late_requeue.id, template_key: "requeue_d7").status

        # 재실행 시 DATE_BOUND_PASSED는 중복 기록되지 않는다(이력당 1회)
        perform_enqueued_jobs do
          with_solapi_client(@fake) do
            DispatchService.new.call
          end
        end
        assert_equal 1, MessageLog.where(invoice_id: late_notice.id, error_code: "DATE_BOUND_PASSED").count
        assert_equal 1, MessageLog.where(invoice_id: late_promise.id, error_code: "DATE_BOUND_PASSED").count
      end
    end

    # ── §7 58 — 재약속 뒤 재개 가능·약속 단계 since 판정 ──

    test "이전 약속의 promise_d1 발송 기록이 있어도 새 약속 뒤 step_sent?는 false이고 restartable?는 true다 (§7 58)" do
      invoice = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                        due_on: Date.new(2026, 11, 9))

      travel_to(MONDAY_2PM) do
        create_promise(invoice, kind: :date_selected, promised_on: Date.new(2026, 11, 10))
        MessageLog.create!(invoice: invoice, user: invoice.user, template_key: "promise_d1",
                           recipient_role: :debtor, status: :sent)
      end

      travel_to(TUESDAY_2PM) do
        new_promise = create_promise(invoice, kind: :date_selected, promised_on: Date.new(2026, 11, 11))
        scanner = DispatchService.new

        assert_equal false, scanner.send(:step_sent?, invoice, "promise_d1", since: new_promise.created_at)
        assert_equal [ "promise_d1" ], scanner.scheduled_today_keys(invoice)
        assert_equal true, scanner.restartable?(invoice)
      end
    end

    test "최신 약속 이전에 종결된 청구는 새 약속 트랙의 남은 단계가 있으면 재개 가능하다 (§7 58)" do
      invoice = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                        due_on: Date.new(2026, 11, 5))

      travel_to(MONDAY_2PM) do
        create_promise(invoice, kind: :date_selected, promised_on: Date.new(2026, 11, 9))
        MessageLog.create!(invoice: invoice, user: invoice.user, template_key: "promise_overdue",
                           recipient_role: :debtor, status: :sent)
        invoice.finish_sequence!
      end

      travel_to(TUESDAY_2PM) do
        # 종결(월 14:00) 이후 새 약속 등록(화 14:00) — 새 트랙의 promise_d1(11-14)·promise_overdue(11-16) 남음
        create_promise(invoice, kind: :date_selected, promised_on: Date.new(2026, 11, 15))
        scanner = DispatchService.new

        assert_equal true, scanner.restartable?(invoice)

        assert invoice.restart_sequence!
      end

      # 새 약속의 promise_d1 당일(11-14 토 → 평일 예시를 위해 11-13 금 약속일로도 검증)
      travel_to(Time.zone.parse("2026-11-16 14:00")) do
        assert_equal true, DispatchService.new.restartable?(invoice)
      end

      # 새 약속의 모든 스텝이 소급 창을 지난 뒤(11-20)에는 재개 불가
      invoice.update_column(:sequence_finished_at, MONDAY_2PM)
      travel_to(Time.zone.parse("2026-11-20 14:00")) do
        assert_equal false, DispatchService.new.restartable?(invoice)
      end
    end

  # ── Q46(2026-12-07) — 마지막 단계 1회·발송 시점 종결·수동 버튼 제외 ──

  test "last_step_sent?는 기본 트랙 final_d14·약속 트랙은 최신 약속 이후 promise_overdue를 본다 (Q46·§7 58)" do
    invoice = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                      due_on: Date.new(2026, 10, 27))
    scanner = DispatchService.new

    # 이전 약속과 그 도과 발송 — 월요일에 접수·발송(새 약속 이전 이력).
    travel_to(MONDAY_2PM) do
      old_promise = create_promise(invoice, kind: :date_selected, promised_on: Date.new(2026, 11, 20))
      old_promise.update_column(:promised_on, Date.new(2026, 11, 5))  # 과거 약속일 마킹(검증 우회 패턴)
      MessageLog.create!(invoice: invoice, user: invoice.user, template_key: "promise_overdue",
                         recipient_role: :debtor, status: :sent, created_at: old_promise.created_at + 1.minute)
    end

    travel_to(TUESDAY_2PM) do
      assert_equal true, scanner.last_step_sent?(invoice)   # 이전 약속 자체의 도과 발송 — 그 약속 기준으론 보냄

      MessageLog.create!(invoice: invoice, user: invoice.user, template_key: "final_d14",
                         recipient_role: :debtor, status: :sent, origin: :manual)
      # 약속 트랙은 final_d14 이력을 보지 않는다 — 최신 약속 이후 promise_overdue만 본다(Q46).
      assert_equal true, scanner.last_step_sent?(invoice)   # 여전히 이전 약속이 최신 — 도과 발송 인정

      create_promise(invoice, kind: :date_selected, promised_on: Date.new(2026, 11, 25))
      assert_equal false, scanner.last_step_sent?(invoice)  # 새 약속 이후 이력 없음(§7 58)
    end

    # 기본 트랙(약속 없음) — final_d14 이력으로 판정한다(origin 무관 — Q46)
    other = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                    due_on: Date.new(2026, 10, 20))
    travel_to(TUESDAY_2PM) do
      assert_equal false, scanner.last_step_sent?(other)
      MessageLog.create!(invoice: other, user: other.user, template_key: "final_d14",
                         recipient_role: :debtor, status: :sent, origin: :manual)
      assert_equal true, scanner.last_step_sent?(other)
    end
  end

  test "manual_step_key는 마지막 단계를 보낸 청구에서 nil이다 (Q46)" do
    scanner = DispatchService.new
    base_track = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                         due_on: Date.new(2026, 10, 20))
    promise_track = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                            due_on: Date.new(2026, 11, 9))

    travel_to(TUESDAY_2PM) do
      assert_equal "final_d14", scanner.manual_step_key(base_track)   # 미발송 — 기존 키
      MessageLog.create!(invoice: base_track, user: base_track.user, template_key: "final_d14",
                         recipient_role: :debtor, status: :sent, origin: :manual)
      assert_nil scanner.manual_step_key(base_track)                  # 수동으로 보냈어도 nil(Q46)

      promise = create_promise(promise_track, kind: :date_selected, promised_on: Date.new(2026, 11, 20))
      promise.update_column(:promised_on, Date.new(2026, 11, 8))      # 과거 약속 — overdue 도래
      assert_equal "promise_overdue", scanner.manual_step_key(promise_track)
      MessageLog.create!(invoice: promise_track, user: promise_track.user,
                         template_key: "promise_overdue", recipient_role: :debtor,
                         status: :sent, created_at: promise.created_at + 1.minute)
      assert_nil scanner.manual_step_key(promise_track)               # 최신 약속 이후 발송 — nil(Q46)
    end
  end

  test "스캔은 마지막 단계를 보냈는데 종결 마킹이 빠진 청구를 종결로 맞추고 새 발송은 0건이다 (Q46)" do
    base_track = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                         due_on: Date.new(2026, 10, 27))
    promise_track = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                            due_on: Date.new(2026, 11, 9))

    travel_to(MONDAY_2PM) do
      MessageLog.create!(invoice: base_track, user: base_track.user, template_key: "final_d14",
                         recipient_role: :debtor, status: :sent, origin: :manual)
      promise = create_promise(promise_track, kind: :date_selected, promised_on: Date.new(2026, 11, 9))
      MessageLog.create!(invoice: promise_track, user: promise_track.user,
                         template_key: "promise_overdue", recipient_role: :debtor,
                         status: :sent, created_at: promise.created_at + 1.minute)
    end
    assert_not base_track.reload.sequence_finished?
    assert_not promise_track.reload.sequence_finished?

    travel_to(TUESDAY_2PM) do
      dispatched_logs_for(base_track)
      dispatched_logs_for(promise_track)
    end

    assert base_track.reload.sequence_finished?                      # 스캔이 종결로 맞춘다(Q46)
    assert promise_track.reload.sequence_finished?
    assert_empty debtor_new_logs(promise_track)                      # promise_overdue 재발송 0
  end

  test "재약속 청구(과거 final_d14 발송 이력)는 스캔에서 종결되지 않는다 (Q46 역보호)" do
    invoice = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                      due_on: Date.new(2026, 10, 20))
    travel_to(MONDAY_2PM) do
      MessageLog.create!(invoice: invoice, user: invoice.user, template_key: "final_d14",
                         recipient_role: :debtor, status: :sent, origin: :manual)
      invoice.finish_sequence!
      # 종결 이후 재약속 — 새 트랙의 promise_d1(11-19)·promise_overdue(11-21)는 미발송
      create_promise(invoice, kind: :date_selected, promised_on: Date.new(2026, 11, 20))
    end
    invoice.update_column(:sequence_finished_at, nil)                # 종결 마킹 누락 상태로 스캔

    travel_to(Time.zone.parse("2026-11-19 14:00")) do                # promise_d1 도래일
      logs = dispatched_logs_for(invoice)
      assert logs.any? { |log| log.template_key == "promise_d1" && log.sent? }
    end

    assert_not invoice.reload.sequence_finished?                     # 약속 트랙 진행 중 — 종결 아님
  end

  test "종결 청구에 새 약속 후 재개하면 스캔이 약속 트랙 스텝을 정상 발송한다 (Q46·REM-13 재개)" do
    invoice = create_reminder_invoice(user: users(:delta), client: clients(:delta_main),
                                      due_on: Date.new(2026, 10, 20))
    travel_to(MONDAY_2PM) do
      MessageLog.create!(invoice: invoice, user: invoice.user, template_key: "final_d14",
                         recipient_role: :debtor, status: :sent, origin: :manual)
      invoice.finish_sequence!
      create_promise(invoice, kind: :date_selected, promised_on: Date.new(2026, 11, 20))
    end

    travel_to(Time.zone.parse("2026-11-19 14:00")) do
      assert_equal true, DispatchService.new.restartable?(invoice)
      assert invoice.restart_sequence!
      logs = dispatched_logs_for(invoice)
      assert logs.any? { |log| log.template_key == "promise_d1" && log.sent? }
    end

    assert_not invoice.reload.sequence_finished?
  end

  private

  def debtor_new_logs(invoice)
    MessageLog.where(invoice_id: invoice.id, recipient_role: :debtor,
                     created_at: TUESDAY_2PM.all_day)
  end
  end
end
