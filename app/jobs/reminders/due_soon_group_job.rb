# 만기 임박 묶음 알림(NOTI-1·Q43) 발송 잡 — 인자는 스칼라만(청구서 id 배열·예정 시각 ISO8601).
# 같은 번호 거부(RateLimit)는 70초, 모호 실패(TIMEOUT/CONNECTION)는 30초 뒤 재시도하고(Q38 —
# 총 4회), 재실행은 같은 예정 시각 키·같은 이력 행으로 흡수된다(SEC-5).
# 잡은 서비스만 호출한다(§4 의존 방향).
module Reminders
  class DueSoonGroupJob < ApplicationJob
    queue_as :default

    # Q38 — retry_on은 아래 선언이 우선 매칭된다(ActiveJob::Exceptions 규약).
    # 모호 실패(TIMEOUT/CONNECTION)는 30초 뒤, 동일 번호 반복 거부(RateLimit)는 1분 제한 해제를
    # 기다려 70초 뒤 재시도한다(총 4회 = 최초 1 + 재시도 3 — Reminders::DeliverJob과 같은 배치).
    retry_on Solapi::ApiError, wait: 30.seconds, attempts: 4
    retry_on Solapi::ApiError::RateLimit, wait: 70.seconds, attempts: 4
    discard_on ActiveRecord::RecordNotFound

    def perform(invoice_ids, scheduled_at = nil)
      Reminders::DueSoonGroupService.new(
        invoice_ids: invoice_ids,
        scheduled_at: scheduled_at.is_a?(String) ? Time.zone.parse(scheduled_at) : scheduled_at
      ).call
    end
  end
end
