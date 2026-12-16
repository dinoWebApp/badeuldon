require "test_helper"

# 청구서 도메인 모델 테스트 — 금액 산식(03 §2 명세)·INV-1 채번·INV-3 만기 재계산·INV-4 파생 연체·
# INV-5 발행본 본문 불변(모델 가드)·INV-6 무효 전이·PLAN-1 월 한도·품목 행 상한.
# 시나리오 기준: _workspace/03_implementation.md §2·§3·Phase 6 수정 이력, _workspace/05_review.md §2·§5.
# 시간 의존 검증은 travel_to로 KST(2026-10-12 기준)를 고정한다(TIME-1). 외부 API 호출 없음.
class InvoiceTest < ActiveSupport::TestCase
  # ── 금액 산식(Invoice.compute_amounts — 정수 원 단일 지점) ──

  test "금액 산식 — 별도 모드는 행 합계를 공급가액으로 부가세 10%를 더한다" do
    assert_equal(
      { subtotal: 100_000, tax_amount: 10_000, total_amount: 110_000,
        withholding_amount: 0, net_amount: 110_000 },
      Invoice.compute_amounts([ 100_000 ], tax_mode: :separate, withholding_enabled: false, withholding_rate_per_mille: 33)
    )
  end

  test "금액 산식 — 부가세 사사오입 경계(104→10·105→11·정확반 15→2)" do
    assert_equal 10, Invoice.compute_amounts([ 104 ], tax_mode: :separate, withholding_enabled: false, withholding_rate_per_mille: 33)[:tax_amount]
    assert_equal 11, Invoice.compute_amounts([ 105 ], tax_mode: :separate, withholding_enabled: false, withholding_rate_per_mille: 33)[:tax_amount]
    assert_equal 2, Invoice.compute_amounts([ 15 ], tax_mode: :separate, withholding_enabled: false, withholding_rate_per_mille: 33)[:tax_amount]
  end

  test "금액 산식 — 포함 모드는 총액을 1.1로 역분해하고 총액을 보존한다" do
    assert_equal(
      { subtotal: 1_000_000, tax_amount: 100_000, total_amount: 1_100_000,
        withholding_amount: 0, net_amount: 1_100_000 },
      Invoice.compute_amounts([ 1_100_000 ], tax_mode: :included, withholding_enabled: false, withholding_rate_per_mille: 33)
    )
    # 극소 경계 — 109→공급 99·부가세 10, 11→공급 10·부가세 1, 1→공급 1·부가세 0
    assert_equal 99, Invoice.compute_amounts([ 109 ], tax_mode: :included, withholding_enabled: false, withholding_rate_per_mille: 33)[:subtotal]
    assert_equal 109, Invoice.compute_amounts([ 109 ], tax_mode: :included, withholding_enabled: false, withholding_rate_per_mille: 33)[:total_amount]
    assert_equal 10, Invoice.compute_amounts([ 11 ], tax_mode: :included, withholding_enabled: false, withholding_rate_per_mille: 33)[:subtotal]
    assert_equal 1, Invoice.compute_amounts([ 11 ], tax_mode: :included, withholding_enabled: false, withholding_rate_per_mille: 33)[:tax_amount]
    assert_equal({ subtotal: 1, tax_amount: 0, total_amount: 1 },
                 Invoice.compute_amounts([ 1 ], tax_mode: :included, withholding_enabled: false, withholding_rate_per_mille: 33)
                        .slice(:subtotal, :tax_amount, :total_amount))
  end

  test "금액 산식 — 원천징수는 공급가액의 3.3%를 원 단위 내림한다(결정 #4)" do
    # 경계: 101→3 · 10,000→330 · 33→1 · 1,000→33 · 100→3 · 1→0
    { 101 => 3, 10_000 => 330, 33 => 1, 1_000 => 33, 100 => 3, 1 => 0 }.each do |subtotal, expected|
      amounts = Invoice.compute_amounts([ subtotal ], tax_mode: :separate, withholding_enabled: true, withholding_rate_per_mille: 33)
      assert_equal expected, amounts[:withholding_amount],
                   "공급가액 #{subtotal}원의 원천징수 내림 불일치"
    end
  end

  test "금액 산식 — 별도·포함 × 원천징수 on/off 4조합(행 합계 110,000)" do
    separate_off = Invoice.compute_amounts([ 110_000 ], tax_mode: :separate, withholding_enabled: false, withholding_rate_per_mille: 33)
    assert_equal({ subtotal: 110_000, tax_amount: 11_000, total_amount: 121_000,
                   withholding_amount: 0, net_amount: 121_000 }, separate_off)

    separate_on = Invoice.compute_amounts([ 110_000 ], tax_mode: :separate, withholding_enabled: true, withholding_rate_per_mille: 33)
    assert_equal({ subtotal: 110_000, tax_amount: 11_000, total_amount: 121_000,
                   withholding_amount: 3_630, net_amount: 117_370 }, separate_on)

    included_off = Invoice.compute_amounts([ 110_000 ], tax_mode: :included, withholding_enabled: false, withholding_rate_per_mille: 33)
    assert_equal({ subtotal: 100_000, tax_amount: 10_000, total_amount: 110_000,
                   withholding_amount: 0, net_amount: 110_000 }, included_off)

    # 03 §2 러너 실측값 — 포함+원천 110,000 → 실수령 106,700
    included_on = Invoice.compute_amounts([ 110_000 ], tax_mode: :included, withholding_enabled: true, withholding_rate_per_mille: 33)
    assert_equal({ subtotal: 100_000, tax_amount: 10_000, total_amount: 110_000,
                   withholding_amount: 3_300, net_amount: 106_700 }, included_on)
  end

  test "금액 산식 — 0원 행은 전 컬럼 0원이다" do
    [ [ :separate, false ], [ :separate, true ], [ :included, false ], [ :included, true ] ].each do |tax_mode, withholding|
      amounts = Invoice.compute_amounts([ 0, 0 ], tax_mode: tax_mode, withholding_enabled: withholding,
                                                withholding_rate_per_mille: 33)
      assert_equal({ subtotal: 0, tax_amount: 0, total_amount: 0,
                     withholding_amount: 0, net_amount: 0 }, amounts)
    end
  end

  test "금액 산식 — 복수 행 합계와 50행 원천징수 내림이 정확하다" do
    # 3행 Σ130,456 → 부가세 (130456+5)/10 = 13,046
    amounts = Invoice.compute_amounts([ 43_456, 50_000, 37_000 ], tax_mode: :separate, withholding_enabled: false, withholding_rate_per_mille: 33)
    assert_equal 13_046, amounts[:tax_amount]
    assert_equal 143_502, amounts[:total_amount]

    # 50행 Σ1,275,000 → 원천 내림 42,075·실수령 = 총액 1,402,500 − 42,075 = 1,360,425
    rows = Array.new(50, 25_500)
    amounts = Invoice.compute_amounts(rows, tax_mode: :separate, withholding_enabled: true, withholding_rate_per_mille: 33)
    assert_equal 1_275_000, amounts[:subtotal]
    assert_equal 42_075, amounts[:withholding_amount]
    assert_equal 1_360_425, amounts[:net_amount]
  end

  test "금액 산식 — 상한 조합(수량 10,000×단가 1e9)에서도 64bit 정수로 정확하다" do
    max_row = [ InvoiceItem::MAX_QUANTITY * InvoiceItem::MAX_UNIT_PRICE ]

    separate = Invoice.compute_amounts(max_row, tax_mode: :separate, withholding_enabled: false, withholding_rate_per_mille: 33)
    assert_equal({ subtotal: 10_000_000_000_000, tax_amount: 1_000_000_000_000,
                   total_amount: 11_000_000_000_000, withholding_amount: 0,
                   net_amount: 11_000_000_000_000 }, separate)

    included_on = Invoice.compute_amounts(max_row, tax_mode: :included, withholding_enabled: true, withholding_rate_per_mille: 33)
    assert_equal({ subtotal: 9_090_909_090_909, tax_amount: 909_090_909_091,
                   total_amount: 10_000_000_000_000, withholding_amount: 299_999_999_999,
                   net_amount: 9_700_000_000_001 }, included_on)
  end

  # ── Q57 원천징수 세율(WithholdingRate — 22‰ 산식) ──

  test "금액 산식 — 22‰은 공급가액의 2.2%를 원 단위 내림한다(Q57)" do
    # 경계: 101→2 · 10,000→220 · 45→0 · 46→1 · 1,000→22 · 100→2 · 1→0
    { 101 => 2, 10_000 => 220, 45 => 0, 46 => 1, 1_000 => 22, 100 => 2, 1 => 0 }.each do |subtotal, expected|
      amounts = Invoice.compute_amounts([ subtotal ], tax_mode: :separate, withholding_enabled: true,
                                                withholding_rate_per_mille: 22)
      assert_equal expected, amounts[:withholding_amount],
                   "공급가액 #{subtotal}원의 원천징수(22‰) 내림 불일치"
    end
  end

  test "금액 산식 — 22‰ 별도·포함·상한·off 조합(Q57)" do
    separate_on = Invoice.compute_amounts([ 1_000_000 ], tax_mode: :separate, withholding_enabled: true,
                                                   withholding_rate_per_mille: 22)
    assert_equal({ subtotal: 1_000_000, tax_amount: 100_000, total_amount: 1_100_000,
                   withholding_amount: 22_000, net_amount: 1_078_000 }, separate_on)

    included_on = Invoice.compute_amounts([ 110_000 ], tax_mode: :included, withholding_enabled: true,
                                                  withholding_rate_per_mille: 22)
    assert_equal({ subtotal: 100_000, tax_amount: 10_000, total_amount: 110_000,
                   withholding_amount: 2_200, net_amount: 107_800 }, included_on)

    max_row = [ InvoiceItem::MAX_QUANTITY * InvoiceItem::MAX_UNIT_PRICE ]
    max_on = Invoice.compute_amounts(max_row, tax_mode: :included, withholding_enabled: true,
                                              withholding_rate_per_mille: 22)
    assert_equal 199_999_999_999, max_on[:withholding_amount]
    assert_equal 9_800_000_000_001, max_on[:net_amount]

    off = Invoice.compute_amounts([ 1_000_000 ], tax_mode: :separate, withholding_enabled: false,
                                          withholding_rate_per_mille: 22)
    assert_equal 0, off[:withholding_amount]
    assert_equal 1_100_000, off[:net_amount]
  end

  # ── 저장 스냅샷(before_validation :recalculate_amounts) — 컬럼 저장값 검증 ──

  test "저장 시 품목 행에서 금액 5컬럼이 재산정·스냅샷된다(포함+원천 조합)" do
    invoice = Invoice.create!(invoice_attributes(due_on: Date.current + 30,
                                                 tax_mode: :included,
                                                 withholding: true,
                                                 withholding_rate: 33,  # Q57 — 기본 세율은 만기일 연도 의존이라 33으로 핀 고정
                                                 rows: [ [ 1, 55_000 ], [ 1, 55_000 ] ]))
    invoice.reload
    assert_equal({ subtotal: 100_000, tax_amount: 10_000, total_amount: 110_000,
                   withholding_amount: 3_300, net_amount: 106_700 },
                 invoice.slice(:subtotal, :tax_amount, :total_amount,
                               :withholding_amount, :net_amount).symbolize_keys)
  end

  test "삭제 예정 행은 금액 재산정에서 제외되고 행이 제거된다" do
    invoice = Invoice.create!(invoice_attributes(due_on: Date.current + 30,
                                                 rows: [ [ 1, 100_000 ], [ 2, 25_000 ] ]))
    assert_equal 165_000, invoice.reload.total_amount

    removed_id = invoice.items.order(:id).second.id
    invoice.update!(items_attributes: { removed_id.to_s => { id: removed_id, _destroy: "1" } })
    invoice.reload
    assert_equal 1, invoice.items.count
    assert_equal 100_000, invoice.subtotal
    assert_equal 110_000, invoice.total_amount
  end

  test "모든 행이 0원이면 총액 0원으로 저장된다" do
    invoice = Invoice.create!(invoice_attributes(due_on: Date.current + 30, rows: [ [ 3, 0 ] ]))
    assert_equal 0, invoice.reload.total_amount
  end

  # ── INV-1 채번 ──

  test "발행 시 BD-YYYYMMDD-NNN 형식으로 채번하고 토큰·발행 시각을 발급한다(INV-1·SHARE-1)" do
    travel_to(Time.zone.parse("2026-10-12 09:00")) do
      invoice = create_and_issue!(due_on: Date.current + 30)
      assert_equal "BD-20261012-001", invoice.issue_number
      assert_match(/\ABD-\d{8}-\d{3,}\z/, invoice.issue_number)
      assert_equal 43, invoice.token.length                                   # ≈256bit
      assert_match(/\A[A-Za-z0-9_-]+\z/, invoice.token)                       # urlsafe
      assert invoice.issued?
      assert_equal Time.zone.parse("2026-10-12 09:00"), invoice.issued_at
      assert_equal Time.zone.local(2027, 1, 10).end_of_day.to_i, invoice.token_expires_at.to_i  # 만기+60일 end_of_day
    end
  end

  test "일별 순번은 같은 날 발행 건에 연속으로 매겨진다(INV-1)" do
    travel_to(Time.zone.parse("2026-10-12 09:00")) do
      first = create_and_issue!(due_on: Date.current + 30)
      second = create_and_issue!(due_on: Date.current + 45)
      assert_equal "BD-20261012-001", first.issue_number
      assert_equal "BD-20261012-002", second.issue_number
    end
  end

  test "채번 순번은 사용자와 무관하게 서비스 전역으로 공유된다(INV-1)" do
    travel_to(Time.zone.parse("2026-10-12 09:00")) do
      gamma_invoice = create_and_issue!(due_on: Date.current + 30)
      delta_invoice = create_and_issue!(due_on: Date.current + 30, user: users(:alpha),
                                        client: clients(:alpha_client_1))
      assert_equal "BD-20261012-001", gamma_invoice.issue_number
      assert_equal "BD-20261012-002", delta_invoice.issue_number
    end
  end

  test "채번 일자는 KST 기준 — 자정 경계에서 다음 일자로 채번된다(INV-1·TIME-1)" do
    travel_to(Time.zone.parse("2026-10-12 23:59:59")) do
      assert_equal "BD-20261012-001", create_and_issue!(due_on: Date.current + 30).issue_number
    end
    # KST 10-13 00:30 = UTC 10-12 15:30 — UTC 기준이면 BD-20261012-가 나오므로 KST 판정 근거가 된다
    travel_to(Time.zone.parse("2026-10-13 00:30:00")) do
      assert_equal "BD-20261013-001", create_and_issue!(due_on: Date.current + 30).issue_number
    end
  end

  # ── INV-3 만기일 — 미수정 프리필은 발행일+30으로 재계산(Phase 6 #2) ──

  test "10일 경과한 프리필 초안 발행 시 만기일은 발행일+30일로 재계산된다(INV-3)" do
    invoice = nil
    travel_to(Time.zone.parse("2026-10-02 10:00")) do
      invoice = Invoice.create!(invoice_attributes(due_on: Date.current + 30))  # 프리필 원값 11-01
    end
    travel_to(Time.zone.parse("2026-10-12 10:00")) do
      assert invoice.issue!, -> { invoice.errors.full_messages.join(", ") }
      invoice.reload
      assert_equal Date.new(2026, 11, 11), invoice.due_on                     # 발행일(10-12)+30
      assert_equal Time.zone.local(2027, 1, 10).end_of_day.to_i, invoice.token_expires_at.to_i
    end
  end

  test "명시적으로 수정한 만기일은 발행 시 존중된다(INV-3)" do
    invoice = nil
    travel_to(Time.zone.parse("2026-10-02 10:00")) do
      invoice = Invoice.create!(invoice_attributes(due_on: Date.current + 45))  # 11-16 ≠ 프리필 11-01
    end
    travel_to(Time.zone.parse("2026-10-12 10:00")) do
      assert invoice.issue!, -> { invoice.errors.full_messages.join(", ") }
      assert_equal Date.new(2026, 11, 16), invoice.reload.due_on
    end
  end

  test "당일 작성·당일 발행 초안의 만기일은 발행일+30일이다(INV-3)" do
    travel_to(Time.zone.parse("2026-10-12 09:00")) do
      invoice = create_and_issue!(due_on: Date.current + 30)
      assert_equal Date.current + 30, invoice.due_on
    end
  end

  # ── INV-4 파생 연체 판정·스코프 ──

  test "만기 당일은 연체가 아니고 익일부터 연체로 판정된다(INV-4 파생)" do
    travel_to(Time.zone.parse("2026-10-12 09:00")) do
      due_today = create_and_issue!(due_on: Date.current)
      due_yesterday = create_and_issue!(due_on: Date.current - 1)

      assert_not due_today.overdue?
      assert_equal 0, due_today.days_overdue
      assert due_yesterday.overdue?
      assert_equal 1, due_yesterday.days_overdue
    end
  end

  test "unsettled·overdue·due_within·voidable 스코프는 상태·만기일 기준으로 집계된다" do
    travel_to(Time.zone.parse("2026-10-12 09:00")) do
      invoices_scope = users(:delta).invoices
      # 미수 = 발행 계열 6건 — 초안 2·수금완료·무효 제외
      assert_equal 6, invoices_scope.unsettled.count
      # 연체(파생) = 발행 계열 && 만기일 < 오늘 — issued(10-01)·overdue enum(09-01)
      assert_equal [ invoices(:delta_issued).id, invoices(:delta_overdue).id ].sort,
                   invoices_scope.overdue.order(:id).ids
      # 7일 내 만기 — due_soon(10-15)만 해당, 연체 건(10-01 이전) 제외
      assert_equal [ invoices(:delta_due_soon).id ],
                   invoices_scope.due_within(Date.current..Date.current + 7).ids
      # 무효 가능 = 발행 계열 6건
      assert_equal 6, invoices_scope.voidable.count
    end
  end

  test "sorted_by_due는 만기일 오름차순(연체일 내림차순)으로 정렬된다(DASH-4)" do
    expected = %i[delta_overdue delta_voided delta_paid delta_issued delta_due_soon
                  delta_viewed delta_promised delta_partially_paid].map { |fixture| invoices(fixture).id }
    expected += [ invoices(:delta_draft).id, invoices(:delta_draft_two_rows).id ].sort  # 같은 만기일 — id순(병렬 PK는 YAML 순서 비보장)
    assert_equal expected, users(:delta).invoices.sorted_by_due.ids
  end

  # ── INV-5 발행본 본문 불변(모델 레벨 가드 — Phase 6 #5) ──

  test "발행본 update! 본문 변경은 RecordNotSaved로 차단된다(INV-5·기술 노트 5)" do
    invoice = invoices(:delta_issued)
    assert_raises(ActiveRecord::RecordNotSaved) do
      invoice.update!(bank_name: "국민은행")
    end
    assert_equal "신한은행", invoice.reload.bank_name
  end

  test "발행본 update 본문 변경은 false와 base 오류로 차단된다(INV-5)" do
    invoice = invoices(:delta_issued)
    assert_not invoice.update(due_on: Date.new(2026, 12, 1))
    assert_includes invoice.errors[:base], "발행된 청구서는 내용을 수정할 수 없습니다"
    assert_equal Date.new(2026, 10, 1), invoice.reload.due_on
  end

  test "발행본 품목 행 변경도 모델 가드로 차단된다(INV-5)" do
    invoice = invoices(:delta_issued)
    item_id = invoice.items.first.id
    assert_raises(ActiveRecord::RecordNotSaved) do
      invoice.update!(items_attributes: { item_id.to_s => { id: item_id, quantity: "99" } })
    end
    assert_equal 1, invoice.reload.items.first.quantity
  end

  test "발행본 무변경 저장은 통과하고 무효 전이도 허용된다(INV-5 가드 예외 경로)" do
    invoice = invoices(:delta_issued)
    assert_no_changes -> { invoice.reload.updated_at } do
      assert invoice.save!
    end
    assert invoice.void!
  end

  # ── INV-6 무효 전이 ──

  test "voidable 판정은 발행 계열만 true다 — enum 예약 상태 fixtures 직접 세팅 검증(INV-6)" do
    assert_not invoices(:delta_draft).voidable?
    assert invoices(:delta_issued).voidable?
    assert invoices(:delta_overdue).voidable?            # 연체 enum 예약값
    assert invoices(:delta_due_soon).voidable?
    assert invoices(:delta_viewed).voidable?
    assert invoices(:delta_promised).voidable?
    assert invoices(:delta_partially_paid).voidable?
    assert_not invoices(:delta_paid).voidable?           # 수금완료는 종결
    assert_not invoices(:delta_voided).voidable?
  end

  test "무효 처리는 voided로 전이하고 토큰을 즉시 폐기한다(INV-6)" do
    invoice = invoices(:delta_viewed)
    travel_to(Time.zone.parse("2026-10-12 09:00")) do
      assert invoice.void!
    end
    invoice.reload
    assert invoice.voided?
    assert_nil invoice.token
    assert_equal Time.zone.parse("2026-10-12 09:00"), invoice.voided_at
    assert_equal "BD-20260905-001", invoice.issue_number                  # 채번 보존(P4 발행 이력)
    assert_equal 55_000, invoice.total_amount                             # 금액 동결
  end

  test "무효 본·초안·수금완료 본의 무효 처리는 거부된다(INV-6)" do
    { delta_voided: invoices(:delta_voided),
      delta_draft: invoices(:delta_draft),
      delta_paid: invoices(:delta_paid) }.each_value do |invoice|
      assert_not invoice.void!
      assert_includes invoice.errors[:base], "발행된 청구서만 무효 처리할 수 있습니다"
    end
    assert invoices(:delta_voided).reload.voided?
    assert invoices(:delta_draft).reload.draft?
    assert invoices(:delta_paid).reload.paid?
  end

  test "재발행은 거부된다 — 발행본·무효본 모두(INV-4)" do
    issued = invoices(:delta_issued)
    assert_not issued.draft?
    assert_not issued.issue!
    assert issued.reload.issued?

    voided = invoices(:delta_viewed)
    assert voided.void!
    assert_not voided.reload.issue!
  end

  # ── PLAN-1 월 3건 발행 한도 ──

  test "Free는 월 3건까지 발행하고 4번째는 한도 문구로 거부된다(PLAN-1)" do
    travel_to(Time.zone.parse("2026-10-12 09:00")) do
      3.times { create_and_issue!(due_on: Date.current + 30) }
      fourth = Invoice.new(invoice_attributes(due_on: Date.current + 30))
      assert_not fourth.issue!
      assert_includes fourth.errors[:base],
                     "Free 플랜은 매월 3건까지 발행할 수 있습니다. Plus로 무제한 이용할 수 있습니다"
      assert_equal 3, users(:gamma).invoices.issued.count
    end
  end

  test "무효 처리된 발행도 당월 한도 카운트에 포함된다(PLAN-1 — 문서화된 해석)" do
    travel_to(Time.zone.parse("2026-10-12 09:00")) do
      invoices_this_month = 3.times.map { create_and_issue!(due_on: Date.current + 30) }
      invoices_this_month.first.void!

      fourth = Invoice.new(invoice_attributes(due_on: Date.current + 30))
      assert_not fourth.issue!
      assert_includes fourth.errors[:base],
                     "Free 플랜은 매월 3건까지 발행할 수 있습니다. Plus로 무제한 이용할 수 있습니다"
    end
  end

  test "다음 달에는 발행 한도가 초기화된다(PLAN-1·TIME-1)" do
    travel_to(Time.zone.parse("2026-10-12 09:00")) do
      3.times { create_and_issue!(due_on: Date.current + 30) }
    end
    travel_to(Time.zone.parse("2026-11-01 09:00")) do
      invoice = create_and_issue!(due_on: Date.current + 30)
      assert_equal "BD-20261101-001", invoice.issue_number
    end
  end

  test "초안은 월 건수와 무관하게 저장된다(PLAN-1 — 초안 무제한)" do
    travel_to(Time.zone.parse("2026-10-12 09:00")) do
      5.times do |index|
        invoice = Invoice.create!(invoice_attributes(due_on: Date.current + 30 + index))
        assert invoice.draft?
      end
      assert_equal 5, users(:gamma).invoices.draft.count
    end
  end

  # ── INV-1 품목 행 수 상한(Phase 6 #6) ──

  test "품목 행은 100개까지 저장할 수 있다(INV-1·Phase 6 #6)" do
    invoice = Invoice.new(invoice_attributes(due_on: Date.current + 30, rows: Array.new(100, [ 1, 1_000 ])))
    assert invoice.valid?
    assert invoice.save
    assert_equal 100, invoice.reload.items.count
  end

  test "품목 행 101개는 저장이 거부된다(INV-1·Phase 6 #6)" do
    invoice = Invoice.new(invoice_attributes(due_on: Date.current + 30, rows: Array.new(101, [ 1, 1_000 ])))
    assert_not invoice.valid?
    assert_includes invoice.errors[:base], "품목 행은 최대 100개까지 입력할 수 있습니다"
    assert_raises(ActiveRecord::RecordInvalid) { invoice.save! }
  end

  # ── F-REM — 연체 저장화(INV-4·OverdueMarkJob) ──

  test "mark_overdue!는 issued를 overdue로 저장 전환한다(INV-4·REM)" do
    invoice = invoices(:delta_issued)
    travel_to(Time.zone.parse("2026-10-12 09:00")) do
      assert invoice.mark_overdue!
    end
    assert invoice.reload.overdue?
  end

  test "mark_overdue!는 viewed·partially_paid도 overdue로 전환한다(INV-4)" do
    viewed = invoices(:delta_viewed)
    partially = invoices(:delta_partially_paid)
    travel_to(Time.zone.parse("2026-11-02 07:00")) do
      assert viewed.mark_overdue!
      assert partially.mark_overdue!
    end
    assert viewed.reload.overdue?
    assert partially.reload.overdue?
  end

  test "mark_overdue!는 promised를 제외한다(약속 트랙 유지 — PROMISE-3)" do
    invoice = invoices(:delta_promised)
    travel_to(Time.zone.parse("2026-11-02 07:00")) do
      assert_not invoice.mark_overdue!
    end
    assert invoice.reload.promised?
  end

  test "mark_overdue!는 미수 밖 상태(draft·paid·voided)를 전환하지 않는다(INV-4)" do
    travel_to(Time.zone.parse("2026-10-12 09:00")) do
      assert_not invoices(:delta_paid).mark_overdue!
      assert_not invoices(:delta_voided).mark_overdue!
      assert_not invoices(:delta_draft).mark_overdue!
    end
    assert invoices(:delta_paid).reload.paid?
    assert invoices(:delta_voided).reload.voided?
    assert invoices(:delta_draft).reload.draft?
  end

  test "mark_overdue!는 멱등이다 — overdue 재실행은 무변경 false(INV-4·잡 재실행 무해)" do
    invoice = invoices(:delta_issued)
    travel_to(Time.zone.parse("2026-10-12 09:00")) do
      assert invoice.mark_overdue!
      assert_not invoice.mark_overdue!
    end
    assert invoice.reload.overdue?
  end

  # ── F-REM — 시퀀스 종결·재개(REM-12·13) ──

  test "finish_sequence!는 종결 시각을 기록하고 멱등이다(REM-12)" do
    invoice = invoices(:delta_issued)
    travel_to(Time.zone.parse("2026-10-15 14:00")) do
      assert invoice.finish_sequence!
      assert_not invoice.finish_sequence!                    # 재호출 무변경
    end
    invoice.reload
    assert invoice.sequence_finished?
    assert_equal Time.zone.parse("2026-10-15 14:00"), invoice.sequence_finished_at
  end

  test "restart_sequence!는 종결 마킹을 해소하고 멱등이다(REM-12·13 수동 재개)" do
    invoice = invoices(:delta_issued)
    invoice.update_column(:sequence_finished_at, Time.zone.parse("2026-10-15 14:00"))

    travel_to(Time.zone.parse("2026-10-16 10:00")) do
      assert invoice.restart_sequence!
      assert_not invoice.restart_sequence!                   # 미종결 재호출 무변경
    end
    assert invoice.reload.sequence_finished_at.nil?
  end

  test "void!는 종결 시각을 함께 기록한다(INV-6·REM-12 이력 근거)" do
    invoice = invoices(:delta_viewed)
    travel_to(Time.zone.parse("2026-10-12 09:00")) do
      assert invoice.void!
    end
    assert_equal Time.zone.parse("2026-10-12 09:00"), invoice.reload.sequence_finished_at
  end

  # ── F-REM — 발송 스캔 스코프·접근자(REM-7·REM-12·VIEW-7) ──

  test "reminders_dispatchable은 미수·링크 유효·보류·수신거부·종결 없음을 모집합으로 한다(REM 스캔)" do
    travel_to(Time.zone.parse("2026-10-12 09:00")) do
      included_ids = Invoice.reminders_dispatchable.ids
      # 미수·링크 유효 fixtures 6건 — draft·paid·voided 제외
      assert_includes included_ids, invoices(:delta_issued).id
      assert_includes included_ids, invoices(:delta_overdue).id        # 10-31 만료 — 유효
      assert_includes included_ids, invoices(:delta_due_soon).id
      assert_includes included_ids, invoices(:delta_viewed).id
      assert_includes included_ids, invoices(:delta_promised).id
      assert_includes included_ids, invoices(:delta_partially_paid).id
      assert_not_includes included_ids, invoices(:delta_draft).id
      assert_not_includes included_ids, invoices(:delta_paid).id
      assert_not_includes included_ids, invoices(:delta_voided).id     # 토큰 폐기 — link_valid 제외
    end
  end

  test "reminders_dispatchable은 청구 보류·거래처 수신거부·거래처 보류·시퀀스 종결을 제외한다(REM-7·VIEW-7·REM-12)" do
    issued = invoices(:delta_issued)
    viewed = invoices(:delta_viewed)
    promised = invoices(:delta_promised)
    partially = invoices(:delta_partially_paid)
    issued.update_column(:reminders_suspended_at, Time.zone.parse("2026-10-12 09:00"))
    mark_refused(viewed.client, at: Time.zone.parse("2026-10-12 09:00"))
    promised.update_column(:sequence_finished_at, Time.zone.parse("2026-10-12 09:00"))
    partially.client.update_column(:reminders_suspended_at, Time.zone.parse("2026-10-12 09:00"))

    travel_to(Time.zone.parse("2026-10-12 10:00")) do
      included_ids = Invoice.reminders_dispatchable.ids
      assert_not_includes included_ids, issued.id
      assert_not_includes included_ids, viewed.id
      assert_not_includes included_ids, promised.id
      assert_not_includes included_ids, partially.id
    end
  end

  test "reminders_dispatchable은 만료 링크를 제외한다(SHARE-2·REM 스캔)" do
    invoice = invoices(:delta_overdue)                       # token_expires_at 2026-10-31
    travel_to(Time.zone.parse("2026-11-01 09:00")) do
      assert_not_includes Invoice.reminders_dispatchable.ids, invoice.id
    end
    travel_to(Time.zone.parse("2026-10-31 23:00")) do
      assert_includes Invoice.reminders_dispatchable.ids, invoice.id
    end
  end

  test "보류·종결·거래처 상태 접근자는 마킹 유무로 판정한다(REM-7·REM-12)" do
    invoice = invoices(:delta_issued)
    travel_to(Time.zone.parse("2026-10-12 09:00")) do
      assert_not invoice.reminders_suspended?
      assert_not invoice.sequence_finished?
      assert invoice.reminders_active?

      invoice.update_column(:reminders_suspended_at, Time.current)
      assert invoice.reload.reminders_suspended?
      assert_not invoice.reload.reminders_active?

      invoice.update_column(:reminders_suspended_at, nil)
      invoice.update_column(:sequence_finished_at, Time.current)
      assert invoice.reload.sequence_finished?
      assert_not invoice.reload.reminders_active?
    end
  end

  test "reminder_cap_reached?는 상한 집계 4통에서 거짓·5통에서 참이다(PLAN-3·Q28 — 경계 4/5)" do
    invoice = invoices(:delta_issued)
    assert_not invoice.reminder_cap_reached?                      # 집계 0 — 미도달

    4.times do |i|
      MessageLog.create!(invoice: invoice, user: users(:delta),
                         template_key: "confirm_d1", status: :sent)
    end
    assert_not invoice.reload.reminder_cap_reached?               # 4통 — 상한 직전

    # 집계 밖 행(U1 향·skipped)은 경계에 영향을 주지 않는다(PLAN-3 집계 정의)
    MessageLog.create!(invoice: invoice, user: users(:delta),
                       template_key: "noti_prenotice", recipient_role: :user, status: :sent)
    MessageLog.create!(invoice: invoice, user: users(:delta),
                       template_key: "final_d14", status: :skipped, error_code: "CAP_REACHED")
    assert_not invoice.reload.reminder_cap_reached?

    MessageLog.create!(invoice: invoice, user: users(:delta),
                       template_key: "requeue_d7", status: :sent, origin: :manual)
    assert invoice.reload.reminder_cap_reached?                   # 5통 — 도달
  end

  # 마감 리뷰 W-3(2026-11-26) — 수동 상한(채무자 향 sent 전체 5통·템플릿 무관 — Q11)은
  # 자동 상한(reminder_cap_reached?·Q28)과 집계가 다르다. 자동 1회성(partial_paid 등·Q10
  # 집계 밖)만으로 도달한 청구는 이 판정에만 걸린다 — SendService 가드와 상세 화면의
  # 「지금 1통 보내기」 숨김이 함께 위임하는 단일 출처다.
  test "manual_reminder_cap_reached?는 채무자 향 sent 전체 5통에서 참이고 자동 상한 집계와 무관하다(PLAN-3·Q11·W-3)" do
    invoice = invoices(:delta_issued)
    assert_not invoice.manual_reminder_cap_reached?               # 집계 0 — 미도달

    4.times do
      MessageLog.create!(invoice: invoice, user: users(:delta),
                         template_key: "partial_paid", recipient_role: :debtor, status: :sent)
    end
    assert_not invoice.reload.manual_reminder_cap_reached?        # 4통 — 상한 직전
    assert_not invoice.reload.reminder_cap_reached?               # 1회성은 자동 집계 밖(Q10)

    # U1 향·skipped 행은 수동 집계에도 무영향이다(채무자 향 sent만)
    MessageLog.create!(invoice: invoice, user: users(:delta),
                       template_key: "noti_prenotice", recipient_role: :user, status: :sent)
    MessageLog.create!(invoice: invoice, user: users(:delta),
                       template_key: "confirm_d1", recipient_role: :debtor,
                       status: :skipped, error_code: "CAP_REACHED")
    assert_not invoice.reload.manual_reminder_cap_reached?

    MessageLog.create!(invoice: invoice, user: users(:delta),
                       template_key: "partial_paid", recipient_role: :debtor, status: :sent)
    assert invoice.reload.manual_reminder_cap_reached?            # 5통 — 수동 상한 도달
    assert_not invoice.reload.reminder_cap_reached?               # 자동 상한 집계는 여전히 0
  end

  # ── Q57 — 기본 세율(만기일 연도)·명시 선택·검증·라벨·발행 경로·불변·만기 재계산 연동 ──

  test "기본 세율은 만기일이 속한 해로 정해진다(Q57 — 2026·2027 경계)" do
    travel_to(Time.zone.parse("2026-12-15 10:00")) do
      legacy = Invoice.create!(invoice_attributes(due_on: Date.new(2026, 12, 20), withholding: true,
                                                  rows: [ [ 1, 1_000_000 ] ]))
      assert_equal 33, legacy.reload.withholding_rate_per_mille
      assert_equal 33_000, legacy.withholding_amount
      assert_equal 1_067_000, legacy.net_amount

      reduced = Invoice.create!(invoice_attributes(due_on: Date.new(2027, 1, 5), withholding: true,
                                                   rows: [ [ 1, 1_000_000 ] ]))
      assert_equal 22, reduced.reload.withholding_rate_per_mille
      assert_equal 22_000, reduced.withholding_amount
      assert_equal 1_078_000, reduced.net_amount

      off = Invoice.create!(invoice_attributes(due_on: Date.new(2027, 1, 5), withholding: false,
                                               rows: [ [ 1, 1_000_000 ] ]))
      assert_equal 22, off.reload.withholding_rate_per_mille   # 원천징수 off여도 세율은 저장된다
      assert_equal 0, off.withholding_amount
    end
  end

  test "명시 선택 세율은 만기일 기본값보다 우선한다(Q57)" do
    travel_to(Time.zone.parse("2026-12-15 10:00")) do
      legacy_chosen = Invoice.create!(invoice_attributes(due_on: Date.new(2027, 1, 5), withholding: true,
                                                         withholding_rate: 33, rows: [ [ 1, 1_000_000 ] ]))
      assert_equal 33, legacy_chosen.reload.withholding_rate_per_mille
      assert_equal 33_000, legacy_chosen.withholding_amount
      assert_equal 1_067_000, legacy_chosen.net_amount

      reduced_chosen = Invoice.create!(invoice_attributes(due_on: Date.new(2026, 12, 20), withholding: true,
                                                          withholding_rate: 22, rows: [ [ 1, 1_000_000 ] ]))
      assert_equal 22, reduced_chosen.reload.withholding_rate_per_mille
      assert_equal 22_000, reduced_chosen.withholding_amount
      assert_equal 1_078_000, reduced_chosen.net_amount
    end
  end

  test "세율 검증 — 999·\"abc\"는 거부되고 빈 문자열은 만기일 기본값이다(Q57)" do
    over = Invoice.new(invoice_attributes(due_on: Date.new(2026, 12, 20)))
    over.withholding_rate_per_mille = 999
    assert_not over.valid?
    assert over.errors[:withholding_rate_per_mille].present?

    blank = Invoice.new(invoice_attributes(due_on: Date.new(2026, 12, 20)))
    blank.withholding_rate_per_mille = ""
    assert blank.valid?
    assert_equal 33, blank.withholding_rate_per_mille

    garbage = Invoice.new(invoice_attributes(due_on: Date.new(2026, 12, 20)))
    garbage.withholding_rate_per_mille = "abc"
    assert_not garbage.valid?
  end

  test "세율 라벨 — 저장 세율 표기와 미저장 만기일 폴백(Q57)" do
    travel_to(Time.zone.parse("2026-12-15 10:00")) do
      saved = Invoice.create!(invoice_attributes(due_on: Date.new(2027, 1, 5), withholding: true,
                                                 withholding_rate: 22))
      assert_equal "2.2%", saved.reload.withholding_rate_label

      legacy_saved = Invoice.create!(invoice_attributes(due_on: Date.new(2026, 12, 20)))
      assert_equal "3.3%", legacy_saved.reload.withholding_rate_label
    end

    fallback = Invoice.new(due_on: Date.new(2027, 1, 5))
    assert_equal "2.2%", fallback.withholding_rate_label
  end

  test "Invoice.new → issue! 직접 발행 경로도 만기일 기준 기본 세율을 적용한다(Q57·반복 청구와 같은 경로)" do
    travel_to(Time.zone.parse("2026-12-16 10:00")) do
      invoice = Invoice.new(invoice_attributes(due_on: Date.new(2027, 1, 15), withholding: true,
                                               rows: [ [ 1, 1_000_000 ] ]))
      assert invoice.issue!, -> { invoice.errors.full_messages.join(", ") }
      invoice.reload
      assert_equal 22, invoice.withholding_rate_per_mille
      assert_equal 22_000, invoice.withholding_amount
      assert_equal 1_078_000, invoice.net_amount
      assert_equal Date.new(2027, 1, 15), invoice.due_on
    end
  end

  test "발행 후 세율은 불변이고 초안은 세율 변경 시 금액이 재계산된다(Q57·INV-5)" do
    travel_to(Time.zone.parse("2026-12-15 10:00")) do
      issued = create_and_issue!(due_on: Date.new(2027, 1, 5), withholding: true,
                                 withholding_rate: 33, rows: [ [ 1, 1_000_000 ] ])
      assert_equal 33, issued.withholding_rate_per_mille
      assert_raises(ActiveRecord::RecordNotSaved) do
        issued.update!(withholding_rate_per_mille: 22)
      end
      assert_equal 33, issued.reload.withholding_rate_per_mille

      draft = Invoice.create!(invoice_attributes(due_on: Date.new(2027, 1, 5), withholding: true,
                                                 withholding_rate: 33, rows: [ [ 1, 1_000_000 ] ]))
      assert_equal 33, draft.withholding_rate_per_mille
      assert_equal 33_000, draft.withholding_amount
      draft.update!(withholding_rate_per_mille: 22)
      assert_equal 22, draft.reload.withholding_rate_per_mille
      assert_equal 22_000, draft.withholding_amount

      kept = Invoice.create!(invoice_attributes(due_on: Date.new(2027, 1, 5), withholding: true,
                                                withholding_rate: 33, rows: [ [ 1, 1_000_000 ] ]))
      kept.update!(bank_name: "신한은행")
      assert_equal 33, kept.reload.withholding_rate_per_mille   # 재저장해도 기본값이 덮어쓰지 않는다
      assert_equal 33_000, kept.withholding_amount
    end
  end

  test "프리필 만기일이 발행일+30으로 재계산되면 세율도 새 만기일 기준으로 다시 정해진다(Q57-a)" do
    invoice = nil
    travel_to(Time.zone.parse("2026-11-20 10:00")) do
      invoice = Invoice.create!(invoice_attributes(due_on: Date.current + 30, withholding: true,
                                                   rows: [ [ 1, 1_000_000 ] ]))  # 프리필 2026-12-20·기본 33
    end
    travel_to(Time.zone.parse("2027-01-05 10:00")) do
      assert invoice.issue!, -> { invoice.errors.full_messages.join(", ") }
      invoice.reload
      assert_equal Date.new(2027, 2, 4), invoice.due_on
      assert_equal 22, invoice.withholding_rate_per_mille
      assert_equal 22_000, invoice.withholding_amount
      assert_equal 1_078_000, invoice.net_amount
    end
  end

  test "프리필 재계산 때 회원이 고른 33은 유지된다(Q57-b)" do
    invoice = nil
    travel_to(Time.zone.parse("2026-12-15 10:00")) do
      invoice = Invoice.create!(invoice_attributes(due_on: Date.current + 30, withholding: true,
                                                   withholding_rate: 33, rows: [ [ 1, 1_000_000 ] ]))  # 프리필 2027-01-14
    end
    travel_to(Time.zone.parse("2026-12-20 10:00")) do
      assert invoice.issue!, -> { invoice.errors.full_messages.join(", ") }
      invoice.reload
      assert_equal Date.new(2027, 1, 19), invoice.due_on
      assert_equal 33, invoice.withholding_rate_per_mille
      assert_equal 33_000, invoice.withholding_amount
      assert_equal 1_067_000, invoice.net_amount
    end
  end

  test "프리필 재계산 때 기본값 세율은 새 만기일 기준으로 다시 정해진다(Q57-c)" do
    invoice = nil
    travel_to(Time.zone.parse("2026-12-15 10:00")) do
      invoice = Invoice.create!(invoice_attributes(due_on: Date.current + 30, withholding: true,
                                                   rows: [ [ 1, 1_000_000 ] ]))  # 프리필 2027-01-14·기본 22
    end
    travel_to(Time.zone.parse("2026-12-20 10:00")) do
      assert invoice.issue!, -> { invoice.errors.full_messages.join(", ") }
      invoice.reload
      assert_equal Date.new(2027, 1, 19), invoice.due_on
      assert_equal 22, invoice.withholding_rate_per_mille
      assert_equal 22_000, invoice.withholding_amount
    end
  end

  test "수동 만기일은 프리필 재계산 대상이 아니고 세율도 생성 때 값이 유지된다(Q57-d)" do
    invoice = nil
    travel_to(Time.zone.parse("2026-12-15 10:00")) do
      invoice = Invoice.create!(invoice_attributes(due_on: Date.new(2026, 12, 28), withholding: true,
                                                   rows: [ [ 1, 1_000_000 ] ]))  # 기본 33
    end
    travel_to(Time.zone.parse("2026-12-20 10:00")) do
      assert invoice.issue!, -> { invoice.errors.full_messages.join(", ") }
      invoice.reload
      assert_equal Date.new(2026, 12, 28), invoice.due_on
      assert_equal 33, invoice.withholding_rate_per_mille
      assert_equal 33_000, invoice.withholding_amount
    end
  end

  private

  # 발행 가능한 최소 속성 — user·client·만기일·품목 행(수량·단가). due_on은 명시값(프리필 재계산과 구분).
  # withholding_rate는 nil이 아닐 때만 withholding_rate_per_mille로 전달한다(미지정 = 만기일 기준 기본값).
  def invoice_attributes(due_on:, rows: [ [ 1, 100_000 ] ], tax_mode: :separate,
                         withholding: false, withholding_rate: nil,
                         user: users(:gamma), client: clients(:gamma_main))
    attrs = {
      user: user, client: client, due_on: due_on, tax_mode: tax_mode,
      withholding_enabled: withholding,
      issuer_display_name: user.display_name.presence || "테스트발행자",
      bank_name: "국민은행", account_number: "123-45-678901", account_holder: "테스트예금주",
      items_attributes: rows.each_with_index.to_h do |(quantity, unit_price), index|
        [ index.to_s, { description: "품목#{index + 1}", quantity: quantity.to_s, unit_price: unit_price.to_s } ]
      end
    }
    attrs[:withholding_rate_per_mille] = withholding_rate unless withholding_rate.nil?
    attrs
  end

  def create_and_issue!(**options)
    invoice = Invoice.create!(invoice_attributes(**options))
    assert invoice.issue!, -> { invoice.errors.full_messages.join(", ") }
    invoice.reload
  end

  # ── T0 라벨 단일 출처(INV-4) — 뱃지(App::InvoicesHelper)·CSV 내보내기(SEC-4)가 함께 쓴다 ──

  test "STATUS_LABELS 8종·status_label 미지 키 원문 폴백 (T0·INV-4)" do
    assert_equal 8, Invoice::STATUS_LABELS.size
    assert_equal "초안", Invoice.status_label(:draft)
    assert_equal "대기 중", Invoice.status_label("issued")
    assert_equal "열람", Invoice.status_label(:viewed)
    assert_equal "연체", Invoice.status_label(:overdue)
    assert_equal "약속 대기", Invoice.status_label(:promised)
    assert_equal "부분입금", Invoice.status_label(:partially_paid)
    assert_equal "수금 완료", Invoice.status_label(:paid)
    assert_equal "무효", Invoice.status_label(:voided)
    assert_equal "unknown_status", Invoice.status_label("unknown_status"), "미지 키는 원문 폴백이다"
  end

  # ── TAX-1 ⑪(Q55) — 거래처 정보 미입력 판정 ──

  test "TAX-1 ⑪: tax_invoice_client_info_incomplete? 진위표 — 사업자번호 있고 대표자명·주소 중 하나라도 비면 true다" do
    invoice = invoices(:delta_paid)   # 거래처 delta_main

    # 사업자번호 없음(대표자명·주소도 없음) — '비대상' 안내 영역이라 false
    invoice.client.update!(business_number: nil, ceo_name: nil, corp_addr: nil)
    assert_not invoice.tax_invoice_client_info_incomplete?

    # 전부 있음 — false
    invoice.client.update!(business_number: "888-88-88888", ceo_name: "델대표",
                           corp_addr: "서울시 중구 세종대로 110")
    assert_not invoice.tax_invoice_client_info_incomplete?

    # 대표자명만 비움 — true
    invoice.client.update!(ceo_name: nil)
    assert invoice.tax_invoice_client_info_incomplete?

    # 주소만 비움 — true
    invoice.client.update!(ceo_name: "델대표", corp_addr: nil)
    assert invoice.tax_invoice_client_info_incomplete?

    # 둘 다 비움 — true
    invoice.client.update!(ceo_name: nil, corp_addr: nil)
    assert invoice.tax_invoice_client_info_incomplete?
  end
end
