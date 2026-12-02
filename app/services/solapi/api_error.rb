# 솔라피 API 오류(REM-10) — HTTP 상태·솔라피 오류 코드·메시지를 운반한다. 네트워크 실패
# (타임아웃·접속 실패)는 status nil + code TIMEOUT/CONNECTION으로 정규화하며(포트원 래퍼와
# 동일 규약), credentials 누락·미승인 템플릿 같은 구성 오류도 코드로 fail-fast한다.
module Solapi
  class ApiError < StandardError
    # 모호 실패 코드 — 요청이 솔라피에 도달했을 수 있어(발송 후 응답 유실) 실패로 확정할 수
    # 없다. 잡 계층의 재시도(DeliverJob retry_on)는 이 코드들로 한정한다(§11.2 — 제한된 retry).
    RETRYABLE_CODES = %w[ TIMEOUT CONNECTION ].freeze
    # Q38(2026-12-02) — 솔라피 동일 수신번호 단시간 반복 거부(1분 3통 초과) 메시지 판별.
    RATE_LIMIT_MESSAGE_PATTERN = /동일\s*수신번호|rate|too many/i

    attr_reader :status, :code

    def initialize(status:, code:, message: nil)
      @status = status
      @code = code
      super(message)
    end

    # 모호 실패 여부 — 확정 실패(4xx·설정 누락)는 기록 후 종료하고 재시도하지 않는다.
    def retryable?
      RETRYABLE_CODES.include?(code)
    end

    # 동일 번호 반복 거부 여부(Q38) — HTTP_400이면서 솔라피의 동일 수신번호 제한 메시지일 때
    # 참. 잡 계층(DeliverJob)이 70초 대기 후 멱등 재시도한다.
    def rate_limited?
      (code == "HTTP_400" || status == 400) && message.to_s.match?(RATE_LIMIT_MESSAGE_PATTERN)
    end

    # DeliverJob retry_on 분기용 서브클래스 — ActiveJob retry_on의 wait proc은 실행 횟수(Integer)
    # 만 받아 예외 종류별 대기를 나눌 수 없다. SendService가 rate_limited? 오류를 이 서브클래스로
    # 승격해 재상승하면 DeliverJob은 70초, 일반 retryable ApiError는 30초 대기를 적용한다.
    class RateLimit < ApiError; end
  end
end
