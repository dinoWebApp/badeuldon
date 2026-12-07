# 반복 청구 발행 보류 통보(NOTI-3·Q42) — 첫 발행 보류(직전 발행 청구 없음)의 회원 알림톡 발송.
# 인자는 발송 이력 id(스칼라)만 — 이력은 보류 트랜잭션 안에서 미리 만들어진다(P4).
# 같은 번호 거부(RateLimit)는 70초 뒤, 모호 실패(TIMEOUT 등)는 30초 뒤 재시도하고(총 4회 —
# Reminders::DeliverJob과 같은 배치) 재실행은 같은 이력 행을 갱신한다.
# 잡은 서비스만 호출한다(§4 의존 방향).
class RecurringInvoices::HeldNotifyJob < ApplicationJob
  queue_as :default

  # Q38 준용 — retry_on은 아래 선언이 우선 매칭된다(ActiveJob::Exceptions 규약).
  # 모호 실패(TIMEOUT/CONNECTION)는 30초 뒤, 동일 번호 반복 거부(RateLimit)는 1분 제한 해제를
  # 기다려 70초 뒤 재시도한다(총 4회 = 최초 1 + 재시도 3 — Reminders::DeliverJob과 같은 배치).
  retry_on Solapi::ApiError, wait: 30.seconds, attempts: 4
  retry_on Solapi::ApiError::RateLimit, wait: 70.seconds, attempts: 4
  discard_on ActiveRecord::RecordNotFound

  def perform(message_log_id)
    RecurringInvoices::HeldNotifyService.new(message_log_id: message_log_id).call
  end
end
