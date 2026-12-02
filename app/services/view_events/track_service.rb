# 열람 추적(SHARE-3·P4) — 뷰어(③) 진입 1회마다 ViewEvent를 기록하고, 최초 열람이면 청구서
# 상태를 issued→viewed로 전이한다(INV-4). 두 쓰기를 하나의 트랜잭션으로 묶어 이벤트 기록과
# 상태 전이가 항상 함께 확정되게 한다. 최초 열람 확정 커밋 후 U1 열람 알림(SHARE-4·PERF-1)을
# 인큐한다. 실패는 예외로 전파된다(기록 누락 상태로 뷰어를 성공 응답하지 않는다).
module ViewEvents
  class TrackService
    def initialize(invoice:, user_agent:, ip:, viewed_at: Time.current)
      @invoice = invoice
      @user_agent = user_agent
      @ip = ip
      @viewed_at = viewed_at
    end

    def call
      # SHARE-3(PRD v0.27) — 크롤러·봇 UA는 열람 이력·최초 열람 전이(INV-4)·열람 알림
      # (SHARE-4) 전체에서 제외다("기록 제외"가 확정 설계 — 무기록 반환으로 훅까지 자연 차단).
      return self if ViewEvent.bot?(@user_agent)

      first_viewed = false
      ActiveRecord::Base.transaction do
        # SHARE-3·SHARE-4·Q36(§7 24) — first는 기존 열람 이벤트 0건 기준(이력 기준). 부분입금·
        # 연체 등 issued 이외 상태의 첫 열람도 U1 알림(noti_opened)을 보낸다. 상태 전이
        # (issued→viewed)는 issued일 때만 별도 수행하며(INV-4), 전이 결과는 알림 조건과 분리한다.
        first = @invoice.view_events.none?
        # T3 하드닝 — 중복 열람 스팸 억제. 기록 0건(첫 열람)이면 억제 판정 없이 반드시 기록한다
        # (SHARE-4 최초 열람 알림 불변). 기록이 있고 DUPLICATE_WINDOW 이내 동일 청구서+IP
        # 재열람이면 생성을 생략하고 suppressed로 반환한다(알림·상태 전이 모두 없음).
        if !first && duplicate_recently?
          @suppressed = true
          return self
        end
        @invoice.view_events.create!(
          first: first, device: device, ip: normalized_ip, viewed_at: @viewed_at
        )
        @invoice.mark_viewed! if first && @invoice.issued?
        # Q36·T2 리뷰 C-1 — 최초 열람 알림은 미수 청구만 본다. 마감(paid)·무효 청구의
        # 뒤늦은 열람으로 "청구서를 열었습니다" 오알림이 나가는 것을 막는다(P4 기록은 유지).
        first_viewed = first && @invoice.unsettled?
      end
      # SHARE-4·PERF-1 — 열람 이력 0건이던 청구의 첫 열람 커밋 후 인큐한다. U1 향이므로
      # REM-3 창 없이 즉시 발송된다(SendService — 확정 해석 3).
      Reminders::DeliverJob.perform_later(@invoice.id, "noti_opened", "user") if first_viewed
      self
    end

    # T3 하드닝 — 재열람이 DUPLICATE_WINDOW 이내 억제됐는지(호출자 구분용).
    def suppressed?
      @suppressed == true
    end

    private

    # T3 하드닝 — 억제 판정 키: 청구서(share token 1:1 대응)+정제된 IP. 윈도우는
    # ViewEvent::DUPLICATE_WINDOW(30분). 조회 최적화 인덱스는 03 문서 "스키마 선언" 참조.
    def duplicate_recently?
      @invoice.view_events
              .where(ip: normalized_ip, viewed_at: ViewEvent::DUPLICATE_WINDOW.ago..)
              .exists?
    end

    # SHARE-3 — User-Agent로 모바일/PC를 대략 판별한다. UA 정제(상한 절단) 후 판별한다.
    def device
      ViewEvent.device_from_user_agent(sanitized_user_agent)
    end

    def sanitized_user_agent
      @sanitized_user_agent ||= ViewEvent.sanitize_user_agent(@user_agent)
    end

    # T3 하드닝 — IP 정제(공백 제거·45자 절단·IPv4/IPv6 형식 검증, 실패 시 "unknown").
    # 정제 결과를 억제 판정 키와 저장 양쪽에 동일하게 사용해 키 일관성을 유지한다.
    def normalized_ip
      @normalized_ip ||= ViewEvent.sanitize_ip(@ip)
    end
  end
end
