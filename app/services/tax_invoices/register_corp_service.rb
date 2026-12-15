# TAX-1 발행 설정 1단계 — U1 사업자 정보 저장 + 바로빌 회원사 가입(RegistCorp). 바로빌 아이디는
# 받을돈이 채번한다("bd" + user_id 18자리 0패딩 = 20자 — RegistCorp ID 규격 6~20자·결정적이라
# 재호출 시에도 동일 아이디가 된다). 비밀번호는 바로빌 회원 계정용이지만 GetBaroBillURL이
# PWD를 더 이상 요구하지 않으므로(빈 문자열 허용 — /tmp/barobill_common.txt) 로그인 용도가
# 없는 난수로 채번 후 보존하지 않는다(분실 시 바로빌 사이트에서 재설정 — 설정 화면 안내).
# -32000(이미 가입된 회원사)이면 AddUserToCorp로 기존 회원사에 계정을 추가해 연결한다(Q52).
# 추가 실패가 -32015(이미 사용중인 아이디)이면 GetBaroBillURL로 (사업자번호, 아이디) 쌍 등록 여부를
# 직접 확인해 등록돼 있으면 통과시키고, 아니면 관리자 연결 요청 안내로 저장을 막는다.
# -10001(파트너와 연결 안 된 회원사)도 같은 관리자 요청 안내로 막는다(/tmp/barobill_join.txt).
module TaxInvoices
  class RegisterCorpService
    BAROBILL_ID_PREFIX = "bd"
    BAROBILL_ID_LENGTH = 20
    ALREADY_REGISTERED_NOTICE = "이미 바로빌에 가입된 사업자번호입니다. 고객지원(문의)으로 연락해 주시면 발행 설정을 연결해 드립니다."

    # user: 저장 대상(스칼라 아님 — 폼 업데이트 대상 AR), attributes: 사업자 정보 해시.
    # client: BaroBill::ClientService(기본 생성 — 테스트 stub 주입 지점).
    def initialize(user:, attributes:, client: BaroBill::ClientService.new)
      @user = user
      @attributes = attributes
      @client = client
    end

    # 성공 시 true. 실패는 false + user.errors(컨트롤러가 422 재렌더 — 규약 응답 전략).
    def call
      return false unless validate_input

      @user.assign_attributes(normalized_attributes)
      @user.barobill_id ||= generate_barobill_id
      return false unless validate_locally

      return false unless register_with_barobill

      @user.save!
      true
    end

    private

    # Phase 6 W-3 — 외부 호출·enum 할당 이전의 입력 하드닝. 조작된 tax_type 임의값은 enum
    # 할당 시 ArgumentError(500)가 되므로 화이트리스트로 선검증해 422로 수렴시킨다.
    def validate_input
      tax_type = @attributes[:tax_type].to_s.presence
      if tax_type && !User.tax_types.key?(tax_type)
        @user.errors.add(:tax_type, :invalid)
        return false
      end

      true
    end

    # 하이픈 제외 정규화(corp_num은 바로빌 CorpNum 규격 — 10자리 숫자만). 표시 계열은 strip.
    def normalized_attributes
      attrs = @attributes.slice(:corp_num, :corp_name, :ceo_name, :corp_addr, :contact_name, :phone, :tax_type)
      attrs[:corp_num] = attrs[:corp_num].to_s.gsub(/\D/, "").presence if attrs[:corp_num]
      attrs
    end

    def validate_locally
      # 사업자번호·연락처는 RegistCorp 전제라 필수 — 나머지는 RegistCorp 파라미터 필수 세트와 정합.
      required = %i[corp_num corp_name ceo_name corp_addr contact_name phone]
      missing = required.select { |key| @user.public_send(key).blank? }
      missing.each { |key| @user.errors.add(key, :blank) }
      validate_corp_num_format
      missing.empty? && @user.errors.none?
    end

    # Phase 6 W-3 — RegistCorp 외부 호출 전에 corp_num 포맷(10자리 숫자)을 검증해
    # RecordInvalid 500 여지를 제거한다.
    def validate_corp_num_format
      return if @user.corp_num.blank? || @user.corp_num.match?(/\A\d{10}\z/)

      @user.errors.add(:corp_num, "사업자번호는 하이픈 없이 10자리 숫자로 입력해 주세요")
    end

    def register_with_barobill
      @client.register_corp(
        corp_num: @user.corp_num, corp_name: @user.corp_name, ceo_name: @user.ceo_name,
        # 업태·업종은 RegistCorp 필수 — 받을돈이 보유하지 않는 정보라 기본값 구성으로 채운다.
        biz_type: "서비스", biz_class: "프리랜서 서비스", addr1: @user.corp_addr,
        member_name: @user.contact_name, barobill_id: @user.barobill_id,
        barobill_pwd: SecureRandom.alphanumeric(16), tel: @user.phone,
        email: @user.email
      )
      true
    rescue BaroBill::ClientService::ApiError => e
      # 스텁 누락(TEST_GUARD)은 사용자 오류 안내로 삼키지 않고 테스트에서 분명히 드러낸다.
      raise if e.code == "TEST_GUARD"

      if e.code == BaroBill::ClientService::ALREADY_MEMBER_CODE
        Rails.logger.info("[TAX-1] RegistCorp -32000 — 기가입 회원사, AddUserToCorp로 연결 시도: #{@user.id}")
        return link_existing_member
      end

      @user.errors.add(:base, "바로빌 회원사 가입에 실패했습니다(오류코드 #{e.code}). 잠시 후 다시 시도해 주세요.")
      false
    end

    # Q52 — RegistCorp -32000(이미 가입) 처리. 파트너가 AddUserToCorp로 회원사에 아이디를
    # 추가해 연결하고, 실패 사유에 따라 재저장 허용(-32015)·관리자 요청(-10001)·일반 실패로 나눈다.
    def link_existing_member
      @client.add_user_to_corp(
        corp_num: @user.corp_num, member_name: @user.contact_name, barobill_id: @user.barobill_id,
        barobill_pwd: SecureRandom.alphanumeric(16), tel: @user.phone, email: @user.email
      )
      Rails.logger.info("[TAX-1] RegistCorp -32000 — AddUserToCorp 계정 추가: user #{@user.id}")
      true
    rescue BaroBill::ClientService::ApiError => e
      raise if e.code == "TEST_GUARD"
      if e.code == BaroBill::ClientService::ID_IN_USE_CODE && account_registered?
        # 이미 그 회원사에 등록된 아이디 — 재저장·외부 등록 뒤 로컬 저장 실패의 재시도 모두 통과한다(Q52)
        return true
      end
      if [ BaroBill::ClientService::NOT_LINKED_MEMBER_CODE, BaroBill::ClientService::ID_IN_USE_CODE ].include?(e.code)
        @user.errors.add(:base, ALREADY_REGISTERED_NOTICE)
        notify_admin!(e.code)
        return false
      end
      @user.errors.add(:base, "바로빌 회원사 연결에 실패했습니다(오류코드 #{e.code}). 잠시 후 다시 시도해 주세요.")
      false
    end

    # -32015(아이디 사용중)일 때 그 아이디가 이 회원사에 등록돼 있는지 GetBaroBillURL(CERT)로 확인한다 —
    # (사업자번호, 아이디) 쌍이 맞아야 URL이 나오고 맞지 않으면 -24005(읽기 전용).
    def account_registered?
      @client.certificate_register_url(corp_num: @user.corp_num, barobill_id: @user.barobill_id)
      true
    rescue BaroBill::ClientService::ApiError => e
      raise if e.code == "TEST_GUARD"
      false
    end

    # Q52 — 회원이 스스로 해소할 수 없는 연결 실패(-10001·미등록 -32015)는 소유자 관리자에게
    # 연결 요청 메일을 보낸다(사업자번호 전문은 로그에도 남기지 않게 끝 4자리만).
    def notify_admin!(code = nil)
      lines = [
        "회원 id: #{@user.id}",
        "사업자번호 끝 4자리: #{@user.corp_num.to_s.last(4)}"
      ]
      lines << "오류코드: #{code}" if code
      lines << "개발자센터 콘솔 「회원사 추가」에서 해당 회원사를 파트너와 연결한 뒤 회원이 설정을 다시 저장하면 됩니다."
      Admin.owner.find_each do |admin|
        AdminMailer.operations_alert(admin, subject: "[받을돈 관리자] 바로빌 기존 가입 회원사 연결 요청",
                                     lines: lines).deliver_later
      end
      Rails.logger.error("[TAX-1] 기존 가입 회원사 연결 요청(코드 #{code}): user #{@user.id}")
    end

    def generate_barobill_id
      format("#{BAROBILL_ID_PREFIX}%0#{BAROBILL_ID_LENGTH - BAROBILL_ID_PREFIX.length}d", @user.id)
    end
  end
end
