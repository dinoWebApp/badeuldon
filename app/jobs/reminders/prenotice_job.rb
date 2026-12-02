# 사전통보 잡(F-REM — REM-11·NOTI-1) — 평일 09:00 KST. Reminders::PrenoticeService가 오늘
# 발송 예정(D+1/7/14) 건의 U1 사전통보와 내일 만기 요약을 수행한다(14시 발송 전 취소 창 제공).
module Reminders
  class PrenoticeJob < ApplicationJob
    queue_as :default

    # Q38(2026-12-02) — API 오류 또는 대상별 격리 후 누적 실패(PartialFailureError) 시 5분 뒤 재시도.
    # 당일 09시(scheduled_at) 기준 멱등이므로 이미 성공한 대상은 재발송되지 않는다.
    retry_on Solapi::ApiError, wait: 5.minutes, attempts: 3
    retry_on Reminders::PrenoticeService::PartialFailureError, wait: 5.minutes, attempts: 3

    def perform
      Reminders::PrenoticeService.new.call
    end
  end
end
