# 알림톡 발송 이력(F-REM — REM-6·P4·SEC-5·PLAN-3) — 모든 발신 시도(성공·실패·스킵)의 영구 기록.
# 사용자 임의 삭제 경로가 없다(P4). recipient_role로 채무자(debtor)/프리랜서(user) 수신을 구분하고,
# template_key는 credentials solapi.template_ids의 키(ALIMTALK_TEMPLATES.md)와 동일 문자열이다.
# 채무자 향은 [invoice_id, template_key] 부분 유니크 인덱스(recipient_role=debtor AND
# status=pending)로 "동시 진행 슬롯 1개"(경합 선점)가 DB에서 보장된다(SEC-5). 동일 단계
# 1회 판정 자체는 SendService의 origin 무관 sent 조회가 담당한다(리뷰 C-1 — 수동 재발송이
# 보낸 단계를 자동 스캔이 다시 보내지 않는다). 사용자 향 알림과 수동 재발송(sent·failed·
# skipped는 인덱스 밖)은 인덱스 제약 없이 단계별 반복·재발송·이력 누적이 허용된다.
class MessageLog < ApplicationRecord
  # PLAN-3 상한 산정 대역 — 시퀀스성 템플릿(기본·약속 트랙). U1 알림(noti_*)은 상한 집계 밖이고,
  # 1회성 3종은 origin별로 다르다(결정 기록 Q10·Q11·Q28 — 아래 counted_for_cap 참조).
  SEQUENCE_TEMPLATE_KEYS = %w[
    invoice_notice confirm_d1 confirm_d1_opened requeue_d7 final_d14
    promise_d1 promise_overdue
  ].freeze
  # PROMISE-3(§7 58) — 약속 트랙 단계. 재약속 시 최신 약속(created_at) 이후 이력만 판정한다.
  PROMISE_TEMPLATE_KEYS = %w[ promise_d1 promise_overdue ].freeze
  # PLAN-3 — 청구 건당 시퀀스 상한 5통(대체문자 포함·수동 발송 포함 하드리밋 — REM-12와 정합)
  SEQUENCE_CAP = 5

  # invoice는 optional로 완화(F-ADMIN Run C — 티켓 답변 알림 noti_ticket_reply는 invoice가
  # 없다). invoice_id가 채워지는 기존 발송 경로(Reminders::SendService)는 변경 없음 —
  # nil 허용만 추가됐다. invoice·ticket 동시 지정은 오기록이므로 검증으로 막는다(아래).
  # recurring_invoice도 optional로 완화(§7 81 Q42 — 첫 발행 보류 통보 noti_recurring_held는
  # invoice 없이 스케줄이 대상). 세 대상 동시 지정은 오기록이므로 검증으로 막는다(아래).
  belongs_to :invoice, optional: true
  belongs_to :ticket, optional: true # ADMIN-8 티켓 답변 알림의 대상
  # INV-7·NOTI-3(Q42) — 첫 발행 보류 통보의 대상(청구서 없음). 발행 이력이 아니라 발송 이력의
  # 대상이므로 스케줄이 삭제돼도 이력은 남는다(P4).
  belongs_to :recurring_invoice, optional: true
  belongs_to :user  # 소유 U1 — REM-6 이력의 소유자. invoice.user와 일치를 검증한다.

  enum :recipient_role, { debtor: 0, user: 1 }, default: :debtor
  enum :origin, { auto: 0, manual: 1 }, default: :auto
  enum :status, { pending: 0, sent: 1, failed: 2, skipped: 3 }, default: :pending

  validates :template_key, presence: true
  validate :user_must_own_invoice
  validate :single_subject

  # NOTI-2 주간 다이제스트(사용자 향 요약) — invoice·ticket 어느 대상도 아닌 발송임을 표기한다.
  # attribute 선언(스키마 선언 병행 — message_logs.digest boolean default false, 3-S 통합
  # 마이그레이션)이라 컬럼 생성 전에도 모델이 로드된다. digest=true일 때만 single_subject의
  # "둘 중 정확히 하나" 제약을 면제받는다(기존 청구·티켓 경로 불변).
  attribute :digest, :boolean, default: false

  # variables — 발송 시 조립한 #{변수명} 치환값 기록(REM-6 문구 버전 추적의 보조 증거)
  serialize :variables, coder: JSON

  # PLAN-3 상한 카운트(Q28 — 2026-11-25 확정 집계) — 채무자 향 sent 중 시퀀스성 템플릿
  # (origin 무관 — auto+manual 합산)과 수동 발송(템플릿 무관)을 더한다. Q11("상한의 산정
  # 대상은 시퀀스성 자동 발송 및 수동 발송")의 구현으로, 수동 issue_notice 반복 5통 뒤
  # 자동 단계(confirm_d1 등)가 이어지던 우회를 막는다. 자동 1회성 3종(auto issue_notice·
  # partial_paid·paid_thanks)과 U1 향 알림(noti_*·recipient_role=user)은 이벤트성 발송이라
  # 집계 밖이다(Q10). skipped·failed는 미발송이라 대상이 아니다.
  scope :counted_for_cap, ->(invoice_id) {
    base = where(invoice_id: invoice_id, recipient_role: :debtor, status: :sent)
    base.where(template_key: SEQUENCE_TEMPLATE_KEYS).or(base.where(origin: :manual))
  }
  scope :created_since, ->(time) { time ? where(created_at: time..) : all }

  def self.cap_sent_count(invoice_id)
    counted_for_cap(invoice_id).count
  end

  # REM-6 — 한글 라벨의 단일 출처. 화면(헬퍼 App::RemindersHelper)·CSV 내보내기
  # (Exports::CsvService — SEC-4)·알림톡 변수(Reminders::SendService)가 함께 쓴다.
  # template_key는 credentials solapi.template_ids의 키(ALIMTALK_TEMPLATES.md)와 동일 문자열이다.
  TEMPLATE_LABELS = {
    "invoice_notice" => "만기 예정 안내",
    "confirm_d1" => "입금 확인 안내",
    "confirm_d1_opened" => "입금 확인 안내(열람 건)",
    "requeue_d7" => "재안내(만기 7일 후)",
    "final_d14" => "최종 안내(만기 14일 후)",
    "issue_notice" => "발행 안내",
    "promise_d1" => "약속일 전날 안내",
    "promise_overdue" => "약속일 경과 안내",
    "partial_paid" => "부분입금 확인·잔액 안내",
    "paid_thanks" => "마감 확인·감사 안내",
    "noti_opened" => "열람 알림",
    "noti_promise" => "약속 접수 알림",
    "noti_deposit_reply" => "입금 완료 회신 알림",
    "noti_inquiry" => "문의 접수 알림",
    "noti_refusal" => "수신 거부 접수 알림",
    "noti_prenotice" => "발송 예정 사전 통보",
    "noti_promise_unkept" => "약속 미이행 알림",
    "noti_due_soon" => "만기 임박 알림",
    "noti_due_soon_group" => "만기 임박 알림(묶음)",
    "noti_ticket_reply" => "문의 답변 등록 알림",
    "noti2_weekly_digest" => "주간 수금 요약",
    "noti_recurring_issued" => "반복 청구 발행 안내",
    "noti_recurring_held" => "반복 청구 발행 보류 안내",
    "noti_tax_issued" => "세금계산서 발행 안내",
    "phone_verification" => "가입 인증번호"
  }.freeze

  # REM-6 — 스킵 사유(error_code — Reminders::SendService·DispatchService)의 U1용 문구.
  # 문구는 "독촉·연체" 대신 "안내" 어휘를 쓴다(LP-12·REM-2 톤 준칙 — U1 향 UI 문구).
  SKIP_REASON_LABELS = {
    "REFUSED" => "거래처가 추가 안내 수신을 거부하여 발송하지 않았습니다",
    "SUSPENDED" => "안내가 보류 중이어서 발송하지 않았습니다",
    "FINISHED" => "정기 안내가 종결되어 발송하지 않았습니다",
    "INVALID_STATUS" => "발송할 수 없는 청구서 상태여서 발송하지 않았습니다",
    "INELIGIBLE_PLAN" => "무료 플랜은 자동 안내 대상이 아니어서 발송하지 않았습니다",
    "CAP_REACHED" => "청구 건당 발송 상한(5통)에 도달하여 발송하지 않았습니다",
    "NO_PHONE" => "알림 수신 번호가 없어 발송하지 않았습니다",
    "PAST_WINDOW" => "발송 가능 시점이 경과하여 발송하지 않습니다",
    "DATE_BOUND_PASSED" => "안내 예정일이 지나 더 이상 이 안내를 보내지 않습니다"
  }.freeze

  # REM-6 — 발송 상태(status enum)의 한글 라벨.
  STATUS_LABELS = { "pending" => "예정", "sent" => "발송됨", "failed" => "실패", "skipped" => "제외" }.freeze
  # REM-6·REM-8 — 수신자·발신 경로의 한글 라벨.
  RECIPIENT_ROLE_LABELS = { "debtor" => "거래처", "user" => "회원" }.freeze
  ORIGIN_LABELS = { "auto" => "자동", "manual" => "직접" }.freeze

  # 미지 키는 원문 폴백 — 새 템플릿 추가 전 발송분도 이력이 읽히게 한다.
  def self.template_label(template_key)
    TEMPLATE_LABELS.fetch(template_key.to_s, template_key)
  end

  # 미지 사유는 보수적 기본 문구 — "독촉·연체" 어휘를 피한다(REM-2).
  def self.skip_reason_label(error_code)
    SKIP_REASON_LABELS.fetch(error_code.to_s, "발송하지 않았습니다")
  end

  private

  # Run C — 티켓 알림(invoice nil·ticket 있음)과 청구 발송(invoice 있음)은 배타적이다.
  # §7 81(Q42) — 반복 청구 보류 통보(invoice·ticket 없음, recurring_invoice 있음)까지 확장.
  # 셋을 다 채우거나 다 비운 기록은 우회 경로의 오기록으로 차단한다(P4 기록의 정합성).
  # 예외 — NOTI-2 주간 다이제스트(digest=true)만 모두 null을 허용한다(사용자 향 요약 발송).
  def single_subject
    return if digest?

    subjects = [ invoice_id, ticket_id, recurring_invoice_id ].compact.size
    errors.add(:ticket_id, "청구서·티켓·반복 청구 중 정확히 하나만 지정해야 합니다") unless subjects == 1
  end

  # 데이터 무결성 — 이력의 소유자는 청구서 소유자(U1)와 일치해야 한다. 발송 계층(SendService)이
  # invoice.user_id로만 생성하지만, 콘솔·러너 등 우회 경로의 오기록을 차단한다.
  def user_must_own_invoice
    return if invoice.nil? || user_id == invoice.user_id

    errors.add(:user_id, "발송 이력의 소유자는 청구서 소유자와 일치해야 합니다")
  end
end
