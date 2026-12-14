module App
  # F-REM 화면 공용(REM-6/7/8·VIEW-7) — 알림톡 템플릿 한글 라벨·발송 상태 배지·스킵 사유 문구·
  # 안내 상태 배지의 단일 출처. 뷰와 컨트롤러 플래시(`helpers.` 프록시)가 함께 사용한다.
  # 라벨 상수·문구의 원본은 MessageLog(모델)로 옮겨졌다 — CSV 내보내기(SEC-4)·알림톡 변수가
  # 함께 쓰므로 헬퍼는 모델 상수에 위임만 한다(출력은 기존과 동일).
  module RemindersHelper
    TEMPLATE_LABELS = MessageLog::TEMPLATE_LABELS
    SKIP_REASON_LABELS = MessageLog::SKIP_REASON_LABELS

    def message_template_label(template_key)
      MessageLog.template_label(template_key)
    end

    def message_log_skip_reason(error_code)
      MessageLog.skip_reason_label(error_code)
    end

    # REM-6 — 발송 상태 배지(DESIGN-2 상태색 3종 준용: 성공 녹색·실패 주황·예정/제외 중립).
    # 라벨은 MessageLog::STATUS_LABELS 단일 출처를 쓴다.
    def message_log_status_badge(log)
      tone_by_status = {
        "pending" => "bg-stone-100 text-stone-600 ring-1 ring-inset ring-stone-200",
        "sent" => "bg-green-50 text-green-700 ring-1 ring-inset ring-green-200",
        "failed" => "bg-orange-50 text-orange-600 ring-1 ring-inset ring-orange-200",
        "skipped" => "bg-stone-100 text-stone-500 ring-1 ring-inset ring-stone-200"
      }
      label = MessageLog::STATUS_LABELS.fetch(log.status)
      tone = tone_by_status.fetch(log.status)
      content_tag :span, label,
                  class: "inline-flex items-center rounded-full px-2.5 py-1 text-xs font-bold #{tone}"
    end

    # 발송 이력 한 줄의 수신자·경로 표기 — 거래처 향은 자동/직접(origin)을 함께 안내한다(REM-8).
    def message_log_channel_label(log)
      if log.user?
        "나에게 알림"
      elsif log.manual?
        "거래처 · 직접 발송"
      else
        "거래처 · 자동 발송"
      end
    end

    # REM-7·VIEW-7 — 청구서의 안내 상태 배지 묶음(수신거부 주황·보류/종결 중립·진행 녹색).
    # PLAN-3·Q28·W-4 — cap_reached(상한 도달)는 종결 마킹과 별개 상태라 배지로 표기한다
    # (종결과 같은 중립 톤). 상한 도달은 「자동 안내 중」 배지와 양립하지 않는다 — 실제로는
    # 모든 자동·직접 발송이 막혀 있으므로 진행 녹색 배지를 내지 않는다. 판정값은 컨트롤러
    # 컨텍스트(RemindersContext — @reminder_cap_reached)로 전달받는다(뷰 쿼리 금지).
    # 상한 배지는 미수 청구에만 붙인다 — 완납·무효 청구는 발송 대상이 아니다.
    def reminder_state_badges(invoice, cap_reached: false)
      badges = []
      active = invoice.unsettled?
      if invoice.client.refused?
        badges << [ "수신 거부", "bg-orange-50 text-orange-600 ring-1 ring-inset ring-orange-200" ]
      end
      if active && (invoice.reminders_suspended? || invoice.client.reminders_suspended?)
        badges << [ "보류", "bg-stone-100 text-stone-600 ring-1 ring-inset ring-stone-200" ]
      end
      # Q51 — 수금 완료 청구는 발송 대상이 아니므로 보류·종결 배지를 내지 않는다(수신 거부는 유지).
      badges << [ "종결", "bg-stone-100 text-stone-600 ring-1 ring-inset ring-stone-200" ] if active && invoice.sequence_finished?
      badges << [ "상한 도달", "bg-stone-100 text-stone-600 ring-1 ring-inset ring-stone-200" ] if cap_reached && invoice.unsettled?
      if badges.empty? && invoice.unsettled? && invoice.reminders_active?
        badges << [ "자동 안내 중", "bg-green-50 text-green-700 ring-1 ring-inset ring-green-200" ]
      end
      safe_join(badges.map { |label, tone| reminder_badge_span(label, tone) }, " ")
    end

    # REM-7·VIEW-7 — 거래처의 안내 상태 배지(상세 화면 공용).
    def client_reminder_badge(client)
      if client.refused?
        reminder_badge_span("수신 거부", "bg-orange-50 text-orange-600 ring-1 ring-inset ring-orange-200")
      elsif client.reminders_suspended?
        reminder_badge_span("보류", "bg-stone-100 text-stone-600 ring-1 ring-inset ring-stone-200")
      else
        reminder_badge_span("자동 안내 중", "bg-green-50 text-green-700 ring-1 ring-inset ring-green-200")
      end
    end

    private

    def reminder_badge_span(label, tone)
      content_tag :span, label,
                  class: "inline-flex items-center rounded-full px-2.5 py-1 text-xs font-bold #{tone}"
    end
  end
end
