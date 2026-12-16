# 청구서(INV-1~6) — 초안(draft) 상태에서만 본문을 편집하고(INV-5), 발행 시 채번·토큰을
# 발급하며, 발행 계열에서만 무효 처리한다(INV-6). 상태 viewed·overdue·promised·
# partially_paid·paid는 INV-4 전이의 예약값으로 SHARE·PROMISE·REM·PAY 도메인에서 진입한다.
class Invoice < ApplicationRecord
  # PLAN-1 — Free 플랜 월 발행 한도. F-PLAN 구독 체크로 판정점이 옮겨진 뒤에도 이 상수는
  # 구독 행이 없는 기존 사용자의 폴백·문구 표기의 단일 지점으로 유지한다(02_prd_update 승인 해석).
  # 초안은 무제한이며 발행(draft→issued) 시점에 당월 issued_at 기준으로 검사한다.
  FREE_MONTHLY_INVOICE_LIMIT = 3
  # INV-3 — 만기일 기본값: 발행일 + 30일
  DEFAULT_DUE_IN_DAYS = 30
  # INV-1 — 품목 행 수 상한: JS 실시간 요약의 정밀도 한계(안전 정수 2^53 ≈ 901행)와 과도한
  # 폼 페이로드를 함께 막는다. 하한(1개 이상)은 must_have_at_least_one_item이 담당한다.
  MAX_ITEMS = 100
  # SHARE-1 — 토큰 엔트로피: urlsafe_base64(32) ≈ 256bit
  TOKEN_URLSAFE_BYTES = 32
  # SHARE-2 — 링크 유효기간: 만기일 후 60일(기본)
  TOKEN_VALIDITY_DAYS_AFTER_DUE = 60
  # INV-2·Q57 — 원천징수 세율의 단일 출처는 WithholdingRate(천분율 33/22 — 지급일 기준).

  # INV-6 — 무효 가능 상태 = 발행 계열(초안은 삭제, 수금완료·무효는 종결 상태).
  # 부분입금까지 포함하는 INV-4 발행 분기 전체를 발행 계열로 본다.
  VOIDABLE_STATUSES = %w[ issued viewed overdue promised partially_paid ].freeze

  # INV-4 — 상태(status enum)의 한글 라벨 단일 출처. 화면 뱃지(App::InvoicesHelper)와
  # CSV 내보내기(SEC-4 — Exports::CsvService)가 함께 쓴다. 미지 키는 원문 폴백.
  STATUS_LABELS = {
    "draft" => "초안", "issued" => "대기 중", "viewed" => "열람", "overdue" => "연체",
    "promised" => "약속 대기", "partially_paid" => "부분입금", "paid" => "수금 완료",
    "voided" => "무효"
  }.freeze

  def self.status_label(status)
    STATUS_LABELS.fetch(status.to_s, status)
  end

  # PAY — 입금 기록 가능 상태 = 미수 계열(unsettled 스코프와 동일 모집단: 초안·수금완료·무효
  # 제외). VOIDABLE_STATUSES와 집합이 같아 보이지만 의미가 다르므로(무효 가능 = 이력 보존,
  # 입금 가능 = 잔액 회수) 별도 상수로 둔다. mark_paid!·mark_partially_paid!의 조건부 UPDATE가
  # 이 목록으로 전이를 가드한다.
  PAYABLE_STATUSES = %w[ issued viewed overdue promised partially_paid ].freeze

  # INV-5 — 발행 후 본문 불변(모델 레벨 가드). 발행 계열 갱신 시 이 컬럼들과 품목 행의
  # 변경을 차단한다. due_on 재계산은 초안→발행 전이 안에서만 일어나므로 이 가드 대상이 아니다.
  PROTECTED_CONTENT_COLUMNS = %w[
    client_id due_on tax_mode withholding_enabled withholding_rate_per_mille issuer_display_name
    bank_name account_number account_holder subtotal tax_amount total_amount
    withholding_amount net_amount
  ].freeze

  belongs_to :user
  belongs_to :client
  has_many :items, class_name: "InvoiceItem", dependent: :destroy, inverse_of: :invoice
  has_many :view_events, dependent: :destroy  # SHARE-3 — 열람 이력(뷰어 ③). 청구서 파괴 시 연쇄 삭제
  has_many :promises, dependent: :destroy  # F-PROMISE — 응답·약속 이력(뷰어 ③). 앱 내 삭제 경로는
  # 초안 삭제뿐이지만(발행 계열은 앱에서 삭제 불가), 회원 탈퇴(AUTH-1.5)·관리자 계정 삭제
  # (ADMIN-3·Q13) 시에는 발행 계열도 연쇄 삭제된다 — 감사 로그(ADMIN-2)만 보존된다.
  has_many :payments, dependent: :destroy  # F-PAY — 입금 이력(PAY-1/2). 앱 내 삭제 경로는 초안
  # 삭제뿐이며, 회원 탈퇴(AUTH-1.5)·관리자 계정 삭제(ADMIN-3·Q13) 시에는 발행 계열의 입금
  # 내역도 연쇄 삭제된다 — 감사 로그(ADMIN-2)만 보존된다.
  # TAX-1/2 — 전자세금계산서 발행 기록(1청구 1발행 — tax_invoices.invoice_id unique).
  has_one :tax_invoice, dependent: :destroy

  # 초안 작성·수정 폼 — 품목 행 동적 편집(nested attributes). 완전 공백 행은 폼에서 폐기한다.
  accepts_nested_attributes_for :items, allow_destroy: true, reject_if: :all_blank

  # INV-4 — 상태 전이. draft→issued(issue!), 발행계열→voided(void!)만 이번 구현 범위.
  enum :status, { draft: 0, issued: 1, viewed: 2, overdue: 3, promised: 4,
                  partially_paid: 5, paid: 6, voided: 7 }, default: :draft
  # INV-1 — 부가세 별도/포함
  enum :tax_mode, { separate: 0, included: 1 }, default: :separate

  # Q57 — 적용 원천징수 세율(천분율). DB 기본값 33은 기존 행용이고, 새 행은 nil로 시작해
  # 만기일이 속한 해의 세율(assign_default_withholding_rate)로 정해지게 한다.
  attribute :withholding_rate_per_mille, :integer, default: nil

  validates :withholding_rate_per_mille, inclusion: { in: WithholdingRate::OPTIONS }
  validates :due_on, :issuer_display_name, :bank_name, :account_number, :account_holder,
            presence: true
  validate :client_must_be_owned
  # INV-5 — 발행 후 본문 수정은 컨트롤러 draft 스코프와 모델 before_update 가드
  # (enforce_issued_content_immutable)로 이중 차단하고, 상태 전이는 issue!/void! 진입점에서
  # 상태를 재확인한다.
  # INV-1·SHARE-1/2 — 발행 시점에 채번·토큰·유효기간·발행 시각이 반드시 채워진다.
  validates :issue_number, :token, :token_expires_at, :issued_at, presence: true, on: :issue
  # PLAN-1 — 월 발행 한도(발행 시점)
  validate :free_plan_monthly_issue_limit, on: :issue
  validate :must_have_at_least_one_item
  # INV-1 — 품목 행 수 상한
  validate :items_count_within_limit
  # F-PAY(리뷰 #2) — 0원 청구서(품목 단가 전부 0원)는 원클릭·부분입금 어떤 경로로도 마감(paid)
  # 전이가 불가해 영구 미수로 남는다(PAY-1 교착). 발행 시점에 차단하며, 초안은 계산 중 상태라
  # 검증 대상이 아니다. 문구는 en.yml(invoice.attributes.base)에서 관리한다.
  validate :total_amount_must_be_positive, on: :issue

  normalizes :issuer_display_name, :bank_name, :account_holder, with: ->(value) { value.strip }

  before_validation :assign_default_withholding_rate, if: :new_record?
  before_validation :recalculate_amounts
  before_update :enforce_issued_content_immutable

  # DASH-4 — 연체일 내림차순과 동치인 정렬(연체일 = 오늘 − 만기일이므로 만기일 오름차순).
  scope :sorted_by_due, -> { order(due_on: :asc, id: :asc) }
  # 미수 = 발행 계열(초안·수금완료·무효 제외) — DASH-1 미수 총액의 모집단
  scope :unsettled, -> { where.not(status: [ :draft, :paid, :voided ]) }
  # 연체 파생 판정(결정 #2) — enum 자동 전환은 F-REM 스케줄러와 함께 한다.
  scope :overdue, -> { unsettled.where(due_on: ...Date.current) }
  scope :due_within, ->(range) { unsettled.where(due_on: range) }
  # INV-6 — 무효 처리 가능한 발행 계열
  scope :voidable, -> { where(status: VOIDABLE_STATUSES) }
  # SHARE-2 — 링크 보유 상태(초안은 미발급, 무효는 INV-6로 폐기). 링크 재발급 대상 조회 스코프.
  scope :linkable, -> { where.not(status: [ :draft, :voided ]) }
  # SHARE-2 — 유효기간 내 링크. 리마인더 스캔의 "링크 유효" 조건(만료 링크로는 발송하지 않는다).
  scope :link_valid, -> { where.not(token: nil).where(token_expires_at: Time.current..) }
  # REM — 자동 발송 스캔 모집합(DispatchService·PrenoticeService의 상류 필터): 미수·링크 유효·
  # 청구·거래처 보류 없음·수신거부 없음·시퀀스 종결 아님. 잔여 가드(마감·자격·상한·발송 창)는
  # Reminders::SendService가 발송 직전 재확인한다(REM-11 — 09~14시 취소 창 흡수).
  scope :reminders_dispatchable, -> {
    unsettled
      .where(reminders_suspended_at: nil, sequence_finished_at: nil)
      .link_valid
      .joins(:client).merge(Client.reminders_active)
  }

  # 연체 파생 판정 — issued 계열이면서 만기일이 경과한 건(DASH-4 연체일 계산 기준)
  def overdue?
    unsettled? && due_on < Date.current
  end

  def days_overdue
    overdue? ? (Date.current - due_on).to_i : 0
  end

  # TAX-2 — 수금 마감일(WriteDate 근거). 마지막 입금의 입금일(PAY-1/2 기록)이며, 입금 이력이
  # 비정상 공백인 마감 건은 마감일 기준 오늘로 폴백한다(IssueService 전용 — draft·미수 건엔 nil).
  def settled_paid_on
    return nil unless paid?

    payments.order(:paid_on).last&.paid_on || Date.current
  end

  def unsettled?
    !draft? && !paid? && !voided?
  end

  def voidable?
    VOIDABLE_STATUSES.include?(status)
  end

  # TAX-1 ⑦(Q50) — 공급받는자(거래처) 사업자번호가 공급자(회원)와 같은 자기 발행인가.
  # 양쪽 모두 하이픈을 제거한 숫자다(Client#corp_num·User의 10자리 검증).
  def tax_invoice_self_issued?
    user.corp_num.present? && client.corp_num == user.corp_num
  end

  # TAX-1 ⑪(Q55) — 사업자번호 없음은 '비대상' 안내이고, 여기는 사업자번호는 있으나 바로빌
  # 발급에 필수인 대표자명·주소가 비어 있는 경우다(결제 전 차단 — -11203 결제 뒤 실패 방지).
  def tax_invoice_client_info_incomplete?
    client.corp_num.present? && (client.ceo_name.blank? || client.corp_addr.blank?)
  end

  # REM-7 — 청구 건 단위 발송 보류 여부(마킹은 PROMISE-7 입금 완료 회신 접수·U1 액션 경로)
  def reminders_suspended?
    reminders_suspended_at.present?
  end

  # REM-12·REM-13 — 시퀀스 자동 종결 여부(final_d14·promise_overdue 발송 성공·무효·수신거부)
  def sequence_finished?
    sequence_finished_at.present?
  end

  # REM — 보류·종결·거래처 수신거부·거래처 보류가 없는 발송 가능 상태(가드·상태 표기 공용 판정)
  def reminders_active?
    !reminders_suspended? && !sequence_finished? && client&.reminders_active?
  end

  # PLAN-3·Q28 — 청구 건당 발송 상한(5통) 도달 여부. 집계(MessageLog.cap_sent_count — 채무자
  # 향 sent 중 시퀀스성 템플릿 origin 무관 + 수동 발송 템플릿 무관)의 판정 단일 출처로
  # Reminders::SendService 가드·사전통보/재개 판정(steps_due_today)·상세 화면 컨텍스트가
  # 함께 위임해 쓴다. 상한 도달은 시퀀스를 종결하지 않는다(Q28 — 종결 마킹과 별개 상태).
  def reminder_cap_reached?
    MessageLog.cap_sent_count(id) >= MessageLog::SEQUENCE_CAP
  end

  # PLAN-3·Q11 — 수동 발송 상한(채무자 향 sent 전체 5통 — 템플릿·origin 무관 총량) 도달 여부.
  # Reminders::SendService#manual_cap_reached? 가드와 상세 화면의 「지금 1통 보내기」·「다음
  # 안내」 숨김 판정(RemindersContext @manual_cap_reached)이 위임해 쓴다(마감 리뷰 W-3 —
  # 2026-11-26). 자동 상한(reminder_cap_reached?)과 집계가 다르다 — 자동 1회성(partial_paid
  # 등·Q10 집계 밖)만으로 도달한 청구는 이 판정에만 걸린다.
  def manual_reminder_cap_reached?
    MessageLog.where(invoice_id: id, recipient_role: :debtor, status: :sent)
              .count >= MessageLog::SEQUENCE_CAP
  end

  # 발행(INV-4 draft→issued) — 채번(INV-1)·토큰(SHARE-1)·유효기간(SHARE-2)을 발급하고
  # PLAN-1 한도를 검사한다. 일별 채번 경합은 고유 인덱스 위반 시 재시도로 흡수한다.
  def issue!
    return false unless draft?

    self.status = :issued
    self.issued_at = Time.current
    reset_due_on_if_prefilled  # INV-3 — 미수정 프리필 만기일은 발행일 기준으로 재계산
    self.token = SecureRandom.urlsafe_base64(TOKEN_URLSAFE_BYTES)
    self.token_expires_at = (due_on + TOKEN_VALIDITY_DAYS_AFTER_DUE).end_of_day

    attempts = 0
    begin
      transaction do
        assign_issue_number
        save!(context: :issue)
        consume_collection_pass!
      end
    rescue ActiveRecord::RecordNotUnique
      attempts += 1
      retry if attempts < 5
      errors.add(:base, "청구번호 발급에 실패했습니다. 잠시 후 다시 시도해 주세요")
      return false
    rescue PaymentPass::UsesExhausted
      # 검증 통과 후 경합으로 패스가 소진된 경우 — 발행 전체(저장 포함)를 원자적으로 취소한다.
      errors.add(:base, "사용 가능한 수금 패스가 없어 발행할 수 없습니다. 패스를 구매하거나 Plus로 전환해 주세요")
      return false
    end
    true
  rescue ActiveRecord::RecordInvalid
    false
  end

  # 무효(INV-6) — 발행 계열만 가능하며 링크 토큰을 즉시 폐기한다. 시퀀스는 unsettled 스캔
  # 제외로 자동 중단되지만, 종결 시각을 함께 기록해 REM-12 이력·판정의 근거로 남긴다.
  def void!
    unless voidable?
      errors.add(:base, "발행된 청구서만 무효 처리할 수 있습니다")
      return false
    end

    self.status = :voided
    self.voided_at = Time.current
    self.token = nil
    self.sequence_finished_at ||= Time.current
    save
  end

  # SHARE-2 — 링크 수동 재발급: 새 토큰으로 교체해 기존 링크를 즉시 무효화한다(재발급 이전
  # 링크 접근은 뷰어 VIEW-6 안내로 귀결). 유효기간(token_expires_at)은 만기일 기준 그대로
  # 유지하며, 무효 처리된 건은 INV-6에 따라 재발급할 수 없다. 토큰은 INV-5 보호 컬럼이
  # 아니므로 본문 불변 가드와 충돌하지 않는다.
  def regenerate_token!
    if draft? || voided?
      errors.add(:base, "발행된 청구서의 링크만 재발급할 수 있습니다")
      return false
    end

    self.token = SecureRandom.urlsafe_base64(TOKEN_URLSAFE_BYTES)
    save
  end

  # INV-4 — 최초 열람 전이(issued→viewed). status 단일 컬럼 조건부 UPDATE로 원자화해 동시
  # 열람에서도 정확히 1회 적용된다. status는 INV-5 보호 컬럼(PROTECTED_CONTENT_COLUMNS)이
  # 아니므로 본문 불변 가드와 충돌하지 않으며, 발행 계열의 viewed 진입은 이 메서드가 유일한
  # 허용 경로다(ViewEvents::TrackService만 호출한다).
  def mark_viewed!
    self.class.where(id: id, status: self.class.statuses.fetch(:issued))
        .update_all(status: self.class.statuses.fetch(:viewed), updated_at: Time.current) == 1
  end

  # INV-4 — 약속 접수 전이(issued|viewed→promised). mark_viewed!와 동일한 status 조건부 UPDATE로
  # 원자화해 동시 응답에서도 정확히 1회 적용된다. paid_report·inquiry 접수는 호출되지 않고
  # 상태를 바꾸지 않는다(PROMISE-7 — 수금 마감은 U1 확인으로만). 이미 promised 등으로
  # 조건 불일치면 무변경(false) — 약속 재응답(이력 보존)도 흡수한다.
  def mark_promised!
    self.class.where(id: id, status: self.class.statuses.slice(:issued, :viewed).values)
        .update_all(status: self.class.statuses.fetch(:promised), updated_at: Time.current) == 1
  end

  # INV-4 — 수금 완료 전이(미수 계열→paid). mark_promised!와 동일한 status 조건부 UPDATE로
  # 원자화해 동시 마감에서도 정확히 1회 적용된다. PAY-1 원클릭 마감의 유일한 상태 진입 경로며,
  # 호출 전 잔액 도달 검증은 Payments::RecordService(청구서 행 잠금 하)가 담당한다. status는
  # INV-5 보호 컬럼이 아니므로 본문 불변 가드와 충돌하지 않는다.
  def mark_paid!
    self.class.where(id: id, status: self.class.statuses.slice(*PAYABLE_STATUSES).values)
        .update_all(status: self.class.statuses.fetch(:paid), updated_at: Time.current) == 1
  end

  # INV-4 — 부분입금 전이(미수 계열→partially_paid). PAY-2 — 잔액은 total_amount−입금 합계로
  # 재계산되며(Invoice#remaining_amount), 미수 계열이므로 연체 파생 판정·DASH 집계에 계속
  # 포함된다. 이미 partially_paid인 재기록은 조건이 계속 일치해 무변경(true) — 부분입금 반복을
  # 흡수한다.
  def mark_partially_paid!
    self.class.where(id: id, status: self.class.statuses.slice(*PAYABLE_STATUSES).values)
        .update_all(status: self.class.statuses.fetch(:partially_paid),
                    updated_at: Time.current) == 1
  end

  # INV-4 — 연체 저장 전이(issued|viewed|partially_paid→overdue). Reminders::OverdueMarkJob이
  # 매일 07:00 KST에 호출한다(TIME-1). status 조건부 UPDATE로 원자화·멱등(재실행 무해)이며
  # promised는 제외된다 — 약속 트랙 유지(PROMISE-3). overdue 스코프 주석("enum 자동 전환은
  # F-REM 스케줄러와 함께")의 이행이다.
  def mark_overdue!
    self.class.where(id: id, status: self.class.statuses.slice(:issued, :viewed, :partially_paid).values)
        .update_all(status: self.class.statuses.fetch(:overdue), updated_at: Time.current) == 1
  end

  # REM-12·REM-13 — 시퀀스 자동 종결 기록. Reminders::SendService가 final_d14·promise_overdue
  # 발송 성공 시 호출하고, void!(INV-6)와 refusal 접수(Promises::RegisterService — VIEW-7 즉시
  # 중단)도 기록한다. 타임스탬프 기록만 수행하므로 update_columns로 검증·본문 불변 가드를
  # 우회하며, 멱등(이미 종결된 건은 무변경)이다.
  def finish_sequence!
    return false if sequence_finished?

    update_columns(sequence_finished_at: Time.current, updated_at: Time.current)
    true
  end

  # REM-12·REM-13 — 시퀀스 수동 재개("이후 재개는 U1의 수동 재요청으로만 가능"). 종결
  # 마킹을 해소해 자동 스캔 모집합(Invoice.reminders_dispatchable)으로 되돌린다. 자동
  # 재개가 아니라 U1의 명시적 재요청의 실행이며, 해소 후 실제 발송 스텝 산정·소급 창
  # 판정은 기존 Reminders::DispatchService 논리를 그대로 따른다(창 경과 스텝은
  # PAST_WINDOW 차단 — 무한 소급 없음). 멱등(미종결 건은 무변경·false)이며, update_columns는
  # finish_sequence!와 같은 우회다(검증 불필요 마킹·INV-5 보호 컬럼 아님).
  def restart_sequence!
    return false unless sequence_finished?

    update_columns(sequence_finished_at: nil, updated_at: Time.current)
    true
  end

  # PAY-2 — 입금 누계(정수 원). 항상 최신값이 필요하므로 메서드 호출마다 합계를 조회한다
  # (연쇄 캐시 없음 — 마감 직전 동시 등록 반영이 잔액 정확성의 전제).
  def payments_total
    payments.sum(:amount)
  end

  # PAY-2 — 잔액 = 청구 총액 − 입금 합계. Q22(2026-11-16 오기록 정책 확정) — 과다입금은
  # 실제 입력 금액을 그대로 기록하므로 합계가 총액을 넘을 수 있고, 잔액은 0 하한으로
  # 클램프한다(잔액 0 처리 — 음수 잔액 노출·집계 왜곡 방지). DASH-1 미수 총액·연체
  # 금액과 솔라피 partial_paid 문구의 "잔액" 변수도 이 값 기준이다.
  def remaining_amount
    [ total_amount - payments_total, 0 ].max
  end

  # Q57 — 저장된 세율의 표기("3.3%"·"2.2%") — 회원 상세·뷰어·PDF 문구가 이 값을 쓴다.
  # 세율이 아직 비어 있으면(422 재렌더 등) 만기일 기준으로 표기한다.
  def withholding_rate_label
    WithholdingRate.label(withholding_rate_per_mille || WithholdingRate.per_mille_for(due_on))
  end

  # 금액 산식(정수 원) — 폼 실시간 요약(invoice_form_controller.js)과 동일 산식을 유지하고
  # 최종값은 서버 계산을 기준으로 한다.
  # - 행 합계 = Σ(수량 × 단가)
  # - 부가세 별도: 공급가액 = 행 합계, 부가세 = 공급가액의 10%(원 단위 반올림 — 사사오입)
  # - 부가세 포함: 청구 총액 = 행 합계, 공급가액 = (총액/1.1) 반올림, 부가세 = 총액 − 공급가액
  # - 원천징수(INV-2·Q57): 공급가액 × 적용 세율(천분율 33 또는 22) 내림, 실수령액 = 청구 총액 − 원천징수
  def self.compute_amounts(row_totals, tax_mode:, withholding_enabled:, withholding_rate_per_mille:)
    rows_sum = row_totals.sum
    separate = tax_mode.to_s == "separate"

    subtotal = separate ? rows_sum : (rows_sum * 10 + 5) / 11
    tax_amount = separate ? (subtotal + 5) / 10 : rows_sum - subtotal
    total_amount = subtotal + tax_amount
    withholding = withholding_enabled ? subtotal * withholding_rate_per_mille / 1000 : 0

    { subtotal: subtotal, tax_amount: tax_amount, total_amount: total_amount,
      withholding_amount: withholding, net_amount: total_amount - withholding }
  end

  private

  # Q57 — 새 청구서의 세율이 비어 있으면 만기일이 속한 해의 세율로 정한다(회원이 고른 값은 그대로).
  def assign_default_withholding_rate
    self.withholding_rate_per_mille ||= WithholdingRate.per_mille_for(due_on)
  end

  # 거래처는 본인 소유만 허용(소유권 격리 — Client와 동일 원칙)
  def client_must_be_owned
    return if client.nil? || user_id.nil?
    return if client.user_id == user_id

    errors.add(:client_id, "본인의 거래처만 선택할 수 있습니다")
  end

  # PLAN-1 — 당월 발행 건수 기준. 무효 처리된 건도 발행 이력이므로 포함해 산정한다.
  # 판정은 구독 기준(User#monthly_invoice_limit_reached? — Free는 FREE_MONTHLY_INVOICE_LIMIT,
  # Plus는 무제한. 구독 행이 없는 기존 사용자는 상수 폴백). 사용 가능한 수금 패스가 있으면
  # 한도 판정을 통과시키며(PLAN-4), 발행 확정 시 consume_collection_pass!가 1건을 소비한다.
  def free_plan_monthly_issue_limit
    return if user.nil?
    issued_this_month = user.invoices.where(issued_at: Time.current.beginning_of_month..).count

    return unless user.monthly_invoice_limit_reached?(issued_this_month)

    errors.add(:base, "Free 플랜은 매월 #{FREE_MONTHLY_INVOICE_LIMIT}건까지 발행할 수 있습니다. Plus로 무제한 이용할 수 있습니다")
  end

  # PLAN-4 — Free 월 한도 초과 발행은 수금 패스를 1건 소비한다(이슈 #7 — 소비 지점 연결).
  # 저장과 소비를 같은 트랜잭션으로 묶어 "패스만 소비되고 발행은 실패"인 상태를 원천 차단한다.
  # 곧 만료되는 패스부터 소비하며, 검증 통과 뒤 경합으로 소진됐으면 UsesExhausted로 발행을
  # 되돌린다(use!의 잠금 재판정이 최종 방어).
  def consume_collection_pass!
    return if user.nil? || user.subscription&.plus?

    issued_this_month = user.invoices.where(issued_at: Time.current.beginning_of_month..).count
    return unless issued_this_month > FREE_MONTHLY_INVOICE_LIMIT

    pass = user.payment_passes.usable.order(:expires_at).first
    raise PaymentPass::UsesExhausted, "사용 가능한 수금 패스가 없습니다" unless pass

    pass.use!
  end

  # INV-5 — 발행 계열(갱신 직전 상태가 draft가 아닌 레코드)의 본문 불변 가드. 보호 컬럼
  # 변경 또는 품목 행 변경(중첩 attributes로 함께 넘어온 경우)이 감지되면 저장을 중단한다.
  # 초안→발행(issue!)과 그 안의 due_on 재계산, void!의 상태·토큰·voided_at 기록은 통과한다.
  def enforce_issued_content_immutable
    return if status_was == "draft"
    return if (changed & PROTECTED_CONTENT_COLUMNS).empty? && !item_rows_changed?

    errors.add(:base, "발행된 청구서는 내용을 수정할 수 없습니다")
    throw(:abort)
  end

  def item_rows_changed?
    items.any? { |item| item.new_record? || item.changed? || item.marked_for_destruction? }
  end

  def must_have_at_least_one_item
    return unless items.reject(&:marked_for_destruction?).empty?

    errors.add(:base, "품목 행을 1개 이상 입력해 주세요")
  end

  # INV-1 — 품목 행 수 상한(위 MAX_ITEMS). 삭제 예정 행은 제외하고 센다.
  def items_count_within_limit
    return if items.reject(&:marked_for_destruction?).count <= MAX_ITEMS

    errors.add(:base, "품목 행은 최대 #{MAX_ITEMS}개까지 입력할 수 있습니다")
  end

  # 0원 청구서 발행 차단(위 validate :total_amount_must_be_positive). before_validation의
  # recalculate_amounts가 저장 직전 재산정한 total_amount 기준으로 판정한다.
  def total_amount_must_be_positive
    return if total_amount.to_i.positive?

    errors.add(:base, :total_amount_must_be_positive)
  end

  # INV-3 — 발행 시점 만기일 확정: 초안 작성일+30일 프리필을 사용자가 수정하지 않은 경우
  # (due_on이 프리필 원값 created_at+30일과 동일) PRD 원문대로 발행일+30일로 재계산한다.
  # 사용자가 명시적으로 수정한 만기일은 그대로 존중한다.
  def reset_due_on_if_prefilled
    return if created_at.nil? || due_on != created_at.to_date + DEFAULT_DUE_IN_DAYS

    previous_default = WithholdingRate.per_mille_for(created_at.to_date + DEFAULT_DUE_IN_DAYS)
    self.due_on = issued_at.to_date + DEFAULT_DUE_IN_DAYS
    # Q57 — 세율이 옛 만기일의 기본값 그대로면 새 만기일 기준으로 다시 정한다(회원이 고른 값은 유지).
    self.withholding_rate_per_mille = WithholdingRate.per_mille_for(due_on) if withholding_rate_per_mille == previous_default
  end

  # INV-1 — BD-YYYYMMDD-NNN 일별 순번 채번. 서비스 전역 일별 순번으로 고유 인덱스
  # 단일 기준을 만족하며, 경합 시 RecordNotUnique 재시도로 재채번한다.
  def assign_issue_number
    prefix = "BD-#{issued_at.to_date.strftime("%Y%m%d")}-"
    sequence = self.class.where("issue_number LIKE ?", "#{prefix}%").count + 1
    self.issue_number = "#{prefix}#{format("%03d", sequence)}"
  end

  # 품목 행(삭제 예정 행 제외)에서 금액 계산 컬럼을 재산정한다. nested attributes가
  # 검증 전 메모리에 적용되므로 저장 직전 최신값으로 계산된다.
  def recalculate_amounts
    rows = items.reject(&:marked_for_destruction?)
    amounts = self.class.compute_amounts(
      rows.map { |item| item.quantity.to_i * item.unit_price.to_i },
      tax_mode: tax_mode, withholding_enabled: withholding_enabled,
      withholding_rate_per_mille: withholding_rate_per_mille
    )
    assign_attributes(amounts)
  end
end
