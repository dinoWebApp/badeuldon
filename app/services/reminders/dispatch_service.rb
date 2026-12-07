# 스텝 산정·발송 스캔(F-REM — REM-2/3/4·PROMISE-3·REM-12/13·SHARE-5) — 매일 14:00 평일
# (Reminders::DispatchJob)이 호출하는 무상태 스캔. 스케줄을 저장하지 않고 오늘 도래한 스텝을
# 매번 재계산한다.
# - 기본 트랙: invoice_notice(만기 D-1) → confirm_d1|confirm_d1_opened(D+1 — 열람 이력 분기
#   REM-4·SHARE-5, 1회 발송 후 분기 고정) → requeue_d7(D+7) → final_d14(D+14 — 발송 성공 후
#   finish_sequence! REM-12, SendService 훅 — 수동 발송도 같은 훅으로 종결, §7 50 Q46)
# - 약속 트랙(PROMISE-3): 최신 약속(this_week·date_selected) 보유 건은 기본 트랙을 대체 →
#   promise_d1(약속일-1) → promise_overdue(약속일+1 — 발송 성공 후 종결 REM-13 + U1 통보
#   NOTI-1, SendService 훅 — 수동 발송도 같은 훅으로 종결하고 U1 통보는 자동 발송에서만,
#   §7 50 Q46). 재약속 시 최신 약속 기준으로 스텝이 재계산된다.
# - 소급 창(REM-3): 스텝은 nominal 날짜부터 다음 평일까지만 발송(토·일 스텝의 자연 이연·장애
#   다음날 회복 허용). 넘어간 스텝은 PAST_WINDOW로 1회만 기록해 업그레이드 등으로 인한 과거
#   스텝 일괄 소급 발송을 차단한다.
# 스텝 산정의 단일 출처 — 오늘 발송 스텝 전체(scheduled_today_keys — DASH-2 카드·Q31 공용),
# 그 중 사전통보 대상(steps_due_today — REM-11 공용), 수동 발송 산정(manual_step_key —
# REM-8), 재개 가능 판정(restartable? — REM-12/13)이 모두 call의 발송 스캔과 같은
# steps_for·소급 창 판정을 공유한다(C-2·W-1 — 이원화 차단).
# 단 scheduled_today_keys는 여기에 상한 도달 필터(PLAN-3·Q28 — 도달 청구는 빈 배열)를 더한
# 산정이라 call의 스캔과 완전히 같지는 않다 — 14시 실제 스캔은 상한을 SendService 가드의
# CAP_REACHED skip 기록으로 남긴다(P4·W-3 마감 리뷰 2026-11-26 주석 정정).
module Reminders
  class DispatchService
    # 소급 창 경과 스텝의 스킵 사유(MessageLog.error_code)
    PAST_WINDOW = "PAST_WINDOW"
    # Q37(2026-12-02) — 기준일 문구("(내일)"·"어제가")가 박힌 단계의 기준일 경과 스킵 사유.
    DATE_BOUND_PASSED = "DATE_BOUND_PASSED"
    # Q37(2026-12-02) — 기준일 당일(nominal_on == today)에만 발송하는 단계. 하루라도 늦으면
    # 거짓 문구가 나가므로 소급 창 발송을 차단하고 DATE_BOUND_PASSED로 1회 기록한다.
    DATE_BOUND_KEYS = %w[ invoice_notice promise_d1 confirm_d1 confirm_d1_opened ].freeze
    # Q38(2026-12-02) — 같은 수신번호로 나가는 발송의 간격(1분 3통 제한 회피).
    PHONE_INTERVAL_SECONDS = 20
    # §7 78(Q41) — 발송 뒤 회원 향 약속 미이행 알림(noti_promise_unkept)이 따라나오는 단계.
    FOLLOW_UP_NOTICE_STEP = "promise_overdue".freeze
    # 기본 트랙의 연체 단계(REM-2) — D+1 분기 후보 템플릿
    CONFIRM_KEYS = %w[ confirm_d1 confirm_d1_opened ].freeze
    # REM-11 사전통보 대상 = 연체·도과 단계(D+1·D+7·D+14 상당). 만기 예정 안내(invoice_notice)
    # 와 약속 전날 안내(promise_d1)는 NOTI-1 만기 임박(noti_due_soon) 계열로 시점이 겹치며
    # "연체 단계" 명세(REM-11)에 없다. promise_overdue는 발송이 실제 일어나는 도과 단계라
    # 취소 창(REM-11) 보장을 위해 포함한다.
    PRENOTICE_KEYS = (%w[ requeue_d7 final_d14 promise_overdue ] + CONFIRM_KEYS).freeze
    # ── 발송 스캔 스케줄 상수(DASH-2 — 2026-11-26 리뷰 C-1·C-2 반영) ────────────────
    # config/recurring.yml의 reminders_dispatch 발송 잡("0 14 * * 1-5 Asia/Seoul")과 같아야
    # 하는 값 — 「오늘 발송 예정」 카드가 다음 스캔을 비춰 본 실제 예정 시각을 산정할 때 쓴다
    # (Dashboards::ReminderActionsService — TIME-1 KST). 어긋나면 카드와 실제 발송 모집합이
    # 갈라지므로 test/services/dashboards/reminder_actions_service_test.rb의 대조 테스트가
    # 설정 드리프트를 실패로 잡는다.
    SCAN_HOUR = 14
    SCAN_WDAYS = [ 1, 2, 3, 4, 5 ].freeze

    # client — 솔라피 래퍼 주입 지점(W-7 — 자동 스캔 경로까지 stub 주입 가능하게
    # perform_send가 SendService로 전달). 미주입 시 SendService가 기본 래퍼를 지연 생성한다.
    def initialize(client: nil)
      @client = client
    end

    def call
      phone_counts = Hash.new(0)
      dispatchable_invoices.find_each { |invoice| dispatch(invoice, phone_counts) }
    end

    # ── 공개 산정 진입점(발송 스캔과 동일 논리 — 이원화 금지) ──────────────────

    # 오늘(소급 창 포함) 발송될 시퀀스 스텝의 template_key 전체 — DASH-2 「오늘 발송 예정」 카드의
    # 공용 판정점(DASH-2·Q31 — 2026-11-26). 발송 스캔(call)이 실제 발송에 쓰는 steps_for·
    # 소급 창 판정과 같은 산정이며 PRENOTICE_KEYS 필터가 없어 만기 예고(invoice_notice)·
    # 약속 전날(promise_d1)까지 포함한다 — 화면의 "오늘 나갈 안내"가 14시 실제 발송과 같은
    # 모집합이 되게 한다(REM-11 당일 보류 창의 화면 진입점). 이미 발송된 단계(origin 무관 —
    # 수동 재발송분 포함, 약속 트랙은 최신 약속 이후 이력 기준 — §7 58)는 예정이 없으므로
    # 제외한다. DATE_BOUND_KEYS는 기준일 당일(nominal_on == today)만 포함한다(Q37).
    # 상한 도달 청구(PLAN-3·Q28 — Invoice#reminder_cap_reached?)는 발송 예정 스텝이 있어도
    # 빈 배열을 반환한다.
    def scheduled_today_keys(invoice)
      today = Date.current
      promise = latest_promise(invoice)
      due_steps = steps_for(invoice, promise: promise).filter_map do |template_key, nominal_on|
        since = promise_since(template_key, promise)
        next if step_sent?(invoice, template_key, since: since)

        template_key if step_due_today?(template_key, nominal_on, today)
      end
      return [] if due_steps.any? && invoice.reminder_cap_reached?

      due_steps
    end

    # 오늘(소급 창 포함) 발송 예정인 연체·도과 단계의 template_key 목록 — PrenoticeService의
    # 공용 판정점(REM-11·C-2). 오늘 발송 스텝 전체(scheduled_today_keys)에서 사전통보 대상
    # 키(PRENOTICE_KEYS)만 골라낸 산출이다.
    def steps_due_today(invoice)
      scheduled_today_keys(invoice).select { |template_key| PRENOTICE_KEYS.include?(template_key) }
    end

    # 수동 재개(REM-12·13) 가능 판정 — 종결 해소 시 발송될 미발송 스텝이 남아 있는가.
    # §7 58 — 종결(sequence_finished_at) 이후 새 약속이 등록됐으면 종결 마킹을 무시하고 새 약속
    # 트랙에 미발송 스텝(오늘 창 안 또는 아직 도래 전)이 남아 있는지로 판정한다.
    # 상한 도달 청구(PLAN-3·Q28)는 재개 불가다.
    def restartable?(invoice)
      return false if invoice.reminder_cap_reached?

      promise = latest_promise(invoice)
      return has_remaining_promise_step?(invoice, promise) if repromised_after_finish?(invoice, promise)

      !scheduled_today_keys(invoice).empty?
    end

    # 수동 발송(REM-8)의 "현재 상황에 맞는 다음 1통" — RemindersContext(컨트롤러 관심사)의
    # 단일 출처(W-1). 자동 스캔과 같은 트랙·분기 판정(latest_promise·confirm_template_key)을
    # 공유하며, 시점 버킷팅만 수동 특유다. "(내일)" 문구가 박힌 템플릿(invoice_notice·promise_d1)
    # 은 전날(D-1)에만 선택한다 — 만기가 멀리 남은 시점의 수동 발송에서 문구가 거짓이 되는
    # 운영 실측 결함 방지. 그 외 만기 전 구간은 SHARE-6 발행 안내(issue_notice — 날짜만 안내,
    # 어느 날 보내도 내용이 참)로 대체한다. 폴백 issue_notice는 만기 도과 구간에서 과거 만기일을
    # 안내하게 되므로 due >= today일 때만 허용한다(Phase 6 C-2). 약속 트랙에서 만기 도과 +
    # 약속 전날 이전(당일 포함) 창은 18종 중 참인 템플릿이 없어 nil을 반환한다 — 컨트롤러가
    # 안내 flash로 수렴(발송·기록 없음). 해당 창의 명세 공백은 오케스트레이터가 PRD에 기록
    # 예정. 수동 issue_notice는 템플릿 키가 달라 자동 스캔의 invoice_notice 멱등(step_sent?)
    # 과 무관 — D-1 도래 시 자동 안내는 정상 발송된다. 수동 발송의 총량 상한(템플릿 무관 —
    # PLAN-3 하드리밋)은 Reminders::SendService 가드가 확인한다.
    def manual_step_key(invoice)
      promise = latest_promise(invoice)
      # §7 50(Q46) — 마지막 단계를 이미 보낸 청구는 수동으로 보낼 단계가 없다(final_d14·
      # promise_overdue는 자동·수동 합쳐 1회).
      return nil if last_step_sent?(invoice, promise)

      if promise&.promised_on
        return "promise_d1" if promise.promised_on - 1 == Date.current
        return "promise_overdue" if promise.promised_on < Date.current
        return "issue_notice" if invoice.due_on >= Date.current
        return nil                                                       # 참인 템플릿 부재 창
      end

      due = invoice.due_on
      today = Date.current
      return "invoice_notice" if due - 1 == today
      return "issue_notice" if due >= today
      if due + 6 >= today
        confirm_template_key(invoice)
      elsif due + 13 >= today
        "requeue_d7"
      else
        "final_d14"
      end
    end

    # §7 50(Q46) — 트랙의 마지막 단계가 이미 발송됐는가. 기본 트랙은 final_d14, 약속 트랙은
    # 최신 약속 이후의 promise_overdue(§7 58 — 이전 약속에서 보낸 이력은 새 약속에 대해
    # "보냄"이 아니다).
    def last_step_sent?(invoice, promise = latest_promise(invoice))
      if promise&.promised_on
        step_sent?(invoice, "promise_overdue", since: promise.created_at)
      else
        step_sent?(invoice, "final_d14")
      end
    end

    # 실행 계층(SendService)의 Q37 2차 검증용 — 단계의 기준일(nominal)을 돌려준다.
    # DATE_BOUND_KEYS 밖의 키는 nil(검증 대상 아님).
    def nominal_on_for(invoice, template_key)
      steps_for(invoice)[template_key]
    end

  private

    # 가드의 상류 필터(Invoice.reminders_dispatchable) — 미수·링크 유효·보류/수신거부/종결 아님.
    # 마감 경합·자격·상한·발송 창은 SendService가 발송 직전 재확인한다(REM-11 취소 창 흡수).
    def dispatchable_invoices
      Invoice.reminders_dispatchable.includes(:client, :user, :view_events)
    end

    def dispatch(invoice, phone_counts)
      promise = latest_promise(invoice)
      # §7 50(Q46) — 마지막 단계를 이미 보낸 미종결 청구는 종결로 맞춘다(수동 발송 등 훅 밖에서
      # 보낸 과거 이력). 그 청구는 더 처리하지 않는다.
      return invoice.finish_sequence! if !invoice.sequence_finished? && last_step_sent?(invoice, promise)

      steps_for(invoice, promise: promise).each do |template_key, nominal_on|
        dispatch_step(invoice, template_key, nominal_on, promise, phone_counts)
      end
    end

    # 스텝 판정 — nominal(스텝 기준일)이 미래면 대기, 소급 창 경과면 PAST_WINDOW, DATE_BOUND
    # 단계가 기준일 경과(소급 창 안)면 DATE_BOUND_PASSED 기록, 발송 대상이면 번호별 20초 간격으로
    # DeliverJob을 enqueue한다(Q37·Q38).
    def dispatch_step(invoice, template_key, nominal_on, promise, phone_counts)
      today = Date.current
      return if nominal_on > today  # 아직 도래하지 않은 스텝

      since = promise_since(template_key, promise)
      if today > window_end(nominal_on)
        record_past_window_skip(invoice, template_key, since: since)
      elsif DATE_BOUND_KEYS.include?(template_key) && nominal_on < today
        record_date_bound_skip(invoice, template_key, since: since)
      else
        return if step_sent?(invoice, template_key, since: since)

        enqueue_send(invoice, template_key, phone_counts)
      end
    end

    # Q38(2026-12-02) — 같은 채무자 번호로 나가는 발송을 20초 간격(0·20·40초…)으로 분산 enqueue.
    def enqueue_send(invoice, template_key, phone_counts)
      delay = next_delay_for(invoice.client.phone, phone_counts)
      follow_up_at = reserve_follow_up_slot(invoice, template_key, phone_counts)
      Reminders::DeliverJob.set(wait: delay).perform_later(
        invoice.id, template_key, "debtor", "auto", nil, follow_up_at&.iso8601
      )
    end

    # §7 78(Q41) — promise_overdue은 발송 뒤 회원 향 약속 미이행 알림이 따라나므로, 그 알림이 쓸
    # 회원 번호의 간격 슬롯을 스캔 시점에 함께 예약한다(Q38 — 거래처 번호만 세면 뒤따르는 회원
    # 알림이 간격 산정 밖에서 같은 번호 한도에 걸린다). 예약한 절대 시각을 잡 인자로 넘기고
    # SendService가 그 시각까지 기다려 enqueue한다. 대상 단계가 아니면 nil.
    def reserve_follow_up_slot(invoice, template_key, phone_counts)
      return nil unless template_key == FOLLOW_UP_NOTICE_STEP

      delay = next_delay_for(invoice.user.phone, phone_counts)
      delay.from_now if delay.positive?
    end

    def next_delay_for(phone, phone_counts)
      digits = phone.to_s.gsub(/\D/, "")
      return 0.seconds if digits.empty?

      index = phone_counts[digits]
      phone_counts[digits] = index + 1
      (index * PHONE_INTERVAL_SECONDS).seconds
    end

    # ── 스텝 산정 ────────────────────────────────────────────────────────────
    # 한 청구서는 한 번에 하나의 트랙만(ALIMTALK_TEMPLATES 발송 트랙) — 최신 약속이 있으면
    # 약속 트랙이 기본 트랙을 대체한다(PROMISE-3 기존 시퀀스 중단). promised_on이 비어 있는
    # 이력 데이터는 스텝 산정 불가 — 기본 트랙으로 되돌린다(스캔 방어).
    def steps_for(invoice, promise: latest_promise(invoice))
      return promise_steps(promise) if promise&.promised_on

      base_steps(invoice)
    end

    def base_steps(invoice)
      due = invoice.due_on
      {
        "invoice_notice" => due - 1,
        confirm_template_key(invoice) => due + 1,
        "requeue_d7" => due + 7,
        "final_d14" => due + 14
      }
    end

    # REM-4·SHARE-5 — D+1 분기: 미발송이면 현재 열람 이력 기준(미열람 confirm_d1·열람
    # confirm_d1_opened). 한 번 발송되면 같은 템플릿을 유지한다 — 발송 후 열림이 바뀌어 다른
    # 분기 템플릿이 D+1에 재발송되는 것을 막는다(SEC-5 동일 단계 1회). 발송 여부 판정은
    # origin 무관이다(C-1 — 수동 재발송이 보낸 분기도 확정으로 본다).
    def confirm_template_key(invoice)
      sent = MessageLog.find_by(invoice_id: invoice.id, recipient_role: :debtor,
                                template_key: CONFIRM_KEYS, status: :sent)
      return sent.template_key if sent

      invoice.view_events.any? ? "confirm_d1_opened" : "confirm_d1"
    end

    # 이 단계가 이미 발송됐는가 — origin 무관(수동 재발송분 포함 — SEC-5·C-1). U1 향은
    # 단계별 반복이 정상이라 채무자 향만 판정한다. 약속 트랙 단계는 since(최신 약속 시각) 이후
    # 이력만 인정한다(§7 58).
    def step_sent?(invoice, template_key, since: nil)
      MessageLog.where(invoice_id: invoice.id, template_key: template_key,
                       recipient_role: :debtor, status: :sent)
                .created_since(since)
                .exists?
    end

    def promise_since(template_key, promise)
      return nil unless MessageLog::PROMISE_TEMPLATE_KEYS.include?(template_key)

      promise&.created_at
    end

    def step_due_today?(template_key, nominal_on, today)
      return nominal_on == today if DATE_BOUND_KEYS.include?(template_key)

      nominal_on <= today && today <= window_end(nominal_on)
    end

    def repromised_after_finish?(invoice, promise)
      promise&.promised_on.present? &&
        invoice.sequence_finished_at.present? &&
        invoice.sequence_finished_at < promise.created_at
    end

    def has_remaining_promise_step?(invoice, promise)
      today = Date.current
      promise_steps(promise).any? do |template_key, nominal_on|
        next false if step_sent?(invoice, template_key, since: promise.created_at)

        nominal_on > today || step_due_today?(template_key, nominal_on, today)
      end
    end

    def promise_steps(promise)
      { "promise_d1" => promise.promised_on - 1,
        "promise_overdue" => promise.promised_on + 1 }
    end

    def latest_promise(invoice)
      invoice.promises
             .where(kind: Promise.kinds.slice(:this_week, :date_selected).values)
             .order(:created_at, :id).last
    end

    # ── 소급 창 ─────────────────────────────────────────────────────────────
    # 소급 허용 마지막 날 = nominal 다음 날부터 첫 평일(토→월·일→월·평일→익일 평일).
    # 평일 전용 cron이므로 주말 스텝은 이 창 안에서 월요일에 자연 이연된다.
    def window_end(nominal_on)
      date = nominal_on + 1.day
      date += 1.day while date.saturday? || date.sunday?
      date
    end

    # 소급 창 경과 스텝 — 발송 차단 사실을 이력당 1회만 기록한다(어떤 경로의 기록이든 이
    # 단계의 기록이 있으면 재기록하지 않는다 — C-1 정합·매일의 재기록 churn 방지). P4 —
    # 스킵도 발송 이력이다.
    def record_past_window_skip(invoice, template_key, since: nil)
      record_skip_once(
        invoice, template_key,
        error_code: PAST_WINDOW,
        error_message: "발송 가능 시점(스텝 기준일부터 다음 평일)이 경과하여 소급 발송을 차단했습니다",
        since: since
      )
    end

    # Q37(2026-12-02) — 기준일 문구가 박힌 단계가 기준일 다음 날에 걸린 경우 이력당 1회 기록.
    def record_date_bound_skip(invoice, template_key, since: nil)
      record_skip_once(
        invoice, template_key,
        error_code: DATE_BOUND_PASSED,
        error_message: "기준일 당일 발송 단계의 날짜가 경과하여 소급 발송을 차단했습니다",
        since: since
      )
    end

    def record_skip_once(invoice, template_key, error_code:, error_message:, since: nil)
      return if step_logged?(invoice, template_key, since: since)

      MessageLog.create!(
        invoice_id: invoice.id, user_id: invoice.user_id, recipient_role: :debtor,
        origin: :auto, status: :skipped, template_key: template_key,
        error_code: error_code, error_message: error_message
      )
    rescue ActiveRecord::RecordNotUnique
      nil  # 극단 경합 방어 — 기록이 겹치면 선점 기록이 존재하는 것이므로 무시한다
    end

    def step_logged?(invoice, template_key, since: nil)
      keys = CONFIRM_KEYS.include?(template_key) ? CONFIRM_KEYS : template_key
      MessageLog.where(invoice_id: invoice.id, template_key: keys, recipient_role: :debtor)
                .created_since(since)
                .exists?
    end
  end
end
