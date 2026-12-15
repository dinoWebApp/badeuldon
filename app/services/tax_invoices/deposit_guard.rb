# TAX-1 ⑨(Q53) — 결제 전 바로빌 예치금 확인. 파트너 결제 방식이라 모든 회원의 발행비는 파트너 예치금에서
# 나간다(건당 = 세금계산서 단가 + 휴폐업조회 단가). 예치금이 발행 1건 원가에 못 미치거나 확인에 실패하면
# 결제를 막는다(fail-closed — 돈을 받은 뒤 발행이 실패하는 쪽보다 안전). 확인 결과는 60초 캐시하고
# 소유자 관리자에게 종류별 24시간 1회 메일을 보낸다.
module TaxInvoices
  class DepositGuard
    Shortage = Class.new(StandardError) # CreateOrderService가 결제 전 차단용으로 던진다(message는 안내 문구)

    STATE_KEY = "tax_invoices:deposit_state"
    STATE_TTL = 60.seconds
    ALERT_TTL = 24.hours
    LOW_BALANCE_COUNT = 10 # 발행 가능 건수가 이 값 미만이면 사전 안내(차단은 아니다)
    CHARGE_CODE_TAX_INVOICE = 1
    CHARGE_CODE_CORP_STATE = 51

    # user: 발행 회원(단가 조회에 사업자번호가 필요하다), client: 바로빌 래퍼(늦은 생성 — 테스트의
    # with_baro_bill_client가 클래스 생성 경로를 가로챈다), cache: 캐시 저장소(테스트 주입 지점).
    def initialize(user:, client: nil, cache: Rails.cache)
      @user = user
      @client = client
      @cache = cache
    end

    # true면 결제 진입을 막는다(예치금 부족 또는 확인 실패).
    def blocked?
      state = cached_state || check!
      notify_admin!(state)
      state[:blocked]
    end

    # 캐시만 읽는다(청구 상세 패널 표시용 — 외부 호출 없음). 캐시가 없으면 막히지 않은 것으로 본다.
    def cached_blocked?
      cached_state&.fetch(:blocked, false) == true
    end

    private

    def cached_state
      @cache.read(STATE_KEY)
    end

    def check!
      state = nil
      required = client.unit_cost(corp_num: @user.corp_num, charge_code: CHARGE_CODE_TAX_INVOICE) +
                 client.unit_cost(corp_num: @user.corp_num, charge_code: CHARGE_CODE_CORP_STATE)
      balance = client.partner_balance
      blocked = balance < required
      state = { blocked:, kind: blocked ? :shortage : (balance < required * LOW_BALANCE_COUNT ? :low_balance : :ok),
                balance:, required:, checked_at: Time.current }
    rescue BaroBill::ClientService::ApiError => e
      # 스텁 누락(TEST_GUARD)은 fail-closed 차단으로 삼키지 않고 테스트에서 분명히 드러낸다.
      raise if e.code == "TEST_GUARD"

      state = { blocked: true, kind: :error, code: e.code, checked_at: Time.current }
    rescue StandardError => e # 전송 오류 등 예상 못 한 실패도 결제를 막는 쪽으로
      state = { blocked: true, kind: :error, code: e.class.name, checked_at: Time.current }
    ensure
      @cache.write(STATE_KEY, state, expires_in: STATE_TTL) if state
    end

    def client
      @client ||= BaroBill::ClientService.new
    end

    # :ok는 알림 없음. 나머지 종류별로 24시간 1회 소유자 관리자에게 메일을 보낸다.
    def notify_admin!(state)
      return if state[:kind] == :ok

      alert_key = "tax_invoices:deposit_alert:#{state[:kind]}"
      return if @cache.exist?(alert_key)

      subject, lines = alert_subject_and_lines(state)
      @cache.write(alert_key, Time.current.to_i, expires_in: ALERT_TTL)
      Admin.owner.find_each do |admin|
        AdminMailer.operations_alert(admin, subject:, lines:).deliver_later
      end
      Rails.logger.error("[TAX-1] 바로빌 예치금 #{state[:kind]}: 잔액 #{state[:balance].inspect} " \
                         "필요액 #{state[:required].inspect} 코드 #{state[:code].inspect}")
    end

    def alert_subject_and_lines(state)
      checked_at = state[:checked_at].in_time_zone.strftime("%Y-%m-%d %H:%M")
      charge_guide = "개발자센터 콘솔에서 예치금을 충전해 주세요. 충전 뒤 1분 안에 결제가 다시 열립니다."
      case state[:kind]
      when :shortage
        [ "[받을돈 관리자] 바로빌 예치금 부족 — 세금계산서 발행 결제 차단",
         [ "파트너 예치금 잔액: #{money(state[:balance])}", "발행 1건 원가: #{money(state[:required])}",
          "확인 시각: #{checked_at} KST", charge_guide ] ]
      when :low_balance
        [ "[받을돈 관리자] 바로빌 예치금 부족 예정",
         [ "파트너 예치금 잔액: #{money(state[:balance])}", "발행 1건 원가: #{money(state[:required])}",
          "발행 가능 건수: 약 #{count(state)}건", "확인 시각: #{checked_at} KST", charge_guide ] ]
      else # :error
        [ "[받을돈 관리자] 바로빌 예치금 확인 실패 — 세금계산서 발행 결제 차단",
         [ "오류: #{state[:code]}", "확인 시각: #{checked_at} KST",
          "바로빌 점검 여부와 API 연결 상태를 확인해 주세요." ] ]
      end
    end

    def money(value)
      "#{value.to_i}원"
    end

    def count(state)
      (state[:balance].to_f / state[:required]).floor
    end
  end
end
