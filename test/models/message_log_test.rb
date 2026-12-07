require "test_helper"

# 발송 이력 모델(F-REM — REM-6·P4·SEC-5·PLAN-3) — enum 3종·소유자 일치 검증·상한 카운트·
# pending 슬롯 부분 유니크 인덱스(origin 무관 — C-1 회귀 방지). 시나리오 기준:
# _workspace/03_implementation.md Rule ID 매핑표, _workspace/05_review.md §Tester 6·7.
class MessageLogTest < ActiveSupport::TestCase
  fixtures :invoices, :users, :clients

  # ── enum·기본값 ──

  test "신규 이력은 채무자·자동·pending이 기본값이다 (REM-6)" do
    log = MessageLog.new(invoice: invoices(:delta_issued), user: users(:delta),
                         template_key: "confirm_d1")

    assert_predicate log, :debtor?
    assert_predicate log, :auto?
    assert_predicate log, :pending?
  end

  test "recipient_role·origin·status enum은 채무자/사용자·자동/수동·4상태를 갖는다 (REM-6·REM-8)" do
    assert_equal({ "debtor" => 0, "user" => 1 }, MessageLog.recipient_roles)
    assert_equal({ "auto" => 0, "manual" => 1 }, MessageLog.origins)
    assert_equal({ "pending" => 0, "sent" => 1, "failed" => 2, "skipped" => 3 },
                 MessageLog.statuses)
  end

  # ── PLAN-3 상한 산정 기준 ──

  test "시퀀스성 템플릿 키는 7종이며 1회성·U1 알림은 제외다 (PLAN-3·Q10)" do
    expected = %w[
      invoice_notice confirm_d1 confirm_d1_opened requeue_d7 final_d14
      promise_d1 promise_overdue
    ]
    assert_equal expected.sort, MessageLog::SEQUENCE_TEMPLATE_KEYS.sort
    assert_not_includes MessageLog::SEQUENCE_TEMPLATE_KEYS, "issue_notice"
    assert_not_includes MessageLog::SEQUENCE_TEMPLATE_KEYS, "partial_paid"
    assert_not_includes MessageLog::SEQUENCE_TEMPLATE_KEYS, "paid_thanks"
    assert_not_includes MessageLog::SEQUENCE_TEMPLATE_KEYS, "noti_prenotice"
  end

  test "시퀀스 상한은 5통이다 (PLAN-3·REM-12 하드리밋)" do
    assert_equal 5, MessageLog::SEQUENCE_CAP
  end

  test "cap_sent_count는 시퀀스성 sent(자동·수동)과 수동 1회성 sent를 세고 자동 1회성·U1 향·skipped는 제외한다 (PLAN-3·Q11·Q28)" do
    invoice = invoices(:delta_issued)
    MessageLog.create!(invoice: invoice, user: users(:delta),
                       template_key: "confirm_d1", status: :sent)                    # 자동 시퀀스성 — 셈
    MessageLog.create!(invoice: invoice, user: users(:delta),
                       template_key: "requeue_d7", status: :sent, origin: :manual)   # 수동 시퀀스성 — 셈
    MessageLog.create!(invoice: invoice, user: users(:delta),
                       template_key: "issue_notice", status: :sent, origin: :manual) # 수동 1회성 — 셈(Q11)
    # 집계 밖 4종 — U1 향·자동 1회성 2종·미발송(skipped)
    MessageLog.create!(invoice: invoice, user: users(:delta),
                       template_key: "noti_prenotice", recipient_role: :user, status: :sent)
    MessageLog.create!(invoice: invoice, user: users(:delta),
                       template_key: "issue_notice", status: :sent)                  # 자동 1회성 — 밖(Q10)
    MessageLog.create!(invoice: invoice, user: users(:delta),
                       template_key: "paid_thanks", status: :sent)                   # 자동 1회성 — 밖(Q10)
    MessageLog.create!(invoice: invoice, user: users(:delta),
                       template_key: "final_d14", status: :skipped, error_code: "PAST_WINDOW")

    assert_equal 3, MessageLog.cap_sent_count(invoice.id)
    # 자동분(origin=auto)은 시퀀스성만 집계된다 — 자동 1회성 issue_notice·paid_thanks 미포함(Q10)
    assert_equal %w[confirm_d1], MessageLog.counted_for_cap(invoice.id).where(origin: :auto)
                                        .order(:id).pluck(:template_key)
  end

  test "상한 카운트는 청구서별로 격리된다 (PLAN-3)" do
    other = invoices(:delta_viewed)
    MessageLog.create!(invoice: other, user: users(:delta),
                       template_key: "confirm_d1", status: :sent)

    assert_equal 0, MessageLog.cap_sent_count(invoices(:delta_issued).id)
    assert_equal 1, MessageLog.cap_sent_count(other.id)
  end

  # ── 검증 ──

  test "template_key는 필수다 (REM-6)" do
    log = MessageLog.new(invoice: invoices(:delta_issued), user: users(:delta))
    assert_not_predicate log, :valid?
    assert log.errors.of_kind?(:template_key, :blank)
  end

  test "이력 소유자는 청구서 소유자와 일치해야 한다 (데이터 무결성)" do
    forged = MessageLog.new(invoice: invoices(:delta_issued), user: users(:gamma),
                            template_key: "confirm_d1")
    assert_not_predicate forged, :valid?
    assert forged.errors[:user_id].any?

    owned = MessageLog.new(invoice: invoices(:delta_issued), user: users(:delta),
                           template_key: "confirm_d1")
    assert_predicate owned, :valid?
  end

  # ── SEC-5 pending 슬롯 유니크 인덱스(C-1 — origin 무관 1개) ──

  test "동일 청구·동일 단계의 pending 슬롯은 origin이 달라도 1개다 (SEC-5·C-1 회귀)" do
    invoice = invoices(:delta_issued)
    MessageLog.create!(invoice: invoice, user: users(:delta),
                       template_key: "confirm_d1", origin: :manual, status: :pending)

    assert_raises(ActiveRecord::RecordNotUnique) do
      MessageLog.create!(invoice: invoice, user: users(:delta),
                         template_key: "confirm_d1", origin: :auto, status: :pending)
    end
  end

  test "sent·failed·skipped 이력은 pending 인덱스 밖이라 이력 누적이 허용된다 (C-1·REM-6)" do
    invoice = invoices(:delta_issued)
    MessageLog.create!(invoice: invoice, user: users(:delta),
                       template_key: "confirm_d1", status: :sent)

    assert_nothing_raised do
      MessageLog.create!(invoice: invoice, user: users(:delta),
                         template_key: "confirm_d1", status: :sent, origin: :manual)
    end
    assert_equal 2, MessageLog.where(invoice_id: invoice.id).count
  end

  test "다른 단계의 pending 슬롯은 동시에 존재할 수 있다 (SEC-5 — 슬롯은 단계별)" do
    invoice = invoices(:delta_issued)

    assert_nothing_raised do
      MessageLog.create!(invoice: invoice, user: users(:delta),
                         template_key: "confirm_d1", status: :pending)
      MessageLog.create!(invoice: invoice, user: users(:delta),
                         template_key: "requeue_d7", status: :pending)
    end
  end

  test "U1 향 pending은 pending 인덱스 밖이라 반복 기록이 허용된다 (SEC-5 — 단계별 반복 정상)" do
    invoice = invoices(:delta_issued)

    assert_nothing_raised do
      2.times do
        MessageLog.create!(invoice: invoice, user: users(:delta),
                           template_key: "noti_prenotice", recipient_role: :user,
                           status: :pending, scheduled_at: Time.current)
      end
    end
  end

  test "variables는 JSON으로 직렬화·복원된다 (REM-6 변수 스냅샷)" do
    invoice = invoices(:delta_issued)
    log = MessageLog.create!(invoice: invoice, user: users(:delta), template_key: "confirm_d1",
                             status: :sent, variables: { "금액" => "220,000" })

    assert_equal({ "금액" => "220,000" }, log.reload.variables)
  end

  # ── §7 81(Q42) — single_subject의 반복 청구 대상 확장 ──

  def recurring_schedule(user = users(:gamma))
    RecurringInvoice.new(
      user: user, client: clients(:gamma_main), day_of_month: 10,
      tax_mode: :separate, withholding_enabled: true
    ).tap do |schedule|
      schedule.items.build(name: "월정액", quantity: 1, unit_price: 100_000)
      schedule.save!
    end
  end

  test "반복 청구만 지정한 이력은 유효하다 (Q42 — 첫 발행 보류 통보)" do
    log = MessageLog.new(user: users(:gamma), recurring_invoice: recurring_schedule,
                         recipient_role: :user, template_key: "noti_recurring_held")

    assert_predicate log, :valid?
  end

  test "청구서·반복 청구를 둘 이상 지정한 이력은 무효다 (single_subject)" do
    schedule = recurring_schedule
    log = MessageLog.new(user: users(:gamma), invoice: invoices(:delta_issued),
                         recurring_invoice: schedule, template_key: "noti_recurring_held")

    assert_not_predicate log, :valid?
    assert log.errors[:ticket_id].any?
  end

  test "대상을 하나도 지정하지 않은 이력은 무효다 (digest 제외 — single_subject)" do
    log = MessageLog.new(user: users(:gamma), recipient_role: :user,
                         template_key: "noti_recurring_held")

    assert_not_predicate log, :valid?
    assert log.errors[:ticket_id].any?
  end

  test "digest=true는 대상 없이도 유효하다 (NOTI-2 예외 유지)" do
    log = MessageLog.new(user: users(:gamma), digest: true, recipient_role: :user,
                         template_key: "noti2_weekly_digest", scheduled_at: Time.current)

    assert_predicate log, :valid?
  end

  # ── T0 라벨 단일 출처(REM-6) — 화면·CSV 내보내기(SEC-4)·알림톡 변수가 모델 상수를 함께 쓴다 ──

  test "TEMPLATE_LABELS 대표값 25종과 template_label 미지 키 원문 폴백 (T0·REM-6)" do
    assert_equal 25, MessageLog::TEMPLATE_LABELS.size
    assert_equal "만기 예정 안내", MessageLog.template_label("invoice_notice")
    assert_equal "최종 안내(만기 14일 후)", MessageLog.template_label("final_d14")
    assert_equal "주간 수금 요약", MessageLog.template_label("noti2_weekly_digest")
    assert_equal "가입 인증번호", MessageLog.template_label("phone_verification")
    assert_equal "unknown_key", MessageLog.template_label("unknown_key"), "미지 키는 원문 폴백이다"
    assert_equal "future_key", MessageLog.template_label("future_key")
  end

  test "SKIP_REASON_LABELS 9종·skip_reason_label 폴백은 '안내' 어휘를 유지한다 (T0·REM-2)" do
    assert_equal 9, MessageLog::SKIP_REASON_LABELS.size
    assert_equal "거래처가 추가 안내 수신을 거부하여 발송하지 않았습니다",
                 MessageLog.skip_reason_label("REFUSED")
    assert_equal "청구 건당 발송 상한(5통)에 도달하여 발송하지 않았습니다",
                 MessageLog.skip_reason_label("CAP_REACHED")
    assert_equal "안내 예정일이 지나 더 이상 이 안내를 보내지 않습니다",
                 MessageLog.skip_reason_label("DATE_BOUND_PASSED")
    # 미지 사유 폴백 — 보수적 기본 문구 '발송하지 않았습니다'(모델 주석의 '안내' 어휘 유지 판정)
    assert_equal "발송하지 않았습니다", MessageLog.skip_reason_label("UNKNOWN_CODE")
    assert_equal "발송하지 않았습니다", MessageLog.skip_reason_label("NEW_CODE")
  end

  test "STATUS·RECIPIENT_ROLE·ORIGIN 라벨 상수는 CSV·배지가 쓰는 대표값을 갖는다 (T0)" do
    assert_equal({ "pending" => "예정", "sent" => "발송됨", "failed" => "실패", "skipped" => "제외" },
                 MessageLog::STATUS_LABELS)
    assert_equal({ "debtor" => "거래처", "user" => "회원" }, MessageLog::RECIPIENT_ROLE_LABELS)
    assert_equal({ "auto" => "자동", "manual" => "직접" }, MessageLog::ORIGIN_LABELS)
  end
end
