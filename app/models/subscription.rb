# 구독(F-PLAN — PLAN-1/2) — 사용자당 1행(user_id 고유 인덱스). plan이 현재 요금제(free/plus),
# status가 Plus 생명주기(체험→이용→해지→만료)를 표현한다. Free 가입 직후 행이 존재하며
# (User 생성 콜백), 한도 판정(Client·Invoice 검증)은 이 모델의 limit 메서드가 단일 판정점이다.
# 구독 레코드가 없는 기존 사용자(기능 도입 이전 가입)는 User의 폴백이 Free 상수를 적용한다.
class Subscription < ApplicationRecord
  # PLAN-2 — Plus 월 9,900원(부가세 포함). 자동 갱신 차감 금액의 단일 지점.
  PLUS_MONTHLY_PRICE = 9_900
  # PLAN-2 — 첫 14일 무료 체험
  TRIAL_DAYS = 14
  # 자동 갱신 주기 — 1개월
  PERIOD_MONTHS = 1

  # PLAN-5 dunning(결제 실패 재시도, 2026-11-16 확정) — 자동 갱신 차감 실패 시 D+1·D+3·D+7에
  # 동일 빌링키로 재차감한다. 3회(=DUNNING_RETRY_DELAYS.size) 모두 실패 시 구독 cancelled
  # (기간 말 만료 — 해지 정책과 동일). dunning_stage는 완료된 재시도 실패 횟수(0=정상).
  DUNNING_RETRY_DELAYS = [ 1, 3, 7 ].freeze
  DUNNING_MAX_STAGE = DUNNING_RETRY_DELAYS.size

  belongs_to :user
  # ADMIN-4 쿠폰(Q12) — 첫 Plus 차감에 1회 소비될 쿠폰 예약. 첫 차감 성공 트랜잭션에서
  # nil로 환원되므로 "적용 1회·재과금 정상가"가 상태로 보장된다(UpgradeService 참조).
  belongs_to :coupon, optional: true

  enum :plan, { free: 0, plus: 1 }, default: :free
  # status — trialing: 체험 중, active: 이용 중(Free 가입 기본값 포함 — 현재 요금제가 효력 중),
  # cancelled: 해지(기간 종료까지 Plus 유지 — PLAN-5), expired: 만료(Free 강등 완료)
  enum :status, { trialing: 0, active: 1, cancelled: 2, expired: 3 }, default: :active

  # 포트원 고객 식별자(customer.id) 고유(값 있을 시) — DB 부분 고유 인덱스와 이중 방어
  validates :pg_customer_key, uniqueness: true, allow_nil: true

  # 새 구독에는 즉시 포트원 고객 식별자를 부여한다 — 카드(빌링) 인증 위젯의 customerId로
  # 쓰이며 사용자당 안정적으로 재사용된다(재등록마다 새 키를 만들지 않는다).
  before_create { self.pg_customer_key ||= SecureRandom.uuid }

  # ── PLAN-1 한도 판정(단일 판정점) ──────────────────────────────────────────
  # Free는 상수값(Client·Invoice의 기존 상수를 단일 소스로 재사용), Plus는 무제한.
  # count는 호출부에서 산정한 현재 건수(거래처 수·당월 발행 수)다.

  def client_limit_reached?(current_count)
    return false if plus?

    current_count >= Client::FREE_CLIENT_LIMIT
  end

  def monthly_invoice_limit_reached?(current_count)
    return false if plus?

    # PLAN-4 — 사용 가능한 수금 패스가 있으면 한도 초과분을 패스로 발행한다(이슈 #7).
    # 발행 시점에 Invoice#issue!가 패스를 1건 소비한다.
    return false if user.payment_passes.usable.exists?

    current_count >= Invoice::FREE_MONTHLY_INVOICE_LIMIT
  end

  # ── dunning(PLAN-5) — 재시도 진행 판정·성공 시 초기화 ────────────────────────

  # 재시도 대기 중인 구독인가 — 이용 중(active)이면서 차감 실패 후 재시도 스케줄이 잡혀 있는
  # 상태. status를 판정에 포함해 해지(cancelled)·만료(expired) 구독이 D+1 재차감(DunningRetryJob)
  # 대상이 되지 않게 하고(PLAN-5 — 해지 후 신규 과금 없음), 3회 소진 cancel! 후 stage=3 잔존이
  # 갱신 스윕의 expire! 경로를 막는 일이 없게 한다(renew의 dunning 가드 — C-1·C-2·W-7).
  def dunning_active?
    active? && (dunning_stage.positive? || next_retry_at.present?)
  end

  # dunning 초기화 — 재차감 성공(주기 연장) 시 호출된다. 멱등(이미 0이면 무변경).
  def reset_dunning!
    return if dunning_stage.zero? && next_retry_at.nil?

    update!(dunning_stage: 0, next_retry_at: nil)
  end

  # ── 생명주기 ──────────────────────────────────────────────────────────────

  # PLAN-2 — 무료 체험은 계정당 1회다. used_trial 플래그는 체험 만료·강등 후에도 유지되므로
  # 만료 직후 재체험(무한 14일 Plus)이 불가능하다(이슈 #2).
  class TrialAlreadyUsedError < StandardError; end

  # 체험 시작(PLAN-2) — Plus 전환 + 14일 후 체험 종료. 이미 Plus면 호출하지 않는다
  # (UpgradeService가 가드), 체험 이력이 있으면 1회 가드로 거부한다.
  def start_trial!
    raise TrialAlreadyUsedError, "무료 체험은 이미 사용되었습니다" if used_trial?

    update!(plan: :plus, status: :trialing, trial_ends_at: TRIAL_DAYS.days.from_now,
            used_trial: true)
  end

  # 체험 중(체험 종료일이 미래)인가 — 아직 결제한 유료 주기가 없는 구간(Q34).
  def in_active_trial?
    trialing? && trial_ends_at.present? && trial_ends_at > Time.current
  end

  # 해지 후 잔여 이용 기간 중인가 — 이미 결제했거나 체험 잔여가 남아 있는 구간(Q34).
  def in_cancelled_grace_period?
    cancelled? && current_period_end.present? && current_period_end > Time.current
  end

  # 카드 등록 완료(빌링키 발급 성공 — 선불 주기, PLAN-5·Q34):
  # ① 체험 중 등록(in_active_trial?) — 아직 결제한 기간이 없으므로 current_period_start =
  #    current_period_end = trial_ends_at으로 두고, 체험 종료 시점에 SubscriptionRenewalJob이
  #    첫 차감을 수행한다(체험 중 해지 시 체험 종료일에 Plus 종료 — 매출 누수 차단).
  # ② 해지 잔여 기간 중 재등록(in_cancelled_grace_period?) — 기존 주기 말까지는 이미
  #    결제(또는 체험)된 기간이므로 current_period_end를 유지한 채 활성으로 복귀한다.
  # ③ 체험 없이(또는 만료 후) 등록 — UpgradeService#register_card에서 즉시 첫 차감 성공 후
  #    호출되며, 지금부터 1개월(now ~ now+period)의 선불 유료 주기를 시작한다.
  def activate!(billing_key:, period: PERIOD_MONTHS)
    if in_active_trial?
      update!(plan: :plus, status: :active, pg_billing_key: billing_key,
              current_period_start: trial_ends_at, current_period_end: trial_ends_at)
    elsif in_cancelled_grace_period?
      update!(plan: :plus, status: :active, pg_billing_key: billing_key)
    else
      now = Time.current
      update!(plan: :plus, status: :active, pg_billing_key: billing_key,
              current_period_start: now, current_period_end: now + period.months)
    end
  end

  # 해지(PLAN-5·Q34) — 결제한 유료 주기는 기간 종료까지 Plus 유지, 체험 중(결제한 기간 없음)에
  # 해지하면 체험 종료일(trial_ends_at)에 종료되도록 current_period_end를 맞춘다.
  # 실제 강등은 종료 시점 이후 SubscriptionRenewalJob(또는 SubscriptionTrialExpiryJob)이 수행한다.
  def cancel!
    attrs = { status: :cancelled }
    if trial_ends_at.present? && (trialing? || trial_ends_at > Time.current)
      attrs[:current_period_end] = trial_ends_at
    end
    update!(attrs)
  end

  # 만료 — Free로 강등하고 카드·주기 정보를 폐기한다. used_trial 플래그는 유지된다
  # (재체험 차단 — 이슈 #2). 재가입(카드 재등록) 시 activate!가 새 빌링키·주기로 덮어쓴다.
  def expire!
    update!(plan: :free, status: :expired, trial_ends_at: nil, pg_billing_key: nil,
            current_period_start: nil, current_period_end: nil)
  end
end
