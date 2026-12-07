module App
  # 요금제 페이지(F-PLAN) 뷰 헬퍼 — 현재 플랜 배지·상태 설명·카드 등록 상태 문구.
  # 표현 로직을 뷰에서 떼어낸다(§7 56 상태별 문구 분기).
  module BillingsHelper
    # 체험 중 카드가 이미 등록된 상태(체험 종료 전 && 빌링키 보유 && 해지·만료 아님).
    def trialing_with_card?(subscription)
      subscription.plus? &&
        subscription.pg_billing_key.present? &&
        subscription.trial_ends_at.present? &&
        subscription.trial_ends_at > Time.current &&
        (subscription.active? || subscription.trialing?)
    end

    # 현재 플랜 배지 — Free/Plus + 생명주기 상태(체험·이용·해지·만료).
    def plan_badge_label(subscription)
      return "Plus 체험 중" if trialing_with_card?(subscription)

      if subscription.plus?
        { trialing: "Plus 체험 중", active: "Plus 이용 중", cancelled: "Plus 해지 예정",
          expired: "만료" }.fetch(subscription.status.to_sym)
      else
        "Free 이용 중"
      end
    end

    # 배지 색 — Plus 계열은 딥 그린, 만료·Free는 무채색(DESIGN-2 강조 규칙 준용).
    def plan_badge_classes(subscription)
      if subscription.plus? && !subscription.expired?
        "bg-emerald-800 text-white"
      else
        "bg-stone-100 text-stone-600"
      end
    end

    # 상태 설명 — 체험 종료일·결제 주기·해지 예정일을 사용자 언어로 안내한다(TIME-1 KST 표기).
    def plan_status_description(subscription)
      if trialing_with_card?(subscription)
        return "Plus 체험 중 ~ #{display_date(subscription.trial_ends_at)}, " \
               "그 뒤 자동 결제(매월 #{number_with_delimiter(Subscription::PLUS_MONTHLY_PRICE)}원)"
      end

      case subscription.status.to_sym
      when :trialing
        "#{display_date(subscription.trial_ends_at)}까지 무료입니다. 이전에 카드를 등록하면 자동 결제로 전환됩니다."
      when :active
        if subscription.plus?
          "결제 주기: #{display_datetime(subscription.current_period_start)} ~ #{display_datetime(subscription.current_period_end)}"
        else
          "월 청구 #{Invoice::FREE_MONTHLY_INVOICE_LIMIT}건 · 거래처 #{Client::FREE_CLIENT_LIMIT}개 한도로 이용 중입니다."
        end
      when :cancelled
        # PLAN-5(§7 80) — Free 전환은 매일 갱신 잡에서 처리되므로 "다음 날 오전"으로 안내한다.
        # 시각을 문구에 박지 않는다(설정값이 바뀌어도 문구가 참이게).
        "#{display_datetime(subscription.current_period_end)}까지 Plus로 이용할 수 있습니다. " \
        "Free 전환은 그 다음 날 오전에 자동으로 처리됩니다."
      else
        "만료되었습니다. 카드를 등록하면 Plus를 다시 이용할 수 있습니다."
      end
    end

    # 카드 등록 상태 문구(§7 56) — 해지·체험 중 등록·활성·미등록을 구분해 안내한다.
    def card_registration_status_text(subscription)
      return "카드 등록: 미등록" if subscription.pg_billing_key.blank?

      if subscription.cancelled?
        end_date = display_date(subscription.current_period_end || subscription.trial_ends_at)
        end_date ? "카드 등록: 완료 — 자동 결제 정지(#{end_date}까지 이용)" : "카드 등록: 완료 — 자동 결제 정지"
      elsif trialing_with_card?(subscription)
        "카드 등록: 완료 — 체험 종료(#{display_date(subscription.trial_ends_at)}) 후 자동 결제 예정"
      elsif subscription.active?
        next_date = display_date(subscription.current_period_end)
        next_date ? "카드 등록: 완료 — 자동 결제 이용 중(다음 결제일 #{next_date})" : "카드 등록: 완료 — 자동 결제 이용 중"
      else
        "카드 등록: 완료"
      end
    end

    # 수금 패스 한 줄 요약 — "잔여 7/10 · 2026-12-30까지"
    def payment_pass_summary(pass)
      "잔여 #{pass.remaining_uses}/#{pass.total_uses} · #{display_date(pass.expires_at)}까지"
    end
  end
end
