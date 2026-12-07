# 즉시·단건 발송(F-REM) — 이벤트성 발송(noti_*·partial_paid·paid_thanks)과 모호 실패 재시도의
# 잡 진입점. 인자는 스칼라만(§11.2 — 잡 인자 규약). origin은 발신 주체 전달용 스칼라 인자다
# (B-2 — SendService의 창 밖 재예약이 접수 시점의 origin을 유지한다. Free 수동 재예약이
# origin=auto로 실행돼 INELIGIBLE_PLAN skip되던 경로 해소). 미지정 시 기존 호출점(모두 자동
# 계열 이벤트·재시도)과의 호환을 위해 auto로 채운다. REM-3 창 밖에 접수된 채무자 향 발송은
# SendService가 다음 평일 09시로 재예약한다(:rescheduled — 확정 해석 3·4). follow_up_at(선택)은
# 뒤따르는 회원 알림 슬롯(스캔이 예약한 절대 시각, ISO8601 문자열 — §7 78·Q41)이다.
# 솔라피 래퍼(W-7) — 잡 인자는 스칼라만이라 래퍼 객체를 직접 전달할 수 없고, 이 잡은
# SendService(생성자 client: 주입·기본 지연 생성)를 감싸기만 한다. 잡 계층 검증의 실호출
# 방지는 SolapiStubbing.with_solapi_client(test/test_helpers — PortOneStubbing 준용)으로
# 래퍼 생성 경로를 가로챈다 — RAILS_ENV=test에서도 credentials의 유효 키가 로드되므로
# perform_now는 stub 없이 실행하면 실제 API를 호출한다.
# 재시도 불변식 — SendService는 실패를 failed로 기록한 뒤 모호 실패(TIMEOUT/CONNECTION)만
# 재상승하므로, 이 잡에 도달하는 Solapi::ApiError는 항상 재시도 대상이다(확정 실패는 기록 후
# 종료). Rails 8.1 retry_on에 :if 옵션이 없어 이 계층 불변식으로 재시도를 한정한다.
module Reminders
  class DeliverJob < ApplicationJob
    queue_as :default

    # Q38(2026-12-02) — retry_on은 아래 선언이 우선 매칭된다(ActiveJob::Exceptions 규약).
    # 동일 번호 반복 거부(RateLimit)는 1분 제한 해제를 기다려 70초 뒤 재시도하고,
    # 모호 실패(TIMEOUT/CONNECTION)는 30초 뒤 재시도한다(총 4회 = 최초 1 + 재시도 3).
    retry_on Solapi::ApiError, wait: 30.seconds, attempts: 4
    retry_on Solapi::ApiError::RateLimit, wait: 70.seconds, attempts: 4
    discard_on ActiveRecord::RecordNotFound

    def perform(invoice_id, template_key, recipient_role, origin = "auto", scheduled_at = nil,
                follow_up_at = nil)
      invoice = Invoice.find(invoice_id)
      parsed_scheduled_at = scheduled_at.is_a?(String) ? Time.zone.parse(scheduled_at) : scheduled_at
      # §7 78(Q41) — 뒤따르는 회원 알림 슬롯(스캔이 예약한 절대 시각, ISO8601 문자열)
      parsed_follow_up_at = follow_up_at.is_a?(String) ? Time.zone.parse(follow_up_at) : follow_up_at
      Reminders::SendService.new(invoice: invoice, template_key: template_key,
                                 recipient_role: recipient_role, origin: origin,
                                 scheduled_at: parsed_scheduled_at,
                                 follow_up_at: parsed_follow_up_at).call
    end
  end
end
