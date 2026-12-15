require "test_helper"
require_relative "../../test_helpers/fake_baro_bill_client"

# 발행 설정 1단계(TaxInvoices::RegisterCorpService — W-3 입력 하드닝·-32000 흡수) 서비스 테스트.
# 바로빌 아이디 채번(20자·결정적)·corp_num 포맷 선검증(외부 호출 전 422 수렴)·tax_type
# 화이트리스트(조작 POST 500 방지)를 검증한다. SOAP는 FakeBaroBillClient 주입(실호출 금지).
class TaxInvoices::RegisterCorpServiceTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    ActionMailer::Base.deliveries.clear   # 메일 단언은 이 테스트가 보낸 분만 센다(누적 방지)
    @user = users(:gamma)   # 청구서·설정 fixture 없는 사용자 — 오염 없이 검증
    @client = FakeBaroBillClient.new
    @attributes = { corp_num: "123-45-67890", corp_name: "감마스튜디오", ceo_name: "김감마",
                    corp_addr: "서울시 성동구", contact_name: "김감마",
                    phone: "010-9876-5432", tax_type: "general" }
  end

  test "정상 저장 — corp_num 정규화(하이픈 제외)·barobill_id 채번(20자·결정적)" do
    result = TaxInvoices::RegisterCorpService.new(user: @user, attributes: @attributes,
                                                  client: @client).call

    assert result
    assert_equal "1234567890", @user.corp_num
    expected_id = format("bd%018d", @user.id)
    assert_equal expected_id, @user.barobill_id
    assert_equal 20, @user.barobill_id.length
    assert_equal expected_id, @client.calls[:register_corp].sole[:barobill_id]
  end

  test "재호출에도 barobill_id는 동일하다 (결정적 채번)" do
    TaxInvoices::RegisterCorpService.new(user: @user, attributes: @attributes, client: @client).call
    second_id = @user.barobill_id
    @user.update_columns(barobill_id: nil) # 재가입 시나리오 — 채번만 재수행
    TaxInvoices::RegisterCorpService.new(user: @user, attributes: @attributes, client: @client).call

    assert_equal second_id, @user.barobill_id
  end

  test "-32000(기가입 회원사)은 흡수해 설정 저장을 계속한다" do
    client = FakeBaroBillClient.new(raise_on: { register_corp:
      BaroBill::ClientService::ApiError.new(code: "-32000", message: "이미 가입된 사업자번호") })

    assert TaxInvoices::RegisterCorpService.new(user: @user, attributes: @attributes,
                                                client: client).call
    assert_predicate @user.reload, :barobill_id?
  end

  test "그 외 바로빌 오류는 false + base 에러로 422 수렴한다" do
    client = FakeBaroBillClient.new(raise_on: { register_corp:
      BaroBill::ClientService::ApiError.new(code: "-100", message: "인증키 오류") })

    result = TaxInvoices::RegisterCorpService.new(user: @user, attributes: @attributes,
                                                  client: client).call

    assert_not result
    assert_predicate @user.errors[:base].join, :present?
  end

  # W-3 — RegistCorp 외부 호출 전에 corp_num 포맷(10자리 숫자)을 검증한다(변조 POST 422).
  test "W-3: 9자리 corp_num은 외부 호출 없이 검증 실패(false)다" do
    @attributes[:corp_num] = "123-45-6789"

    result = TaxInvoices::RegisterCorpService.new(user: @user, attributes: @attributes,
                                                  client: @client).call

    assert_not result
    assert_match(/10자리 숫자/, @user.errors[:corp_num].join)
    assert_empty @client.calls.values.flatten                 # RegistCorp 미호출 — 외부 전파 차단
  end

  # W-3 — 조작된 tax_type 임의값은 enum 할당 ArgumentError(500) 대신 화이트리스트 검증으로 422.
  test "W-3: 조작된 tax_type POST는 500이 아니라 검증 실패(false)다" do
    @attributes[:tax_type] = "무관"

    result = TaxInvoices::RegisterCorpService.new(user: @user, attributes: @attributes,
                                                  client: @client).call

    assert_not result
    assert_predicate @user.errors[:tax_type].join, :present?
    assert_empty @client.calls.values.flatten
  end

  # ── Q52 — -32000(기가입 회원사)의 AddUserToCorp 연결 경로 ──

  test "Q52: -32000은 AddUserToCorp로 계정을 추가해 저장을 계속한다 — 호출 인자 검증" do
    client = FakeBaroBillClient.new(raise_on: { register_corp:
      BaroBill::ClientService::ApiError.new(code: "-32000", message: "이미 가입") })

    assert TaxInvoices::RegisterCorpService.new(user: @user, attributes: @attributes,
                                                client: client).call
    assert_equal 1, client.calls[:add_user_to_corp].size
    call = client.calls[:add_user_to_corp].sole
    assert_equal "1234567890", call[:corp_num]
    assert_equal format("bd%018d", @user.id), call[:barobill_id]
    assert_equal "김감마", call[:member_name]
  end

  test "Q52: -32015라도 등록 확인(GetBaroBillURL) 성공이면 저장을 계속한다" do
    client = FakeBaroBillClient.new(raise_on: {
      register_corp: BaroBill::ClientService::ApiError.new(code: "-32000", message: "이미 가입"),
      add_user_to_corp: BaroBill::ClientService::ApiError.new(code: "-32015", message: "아이디 사용중")
    })

    assert TaxInvoices::RegisterCorpService.new(user: @user, attributes: @attributes,
                                                client: client).call
    assert_equal "1234567890", @user.reload.corp_num
    assert_equal 1, client.calls[:certificate_register_url].size       # 등록 확인 1회
    assert_equal "1234567890", client.calls[:certificate_register_url].sole[:corp_num]
    assert_equal format("bd%018d", @user.id), client.calls[:certificate_register_url].sole[:barobill_id]
  end

  test "Q52: -32015인데 등록 확인이 실패하면(-24005) 안내·소유자 메일·미저장으로 실패한다" do
    client = FakeBaroBillClient.new(raise_on: {
      register_corp: BaroBill::ClientService::ApiError.new(code: "-32000", message: "이미 가입"),
      add_user_to_corp: BaroBill::ClientService::ApiError.new(code: "-32015", message: "아이디 사용중"),
      certificate_register_url: BaroBill::ClientService::ApiError.new(code: "-24005", message: "미등록")
    })

    perform_enqueued_jobs do
      assert_not TaxInvoices::RegisterCorpService.new(user: @user, attributes: @attributes,
                                                      client: client).call
    end
    assert_includes @user.reload.errors[:base],
                    TaxInvoices::RegisterCorpService::ALREADY_REGISTERED_NOTICE
    assert_nil @user.corp_num
    subjects = ActionMailer::Base.deliveries.map(&:subject)
    assert_equal 2, subjects.size
    assert_equal [ "[받을돈 관리자] 바로빌 기존 가입 회원사 연결 요청" ], subjects.uniq
    assert ActionMailer::Base.deliveries.all? { |mail|
      mail.text_part.body.to_s.include?("오류코드: -32015") ||
        mail.html_part.body.to_s.include?("오류코드: -32015")
    }
  end

  # Q52 — 외부 등록은 됐는데 로컬 save!가 실패한 뒤의 재시도: barobill_id·corp_num이 아직
  # 없어도 등록 확인(GetBaroBillURL) 성공이면 통과한다.
  test "Q52: 외부 등록 뒤 로컬 저장 실패의 재시도 — 식별자 없는 사용자도 등록 확인 성공으로 저장한다" do
    client = FakeBaroBillClient.new(raise_on: {
      register_corp: BaroBill::ClientService::ApiError.new(code: "-32000", message: "이미 가입"),
      add_user_to_corp: BaroBill::ClientService::ApiError.new(code: "-32015", message: "아이디 사용중")
    })

    assert TaxInvoices::RegisterCorpService.new(user: @user, attributes: @attributes,
                                                client: client).call
    assert_equal "1234567890", @user.reload.corp_num
    assert_equal format("bd%018d", @user.id), @user.barobill_id
  end

  test "Q52: -10001(파트너 미연결 회원사)은 연결 요청 안내·소유자 관리자 메일·저장 실패다" do
    client = FakeBaroBillClient.new(raise_on: {
      register_corp: BaroBill::ClientService::ApiError.new(code: "-32000", message: "이미 가입"),
      add_user_to_corp: BaroBill::ClientService::ApiError.new(code: "-10001", message: "미연결")
    })

    perform_enqueued_jobs do
      assert_not TaxInvoices::RegisterCorpService.new(user: @user, attributes: @attributes,
                                                      client: client).call
    end

    assert_includes @user.reload.errors[:base],
                    TaxInvoices::RegisterCorpService::ALREADY_REGISTERED_NOTICE
    assert_nil @user.corp_num                                   # 실패 — 사업자번호 미저장
    subjects = ActionMailer::Base.deliveries.map(&:subject)
    assert_equal 2, subjects.size                               # owner fixture 2명
    assert_equal [ "[받을돈 관리자] 바로빌 기존 가입 회원사 연결 요청" ], subjects.uniq
  end

  test "Q52: 그 외 AddUserToCorp 오류(-32019)는 일반 안내로 실패한다" do
    client = FakeBaroBillClient.new(raise_on: {
      register_corp: BaroBill::ClientService::ApiError.new(code: "-32000", message: "이미 가입"),
      add_user_to_corp: BaroBill::ClientService::ApiError.new(code: "-32019", message: "기타 오류")
    })

    assert_not TaxInvoices::RegisterCorpService.new(user: @user, attributes: @attributes,
                                                    client: client).call
    assert_match(/-32019\)\./, @user.errors[:base].join)
    assert_match(/잠시 후 다시 시도/, @user.errors[:base].join)
  end

  test "phone 미설정은 RegistCorp 필수 세트 검증으로 실패한다 (W-4 — 가짜 연락처 전송 없음)" do
    @attributes[:phone] = ""

    result = TaxInvoices::RegisterCorpService.new(user: @user, attributes: @attributes,
                                                  client: @client).call

    assert_not result
    assert_predicate @user.errors[:phone].join, :present?
    assert_empty @client.calls.values.flatten
  end
end
