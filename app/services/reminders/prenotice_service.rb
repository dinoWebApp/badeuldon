# 사전통보 스캔(F-REM — REM-11·NOTI-1) — 평일 09:00(Reminders::PrenoticeJob). 오늘(소급 창
# 포함) 발송 예정인 연체·도과 단계 스텝을 보유한 청구의 U1에게 noti_prenotice를 먼저 보내
# 14시 발송 전 취소 창(REM-11 — 원클릭 마감·보류로 오발송 차단)을 제공하고, 다음 실행일까지
# 만기 도래하는 청구의 U1에게 만기 임박 알림을 보낸다(NOTI-1) — 같은 회원·같은 만기일 2건
# 이상은 묶음 템플릿 noti_due_soon_group 1통(Q43 — 묶음 템플릿이 credentials에 등록돼 있을
# 때만. DueSoonGroupService.registered?), 1건은 noti_due_soon 청구서별 1통. 카카오 템플릿
# 가변 반복 불가로 묶음 전 개별 발송이었던 것의 운영 실측 개선(2026-12-07).
# 발송 예정 판정은 Reminders::DispatchService.steps_due_today(발송 스캔과 동일 소급 창·
# 미발송 판정)의 단일 진입점을 쓴다(C-2 — 주말 nominal의 월요일 소급분도 09시 통보가
# 커버하고, 14시 발송과 같은 모집단을 안다). 대상 모집합은 발송 스캔과 동일한
# reminders_dispatchable이며, noti_prenotice는 실제 발송이 일어날 건(자격 있음 — REM-8)만
# 알린다. 여기에 **실제 발송 시각 정합**(REM-11 확정 2026-11-26)을 더한다 — steps_due_today가
# 비어 있지 않아도 각 template_key의 실제 발송 예정 시각(Reminders::SendSchedule.send_at_for
# — 재예약 슬롯 또는 회원 REM-3 창에 비춘 다음 스캔 시각)이 **오늘**인 스텝이 하나라도 있을
# 때만 통보한다. 14시 스캔이 reschedule!로 다른 날·시각으로 미루는 회원(종료 14시·시작 15시·
# 비허용 요일·주말 소급분)의 건을 "오늘 발송 예정"으로 알리지 않는다 — 대시보드
# 「오늘 발송 예정」 카드(DASH-2)와 같은 판정을 공유한다. 무상태 스캔 — 재실행은
# scheduled_at(당일 09시) 기준 멱등 흡수된다(SendService).
module Reminders
  class PrenoticeService
    # Q38(2026-12-02) — 대상별 오류 격리 후 1건 이상 실패가 누적됐을 때 잡 재시도 신호용 오류.
    # 재실행은 당일 09시(scheduled_at) 기준 멱등 흡수된다.
    class PartialFailureError < RuntimeError; end

    # Q38(2026-12-02) — 같은 회원 번호로 나가는 사전통보·만기 임박 알림의 간격(1분 3통 제한 회피).
    PHONE_INTERVAL_SECONDS = 20

    # client — 솔라피 래퍼 주입 지점(W-7 — U1 향 통보까지 전 경로 stub 주입 가능하게
    # NotifyUserService로 전달). 미주입 시 SendService가 기본 래퍼를 지연 생성한다.
    def initialize(client: nil)
      @client = client
    end

    def call
      phone_counts = Hash.new(0)
      failures = []
      notify_prenotice_targets(phone_counts, failures)
      notify_due_soon_targets(phone_counts, failures)
      raise PartialFailureError, "#{failures.size}건의 사전통보 발송이 실패했습니다" if failures.any?
    end

    private

    def notify_prenotice_targets(phone_counts, failures)
      scanner = Reminders::DispatchService.new
      dispatchable.find_each do |invoice|
        due_keys = scanner.steps_due_today(invoice)
        next if due_keys.empty?
        next unless invoice.user.reminder_eligible?  # REM-8 — 발송 예정이 없는 건은 통보도 없다
        next unless today_send?(invoice, due_keys)   # REM-11 정합 — 실제 발송일이 오늘이 아닌 건은 "오늘 예정" 통보 금지

        deliver_notice(invoice, "noti_prenotice", phone_counts, failures)
      end
    end

    # steps_due_today의 스텝 중 실제 발송 예정 시각이 오늘인 것이 하나라도 있는가 —
    # Dashboards::ReminderActionsService(「오늘 발송 예정」 카드)와 같은 산정(Reminders::SendSchedule
    # 단일 출처)을 쓴다. 한 청구에서 두 스텝이 갈라져도(하나는 오늘·하나는 이월) 오늘 스텝이
    # 있으면 통보한다 — 14시 스캔도 그 스텝을 오늘 발송하므로 취소 창(REM-11)이 유효하다.
    def today_send?(invoice, due_keys)
      due_keys.any? do |template_key|
        Reminders::SendSchedule.send_at_for(user: invoice.user, invoice: invoice,
                                            template_key: template_key).to_date == Date.current
      end
    end

    # NOTI-1 — 만기 임박 요약(정보성 — 플랜·자격 무관, 청구서별 1통). 다음 실행일(다음 평일)
    # 까지 만기 도래 건 전부를 커버한다(W-3 — 금요일 아침이 토·일·월 만기분을 묶어 선행
    # 통보한다. 통보 잡 공백(주말)으로 만기가 흘러도 통보 없이 지나가지 않는다).
    def notify_due_soon_targets(phone_counts, failures)
      dispatchable.where(due_on: due_soon_range).group_by { |invoice| [ invoice.user_id, invoice.due_on ] }
                  .each_value do |invoices|
        if invoices.size >= 2 && Reminders::DueSoonGroupService.registered?
          deliver_grouped_notice(invoices, phone_counts)
        else
          invoices.each { |invoice| deliver_notice(invoice, "noti_due_soon", phone_counts, failures) }
        end
      end
    end

    # §7 82(Q43) — 같은 회원·같은 만기일 묶음 1통. 당일 멱등은 기준 청구(id가 가장 작은 청구)·
    # noti_due_soon_group·당일 09시 키로 본다(청구별 경로의 already_sent_today?와 같은 규칙).
    # 간격은 청구별 경로와 같은 번호 카운터를 쓴다(Q38).
    def deliver_grouped_notice(invoices, phone_counts)
      lead = invoices.min_by(&:id)
      return if already_sent_today?(lead, Reminders::DueSoonGroupService::TEMPLATE_KEY)

      delay = next_delay_for(lead.user.phone, phone_counts)
      Reminders::DueSoonGroupJob.set(wait: delay).perform_later(invoices.map(&:id), today_at_9.iso8601)
    end

    def deliver_notice(invoice, template_key, phone_counts, failures)
      return if already_sent_today?(invoice, template_key)

      delay = next_delay_for(invoice.user.phone, phone_counts)
      Reminders::NotifyUserService.new(invoice: invoice, template_key: template_key,
                                       scheduled_at: today_at_9, wait: delay,
                                       client: @client).call
    rescue Solapi::ApiError => e
      Rails.logger.warn("[PrenoticeService] invoice=#{invoice.id} #{e.code}")
      failures << e
    end

    def already_sent_today?(invoice, template_key)
      MessageLog.exists?(invoice_id: invoice.id, template_key: template_key,
                         recipient_role: :user, scheduled_at: today_at_9, status: :sent)
    end

    def next_delay_for(phone, phone_counts)
      digits = phone.to_s.gsub(/\D/, "")
      return 0.seconds if digits.empty?

      index = phone_counts[digits]
      phone_counts[digits] = index + 1
      (index * PHONE_INTERVAL_SECONDS).seconds
    end

    def dispatchable
      Invoice.reminders_dispatchable.includes(:user)
    end

    # 내일부터 다음 실행일(다음 평일)까지의 만기일 범위 — 평일 잡은 매일 실행되므로
    # 월~목은 내일(=다음 실행일) 1일, 금요일은 토·일·월 3일이다.
    def due_soon_range
      tomorrow = Date.current + 1.day
      next_run = tomorrow
      next_run += 1.day while next_run.saturday? || next_run.sunday?
      tomorrow..next_run
    end

    # 당일 재실행 멱등의 기준값 — 같은 날 재실행은 같은 scheduled_at이라 흡수되고, 다른 날·다른
    # 스텝의 사전통보는 새 이력이 된다(SendService의 U1 향 scheduled_at 판정).
    def today_at_9
      Time.current.change(hour: Reminders::SendService::WINDOW_START_HOUR, min: 0, sec: 0, usec: 0)
    end
  end
end
