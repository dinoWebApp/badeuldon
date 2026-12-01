# 빌링키 확정 검증기(PLAN-5 — 2026-12-01 카드 등록 콜백 결함 수정) — 포트원에서 재조회
# (get_billing_key)한 빌링키 발급 건을 구독과 대조해 어긋나면 구독 저장을 막는다(fail-closed).
# SDK 리다이렉트로 전달된 billingKey 값만 믿고 저장하면, 다른 회원 고객의 키·다른 채널·다른
# 환경(LIVE/TEST)의 키가 저장될 수 있다 — 저장 전에 포트원 서버 응답으로만 확정한다.
# ActiveRecord에 의존하지 않는 순수 Ruby 클래스다(PaymentVerifier와 같은 테스트 전략).
#
# 근거(포트원 공식 OpenAPI v2 + 2026-12-01 운영 실측 응답) — 발급 건은 status·billingKey·
# channels[](항목 { type, key, pgProvider, … })·customer{ id, … }·deletedAt(삭제 완료 건만
# 존재)을 가진다. channelGroup은 스펙에는 있지만 실응답에 없어 판정에 쓰지 않고, status의
# enum도 스펙에 공개돼 있지 않아 값 비교를 하지 않는다(모르는 값을 실패로 만들지 않기 위함 —
# deletedAt·채널·고객·키 대조로 무결성은 충분하다). ClientService는 심볼 키로 파싱하므로
# info의 키는 심볼이다(문자열 키 해시는 검증 실패로 처리 — 관대하게 받지 않는다).
# customer·channels가 Hash/Array 외 형태여도 dig의 TypeError가 아니라 검증 실패로 떨어진다 —
# 모르는 응답 형태는 전부 실패다(fail-closed).
module PortOne
  class BillingKeyVerifier
    # 검증 실패 — 빌링키 발급 건이 구독·환경과 일치하지 않는다. 결정적 불일치라 상위 계층은
    # 구독을 변경하지 않고 사용자 안내로 흡수한다(UpgradeService::UpgradeError 선례).
    class VerificationError < StandardError
      REASON_LABELS = { malformed: "응답 형식 오류", customer_mismatch: "고객 정보 불일치",
                        channel_mismatch: "채널 불일치", env_mismatch: "환경 불일치",
                        deleted: "삭제된 빌링키", key_mismatch: "빌링키 불일치" }.freeze

      attr_reader :reason, :detail

      def initialize(reason:, detail:)
        @reason = reason
        @detail = detail
        super("빌링키 검증 실패(#{REASON_LABELS.fetch(reason)}): #{detail}")
      end

      # 사유 한글 라벨 — 상위 계층(UpgradeService)의 사용자 안내에 쓴다. 예외 message의
      # detail에는 응답 값이 들어가므로(키 값 노출 방지) 라벨만 전달한다.
      def label
        REASON_LABELS.fetch(reason)
      end
    end

    # 채널 종류 기대값(공식 enum) — live가 true일 때만 LIVE, 그 외(nil 포함)는 TEST(fail-closed).
    EXPECTED_CHANNEL_TYPES = { true => "LIVE", false => "TEST" }.freeze

    # info — ClientService.get_billing_key 응답(심볼 키 Hash·nil 허용). 통과하면 info를
    # 그대로 돌려준다. billing_key는 SDK 리다이렉트로 전달된 값 — 조회한 발급 건과 같은지
    # 대조한다(⑥).
    def self.verify!(info:, billing_key:, customer_id:, channel_key:, live_channel:)
      new(billing_key:, customer_id:, channel_key:, live_channel:).verify!(info)
    end

    def initialize(billing_key:, customer_id:, channel_key:, live_channel:)
      @billing_key = billing_key
      @customer_id = customer_id
      @channel_key = channel_key
      # live_channel은 ChannelKey.live_channel?(항상 true/false)로만 전달되지만, nil 등 다른
      # 값이 와도 테스트 쪽(false)으로 해석한다(fail-closed — 라이브로 해석하지 않는다).
      @expected_channel_type = EXPECTED_CHANNEL_TYPES.fetch(live_channel == true)
    end

    def verify!(info)
      verify_malformed!(info)
      verify_customer!(info)
      verify_channel!(info)
      verify_deleted!(info)
      verify_key!(info)
      info
    end

    private

    # ① 형태 — 심볼 키 Hash일 것. ClientService#parse가 항상 심볼 키로 파싱하므로 문자열 키
    # 해시는 응답 이상(또는 경로 밖 생성물)으로 본다. nil·배열·문자열도 실패다.
    def verify_malformed!(info)
      return if info.is_a?(Hash) && info.keys.all? { |key| key.is_a?(Symbol) }

      raise VerificationError.new(reason: :malformed, detail: "class=#{info.class}")
    end

    # ② 고객 — 발급 건의 고객(customer.id)이 구독의 pg_customer_key와 같은가. 다른 회원의
    # 빌링키가 구독에 저장되는 것을 막는 1차 대조다.
    def verify_customer!(info)
      customer = info[:customer]
      id = customer.is_a?(Hash) ? customer[:id] : nil
      return if @customer_id.present? && id == @customer_id

      raise VerificationError.new(reason: :customer_mismatch, detail: "customer.id=#{id.inspect}")
    end

    # ③ 채널 — 발급에 쓰인 채널(channels[].key)이 정기결제 채널 키와 같은 항목을 가지는가.
    def verify_channel!(info)
      channels = info[:channels]
      matched = channels.is_a?(Array) &&
                channels.find { |channel| channel.is_a?(Hash) && channel[:key] == @channel_key }
      # is_a?(Array)가 false면 find를 평가하지 않은 false가 나온다 — nil이 아닌 거짓값도
      # 실패로 처리한다(배열이 아니면 채널 불일치).
      raise VerificationError.new(reason: :channel_mismatch,
                                  detail: "expected=#{@channel_key.inspect}") unless matched.is_a?(Hash)

      # ④ 채널 종류 — 그 채널의 type이 환경 기대값(운영 LIVE·그 외 TEST)과 같은가(양방향 격리).
      type = matched[:type]
      return if type == @expected_channel_type

      raise VerificationError.new(reason: :env_mismatch,
                                  detail: "type=#{type.inspect} expected=#{@expected_channel_type}")
    end

    # ⑤ 삭제 — 삭제 완료 건(oneOf 변형 — deletedAt 필수)은 저장 대상이 아니다.
    def verify_deleted!(info)
      return if info[:deletedAt].nil?

      raise VerificationError.new(reason: :deleted, detail: "deletedAt=#{info[:deletedAt].inspect}")
    end

    # ⑥ 키 — 조회한 발급 건의 billingKey가 전달된 키와 같은가(응답과 요청 값의 교차 대조).
    def verify_key!(info)
      return if info[:billingKey] == @billing_key

      raise VerificationError.new(reason: :key_mismatch,
                                  detail: "expected=<전달된 키와 다름>")
    end
  end
end
