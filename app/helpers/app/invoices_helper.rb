module App
  # 청구서 화면(목록·상세·대시보드) 공통 — INV-4 상태 뱃지(DESIGN-2 상태색·DESIGN-5).
  # 연체는 enum이 아니라 만기일 비교 파생 판정(결정 #2)으로 뱃지를 결정한다.
  module InvoicesHelper
    # SHARE-2 — 링크 만료 임박 안내 시작 시점(만료 7일 전)
    LINK_EXPIRY_SOON_DAYS = 7
    # REM-6(§7 27) — 솔라피 동일 수신번호 반복 발송 거부(HTTP_400)의 사용자 안내 문구.
    SAME_NUMBER_RATE_LIMIT_NOTICE =
      "같은 번호로 간 안내가 많아 잠시 거부되었습니다. 잠시 뒤 다시 보내 주세요."

    # 상태 뱃지 — 연체 주황 / 대기·약속 중립 / 수금 완료 녹색 / 초안·무효 회색
    def invoice_status_badge(invoice)
      label, tone = invoice_badge_spec(invoice)
      content_tag :span, label, class: "inline-flex items-center rounded-full px-2.5 py-1 text-xs font-bold #{tone}"
    end

    # CLIENT-2 — 품목 라이브러리를 폼 Stimulus 컨트롤러에 전달한다(선택 시 설명·단가 프리필).
    def invoice_library_json(items)
      items.map { |item| { id: item.id, name: item.name, unit_price: item.unit_price } }.to_json
    end

    # SHARE-2 — 링크 만료 상태 안내(유효기간 = 만기일 후 60일, token_expires_at end_of_day).
    # 만료 7일 전부터 「만료 임박」, 경과 시 「링크 만료」. 정상이면 nil(표기 없음).
    def link_expiry_notice(invoice)
      expires_at = invoice.token_expires_at
      return nil if expires_at.nil? || expires_at > LINK_EXPIRY_SOON_DAYS.days.from_now

      if expires_at > Time.current
        { label: "만료 임박", tone: "text-stone-500",
          text: "#{display_date(expires_at.to_date)}까지 열람할 수 있습니다." }
      else
        { label: "링크 만료", tone: "text-orange-600",
          text: "유효기간(만기일 + 60일)이 지났습니다." }
      end
    end

    # REM-6(§7 27) — 솔라피 동일 수신번호 반복 거부 실패 여부.
    def message_log_same_number_rate_limited?(log)
      log.failed? && log.error_code == "HTTP_400" && log.error_message.to_s.include?("동일 수신번호")
    end

    # REM-6(§7 27) — 발송 이력 실패 문구. 동일 수신번호 반복 거부는 솔라피 원문 대신 쉬운 말로 안내한다.
    def message_log_failure_message(log)
      return SAME_NUMBER_RATE_LIMIT_NOTICE if message_log_same_number_rate_limited?(log)

      log.error_message.presence || "발송에 실패했습니다"
    end

    # REM-6·REM-8(§7 27) — 동일 번호 반복 거부로 실패한 채무자 향 단계의 「다시 보내기」 노출 여부.
    # remind 액션(unsettled 스코프·가드·상한)과 정합해 죽은 버튼이 생기지 않게 한다.
    def message_log_retryable?(log, invoice:, cap_reached:, manual_cap_reached:, manual_template_key:)
      message_log_same_number_rate_limited?(log) &&
        log.debtor? &&
        invoice.unsettled? &&
        invoice.reminders_active? &&
        !cap_reached &&
        !manual_cap_reached &&
        manual_template_key.present?
    end

    # PROMISE-3(§7 25) — 최신 약속(this_week·date_selected)이 있으면 약속 트랙 자동 안내 일정을
    # 날짜와 함께 돌려준다. 컨트롤러가 최신순 적재한 컬렉션만 순회한다(뷰 쿼리 금지).
    def promise_track_schedule_notice(promises)
      latest = promises.detect { |promise| (promise.this_week? || promise.date_selected?) && promise.promised_on.present? }
      return nil unless latest

      day_before = display_date(latest.promised_on - 1.day)
      day_after = display_date(latest.promised_on + 1.day)
      "다음 안내: 약속일 전날 안내(#{day_before}) · 약속일 다음 날 재요청(#{day_after})"
    end

    private

    def invoice_badge_spec(invoice)
      if invoice.overdue?
        [ "연체", "bg-orange-50 text-orange-600 ring-1 ring-inset ring-orange-200" ]
      else
        case invoice.status
        when "draft"            then [ Invoice.status_label(invoice.status), "bg-stone-100 text-stone-500 ring-1 ring-inset ring-stone-200" ]
        when "issued"           then [ Invoice.status_label(invoice.status), "bg-stone-100 text-stone-600 ring-1 ring-inset ring-stone-200" ]
        # 열람(SHARE-3·INV-4) — 링크를 열람한 건. 뱃지 문구로만 대기 중과 구분한다(중립 톤 유지 — DESIGN-2 상태색 3종).
        when "viewed"           then [ Invoice.status_label(invoice.status), "bg-stone-100 text-stone-600 ring-1 ring-inset ring-stone-200" ]
        when "promised"         then [ Invoice.status_label(invoice.status), "bg-stone-100 text-stone-600 ring-1 ring-inset ring-stone-200" ]
        when "partially_paid"   then [ Invoice.status_label(invoice.status), "bg-stone-100 text-stone-600 ring-1 ring-inset ring-stone-200" ]
        when "paid"             then [ Invoice.status_label(invoice.status), "bg-green-50 text-green-700 ring-1 ring-inset ring-green-200" ]
        when "voided"           then [ Invoice.status_label(invoice.status), "bg-stone-100 text-stone-400 ring-1 ring-inset ring-stone-200" ]
        else [ invoice.status, "bg-stone-100 text-stone-600 ring-1 ring-inset ring-stone-200" ]
        end
      end
    end
  end
end
