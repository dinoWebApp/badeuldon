# 반복 청구 발행 보류 통보(NOTI-3·§7 81 Q42) — 첫 발행 보류(직전 발행 청구 없음)의 회원
# 알림톡 발송 전용 경로. Noti::WeeklyDigestService처럼 Reminders::SendService를 재사용하지
# 않는다 — SendService의 가드·변수·버튼은 invoice 문맥에 결합돼 있어 청구서가 없는 보류와
# 결합이 오히려 위험하다. 이력 행은 IssueService#hold!가 보류 트랜잭션 안에서 미리 만든다
# (P4 — 커밋 뒤 잡이 이 행을 발송). 공유 계약만 준수한다: ① MessageLog 갱신 기록(P4 — 모든
# 발신 시도 기록) ② variables 래핑은 Solapi::ClientService 몫 ③ 템플릿 미등록은
# skipped(NO_TEMPLATE) 기록 후 정상 종료(NOTI-3 선례 — 등록 후 코드 변경 없이 자동 활성화).
# 같은 번호 거부는 RateLimit 서브클래스로 승격해 잡(HeldNotifyJob)의 70초 재시도로 넘긴다
# (Q38 준용 — Reminders::SendService#deliver!의 승격 형식과 동일).
module RecurringInvoices
  class HeldNotifyService
    # 솔라피 템플릿 키 — ALIMTALK_TEMPLATES.md 21번(noti_recurring_held)과 동일 문자열.
    TEMPLATE_KEY = "noti_recurring_held"

    # client — 솔라피 래퍼 주입 지점(테스트 stub 방어선 — 실호출 금지).
    def initialize(message_log_id:, client: nil)
      @message_log_id = message_log_id
      @client = client
    end

    # 반환: :sent / :failed / :skipped / :duplicate — 모든 시도는 같은 MessageLog 행에 기록된다(P4).
    def call
      log = MessageLog.find(@message_log_id)
      return :duplicate if log.sent?

      schedule = log.recurring_invoice
      return skip!(log, "SCHEDULE_REMOVED") if schedule.nil?
      return skip!(log, "NO_PHONE") if schedule.user.phone.blank?

      deliver!(log, schedule)
    rescue Solapi::ApiError => e
      handle_api_error(log, e)
    end

    private

    def deliver!(log, schedule)
      variables = build_variables(schedule, log)
      response = client.send_alimtalk(template_key: TEMPLATE_KEY, to: schedule.user.phone,
                                      variables: variables)
      # §7 65 선례 — 이전 시도(failed)를 재시도로 갱신해 성공했을 때 잔존 오류를 비운다.
      log.update!(status: :sent, sent_at: Time.current, phone: schedule.user.phone,
                  variables: variables, provider_message_id: provider_message_id(response),
                  error_code: nil, error_message: nil)
      :sent
    end

    def handle_api_error(log, e)
      return skip_no_template!(log, e) if e.code == "MISSING_TEMPLATE"

      schedule = log.recurring_invoice
      log.update!(status: :failed, error_code: e.code, error_message: e.message,
                  phone: schedule&.user&.phone,
                  variables: schedule ? build_variables(schedule, log) : log.variables)
      # Q38 — 동일 번호 반복 거부는 RateLimit 서브클래스로 승격해 잡의 70초 재시도로 넘긴다.
      if e.rate_limited?
        raise e.is_a?(Solapi::ApiError::RateLimit) ? e : Solapi::ApiError::RateLimit.new(
          status: e.status, code: e.code, message: e.message
        )
      end
      # 모호 실패(TIMEOUT 등) — 잡 계층의 30초 재시도로 넘긴다(기록은 완료됨). 재실행은
      # log.sent? → :duplicate·같은 이력 행 재사용으로 흡수된다.
      raise if e.retryable?
      :failed
    end

    # 스킵 기록 — error_message는 비운다(확정 실패가 아닌 흡수 경로 — NO_PHONE·SCHEDULE_REMOVED).
    def skip!(log, reason)
      log.update!(status: :skipped, error_code: reason, error_message: nil)
      :skipped
    end

    # 등록 전 템플릿의 skipped 기록(NOTI-3·Q15 선례) — P4의 흡수 경로.
    def skip_no_template!(log, error)
      log.update!(status: :skipped, error_code: "NO_TEMPLATE", error_message: error.message)
      :skipped
    end

    # 변수(솔라피 등록본 noti_recurring_held — ALIMTALK_TEMPLATES.md 21번 키와 정확히 일치).
    # 거래처명·보류사유·버튼 모두 스케줄 기준(Q42). 버튼 "설정 확인하기"는 스케줄 상세.
    def build_variables(schedule, log)
      {
        "거래처명" => schedule.client.name,
        "보류사유" => log.variables&.dig("보류사유").to_s.presence || schedule.last_skip_reason.to_s,
        "url" => "#{Reminders::SendService::LINK_HOST}" \
                 "#{Rails.application.routes.url_helpers.app_recurring_invoice_path(schedule)}"
      }
    end

    # [INFERENCE] 솔라피 응답의 메시지 식별자 위치 — Reminders::SendService와 같은 규격.
    def provider_message_id(response)
      return unless response.is_a?(Hash)

      response[:messageId] || response.dig(:message, :messageId)
    end

    # 솔라피 래퍼 — client: 미주입 시 첫 사용 시점에 기본 래퍼를 지연 생성한다(W-7 주석 참조).
    def client
      @client ||= Solapi::ClientService.new
    end
  end
end
