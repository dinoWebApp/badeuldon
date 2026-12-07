require "test_helper"
require_relative "../../test_helpers/fake_solapi_client"
require_relative "../../test_helpers/solapi_stubbing"
require_relative "../../test_helpers/reminder_factories"

# NOTI-2 주간 다이제스트(Q44 — 2026-12-07 확정) 테스트 — 월요일 09:30 KST recurring 진입점,
# 집계(완전한 지난 주 월~일 — 만기·약속·수금 3지표·모두 청구서 단위·타 사용자 미포함),
# 발행 이력 없는 회원 조기 스킵(Q44), NO_TEMPLATE skipped 기록(NOTI-3 선례 — 솔라피 실호출
# 0건 단정), 주 단위 결정적 키 멱등(SEC-5)·failed 재시도 행 재사용·RateLimit 재상승(Q44),
# 대상 필터(토글 off·발행 이력 부재), 토글 저장 경로 303/422(C-3 회귀 포함).
# 시나리오 기준: PRD §6.12 NOTI-2·§7 Q44·_workspace/parallel/T5/spec.md.
class Noti::WeeklyDigestTest < ActionDispatch::IntegrationTest
  include SolapiStubbing
  include ReminderFactories

  fixtures :users, :clients, :invoices, :promises

  NO_TEMPLATE = Solapi::ApiError.new(status: 400, code: "MISSING_TEMPLATE",
                                     message: "템플릿을 찾을 수 없습니다").freeze
  RATE_LIMIT = Solapi::ApiError.new(status: 400, code: "HTTP_400",
                                    message: "동일 수신번호로 인해 발송이 거부되었습니다").freeze
  TIMEOUT = Solapi::ApiError.new(status: nil, code: "TIMEOUT",
                                 message: "응답 시간이 초과되었습니다").freeze

  def no_template_client
    FakeSolapiClient.new(raise_on: { "noti2_weekly_digest" => NO_TEMPLATE })
  end

  # 2026-11-16 = 월요일(TIME-1 KST) — 실행 시각은 월요일 오전(Q44 발송 시각 09:30과 동일 조건).
  def digest_monday
    Time.zone.parse("2026-11-16 09:30")
  end

  # Q44 — 기간 시작 = 지난주 월요일 00:00 KST(2026-11-09).
  def period_start
    digest_monday.beginning_of_week - 7.days
  end

  def digest_log(user)
    MessageLog.find_by(user_id: user.id, template_key: "noti2_weekly_digest",
                       scheduled_at: period_start)
  end

  # 발행 이력(issued_at)까지 채운 청구서 — 서비스의 Q44 조기 스킵 판정 기준을 충족시킨다.
  def create_issued_invoice(user, client, due_on:)
    invoice = create_reminder_invoice(user: user, client: client, due_on: due_on, with_link: false)
    invoice.update_columns(issued_at: digest_monday - 3.days)
    invoice
  end

  # ── 서비스 — NO_TEMPLATE skip·멱등 ──

  test "템플릿 미등록 상태의 발송은 skipped(NO_TEMPLATE)로 기록되고 솔라피 성공 호출이 없다 (NOTI-3 선례)" do
    fake = no_template_client
    travel_to(digest_monday) do
      result = Noti::WeeklyDigestService.new(user: users(:delta), client: fake).call

      assert_equal :skipped, result
      log = digest_log(users(:delta))
      assert_not_nil log
      assert_predicate log, :skipped?
      assert_equal "NO_TEMPLATE", log.error_code
      assert_predicate log, :digest?                      # digest=true — 단일_subject 면제 기록
      assert_nil log.invoice_id                           # 사용자 레벨 발송 — 청구서 비귀속
      assert_empty fake.successful_calls                  # 솔라피 성공 호출 0건 단정(NO_TEMPLATE은 호출 기록만)
    end
  end

  test "같은 주 키 재실행은 duplicate로 흡수되고 MessageLog 누적이 없다 (SEC-5·주 단위 결정적 키)" do
    fake = no_template_client
    travel_to(digest_monday) do
      Noti::WeeklyDigestService.new(user: users(:delta), client: fake).call

      assert_no_difference -> { MessageLog.where(user_id: users(:delta).id).count } do
        assert_equal :duplicate,
                     Noti::WeeklyDigestService.new(user: users(:delta), client: fake).call
      end
      assert_empty fake.successful_calls                  # 재실행도 성공 발송 없음
    end
  end

  test "전화번호가 없는 사용자는 NO_PHONE skipped로 기록된다 (발송 시도 전 가드)" do
    users(:delta).update_columns(phone: nil)
    fake = no_template_client
    travel_to(digest_monday) do
      assert_equal :skipped, Noti::WeeklyDigestService.new(user: users(:delta), client: fake).call

      assert_equal "NO_PHONE", digest_log(users(:delta)).reload.error_code
      assert_empty fake.calls
    end
  end

  # ── Q44 — 발행 이력 없는 회원 조기 스킵 ──

  test "발행한 청구서가 없는 회원은 이력·호출 없이 조기 스킵된다 (Q44)" do
    fake = no_template_client
    travel_to(digest_monday) do
      assert_equal :skipped, Noti::WeeklyDigestService.new(user: users(:gamma), client: fake).call

      assert_nil digest_log(users(:gamma))                # 조기 스킵 — 이력 미생성
      assert_empty fake.calls                             # 발송 시도 자체 없음
    end
  end

  test "초안만 있는 계정도 발행 이력이 없어 제외되고, 무효 처리돼도 발행 이력이 있으면 포함된다 (Q44)" do
    gamma = users(:gamma)
    travel_to(digest_monday) do
      draft = create_reminder_invoice(user: gamma, client: clients(:gamma_main),
                                      due_on: 5.days.from_now.to_date, with_link: false,
                                      status: :draft)

      fake = no_template_client
      assert_equal :skipped, Noti::WeeklyDigestService.new(user: gamma, client: fake).call
      assert_nil digest_log(gamma)                        # 초안만 — issued_at 없음 → 제외

      # 무효(voided)라도 발행 이력이 있으면 발송 대상 — NO_TEMPLATE skipped로 기록된다
      draft.update_columns(status: :voided, issued_at: Time.zone.parse("2026-11-10 09:00"))
      fake2 = no_template_client
      assert_equal :skipped, Noti::WeeklyDigestService.new(user: gamma, client: fake2).call
      log = digest_log(gamma)
      assert_not_nil log
      assert_equal "NO_TEMPLATE", log.error_code
    end
  end

  # ── 집계(Q44 — 완전한 지난 주·청구서 단위) ──

  test "집계는 지난주 월~일의 만기·약속·수금을 청구서 단위 3지표로 조립하고 타 사용자 청구를 포함하지 않는다 (Q44)" do
    travel_to(digest_monday) do
      delta = users(:delta)
      # 만기 도래 — 기간 내 1건(due_on 11/12)
      inv_due = create_issued_invoice(delta, clients(:delta_main), due_on: Date.new(2026, 11, 12))
      # 약속 등록 — 같은 청구에 재등록 2건 → 청구 1건. refusal은 약속이 아니므로 제외
      inv_promise = create_issued_invoice(delta, clients(:delta_main), due_on: Date.new(2026, 11, 30))
      inv_promise.promises.create!(kind: :this_week, promised_on: Date.new(2026, 11, 20),
                                   created_at: Time.zone.parse("2026-11-10 10:00"))
      inv_promise.promises.create!(kind: :this_week, promised_on: Date.new(2026, 11, 21),
                                   created_at: Time.zone.parse("2026-11-13 11:00"))
      inv_promise.promises.create!(kind: :refusal, created_at: Time.zone.parse("2026-11-11 12:00"))
      # 수금 완료 — 같은 청구의 분할 입금 2건 → 청구 1건·금액은 입금액 합계(부분입금 포함)
      inv_paid = create_issued_invoice(delta, clients(:delta_main), due_on: Date.new(2026, 11, 25))
      inv_paid.payments.create!(amount: 30_000, paid_on: Date.new(2026, 11, 10))
      inv_paid.payments.create!(amount: 20_000, paid_on: Date.new(2026, 11, 12))
      # 기간 밖 — 이번 주 월요일(오늘) 만기·입금은 지난주 집계에 포함되지 않는다
      create_issued_invoice(delta, clients(:delta_main), due_on: Date.new(2026, 11, 16))
      inv_paid.payments.create!(amount: 60_000, paid_on: Date.new(2026, 11, 16))
      # 타 사용자 청구 — delta 집계에 섞이지 않는다
      create_issued_invoice(users(:gamma), clients(:gamma_main), due_on: Date.new(2026, 11, 12))

      Noti::WeeklyDigestService.new(user: delta, client: no_template_client).call
      variables = digest_log(delta).reload.variables

      assert_equal "11/9~11/15", variables["기간"]         # 지난주 월요일~일요일 표기
      assert_equal "1", variables["만기건수"]              # inv_due 1건(오늘 만기분·gamma 제외)
      assert_equal "110,000", variables["만기금액"]
      assert_equal "1", variables["약속건수"]              # 재등록 2건 → 청구 1건·refusal 제외
      assert_equal "1", variables["수금건수"]              # 분할 입금 2건 → 청구 1건
      assert_equal "50,000", variables["수금금액"]          # 오늘 입금 60,000 제외
      assert_equal "델타디자인", variables["발행인명"]
    end
  end

  test "기간 경계 — 지난주 일요일은 포함되고 이번 주 월요일(오늘)과 그 이전은 제외된다 (Q44)" do
    travel_to(digest_monday) do
      delta = users(:delta)
      create_issued_invoice(delta, clients(:delta_main), due_on: Date.new(2026, 11, 9))   # 지난주 월 — 포함
      inv_sun = create_issued_invoice(delta, clients(:delta_main), due_on: Date.new(2026, 11, 15)) # 일요일 — 포함
      create_issued_invoice(delta, clients(:delta_main), due_on: Date.new(2026, 11, 16))  # 오늘 — 제외
      create_issued_invoice(delta, clients(:delta_main), due_on: Date.new(2026, 11, 8))   # 지난주 시작 전 — 제외
      inv_sun.payments.create!(amount: 10_000, paid_on: Date.new(2026, 11, 15))           # 일요일 입금 — 포함
      inv_sun.payments.create!(amount: 5_000, paid_on: Date.new(2026, 11, 16))            # 오늘 입금 — 제외
      inv_sun.promises.create!(kind: :this_week, promised_on: Date.new(2026, 11, 20),
                               created_at: Time.zone.parse("2026-11-15 23:00"))           # 일요일 약속 — 포함
      create_issued_invoice(delta, clients(:delta_main),
                            due_on: Date.new(2026, 11, 25)).promises.create!(
                              kind: :date_selected, promised_on: Date.new(2026, 11, 27),
                              created_at: Time.zone.parse("2026-11-16 09:00")             # 오늘 약속 — 제외
                            )

      Noti::WeeklyDigestService.new(user: delta, client: no_template_client).call
      variables = digest_log(delta).reload.variables

      assert_equal "2", variables["만기건수"]              # 11/9·11/15만
      assert_equal "220,000", variables["만기금액"]
      assert_equal "1", variables["약속건수"]              # 11/15 23:00만
      assert_equal "1", variables["수금건수"]
      assert_equal "10,000", variables["수금금액"]          # 11/15 입금만
    end
  end

  # ── 멱등·재시도(Q44) ──

  test "failed 이력 재시도는 같은 행을 재사용해 sent로 바꾸고 오류 필드를 비운다 (Q44)" do
    delta = users(:delta)
    fake = FakeSolapiClient.new
    travel_to(digest_monday) do
      MessageLog.create!(user: delta, template_key: "noti2_weekly_digest",
                         scheduled_at: period_start, digest: true, recipient_role: :user,
                         origin: :auto, status: :failed, error_code: "HTTP_400",
                         error_message: "동일 수신번호 거부", phone: delta.phone)
      failed_id = MessageLog.find_by(user_id: delta.id, template_key: "noti2_weekly_digest",
                                     scheduled_at: period_start).id

      assert_equal :sent, Noti::WeeklyDigestService.new(user: delta, client: fake).call
      log = MessageLog.find(failed_id)
      assert_equal failed_id, log.id                      # 같은 행 재사용 — 누적 없음
      assert_predicate log, :sent?
      assert_nil log.error_code
      assert_nil log.error_message
      assert_equal 1, fake.successful_calls.size
    end
  end

  test "같은 번호 거부(RateLimit)는 failed 기록 뒤 RateLimit으로 재상승한다 (Q44)" do
    fake = FakeSolapiClient.new(raise_on: { "noti2_weekly_digest" => RATE_LIMIT })
    travel_to(digest_monday) do
      error = assert_raises(Solapi::ApiError::RateLimit) do
        Noti::WeeklyDigestService.new(user: users(:delta), client: fake).call
      end
      assert_equal "HTTP_400", error.code

      log = digest_log(users(:delta))
      assert_predicate log, :failed?
      assert_equal "HTTP_400", log.error_code
    end
  end

  test "그 밖의 확정 실패는 failed 기록으로 끝나고 예외를 재상승하지 않는다 (Q44)" do
    fake = FakeSolapiClient.new(raise_on: { "noti2_weekly_digest" => TIMEOUT })
    travel_to(digest_monday) do
      # 재상승이 없어야 :failed로 정상 종료한다 — 예외가 나면 이 줄에서 테스트가 에러난다
      result = Noti::WeeklyDigestService.new(user: users(:delta), client: fake).call
      assert_equal :failed, result

      log = digest_log(users(:delta))
      assert_predicate log, :failed?
      assert_equal "TIMEOUT", log.error_code
    end
  end

  # ── 잡 — 대상 필터·에러 격리 ──

  test "잡은 토글 off·발행 이력 없는 사용자를 제외하고 나머지를 처리한다 (NOTI-2·Q44)" do
    users(:delta).update_columns(noti2_digest_enabled: false)     # 토글 off — 발행 이력은 있음
    users(:gamma).update_columns(phone: "")                       # 번호 부재 — 잡 쿼리 제외(청구도 0건)
    epsilon = users(:epsilon)                                     # 발행 이력 없음 — Q44 조기 스킵
    travel_to(digest_monday) do
      epsilon.clients.create!(name: "엡실론거래처", contact_name: "박담당", phone: "010-7777-8888")
      create_issued_invoice(epsilon, epsilon.clients.last, due_on: Date.new(2026, 11, 20))

      fake = no_template_client
      with_solapi_client(fake) do
        Noti::WeeklyDigestJob.perform_now
      end

      # delta(토글 off)·gamma(발행 이력 없음)는 이력 없음 — 유효 대상(epsilon)만 1건
      assert_nil MessageLog.find_by(user_id: users(:delta).id, template_key: "noti2_weekly_digest")
      assert_nil MessageLog.find_by(user_id: users(:gamma).id, template_key: "noti2_weekly_digest")
      epsilon_log = MessageLog.find_by(user_id: epsilon.id, template_key: "noti2_weekly_digest")
      assert_not_nil epsilon_log
      assert_predicate epsilon_log, :skipped?
      assert_equal "NO_TEMPLATE", epsilon_log.error_code
    end
  end

  # ── 토글 저장 경로(C-3 회귀 포함) ──

  test "토글 저장 성공은 303으로 리다이렉트되고 값이 반영된다 (NOTI-2 토글)" do
    sign_in_as users(:delta)

    patch app_notification_settings_path, params: { user: { noti2_digest_enabled: "false" } }
    assert_response :see_other
    assert_redirected_to app_profile_path
    assert_not users(:delta).reload.noti2_digest_enabled

    patch app_notification_settings_path, params: { user: { noti2_digest_enabled: "true" } }
    assert_response :see_other
    assert users(:delta).reload.noti2_digest_enabled
  end

  test "토글 저장 실패는 422을 응답하고 500(MissingTemplate)이 아니다 (C-3 회귀)" do
    user = users(:delta)
    # 전역 검증(remind_* — context 없음)이 이상 데이터에서 발동하도록 선주입
    user.update_columns(remind_start_hour: 3)

    sign_in_as user
    patch app_notification_settings_path, params: { user: { noti2_digest_enabled: "false" } }
    assert_response :unprocessable_entity
  end

  test "비인증 토글 저장은 로그인 화면으로 리다이렉트된다 (AUTH 가드)" do
    patch app_notification_settings_path, params: { user: { noti2_digest_enabled: "false" } }
    assert_response :redirect
    assert_redirected_to new_session_path
  end
end
