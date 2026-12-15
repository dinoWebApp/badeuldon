# 01_plan.md — 세금계산서(TAX-1) 수정 2건: 기존 바로빌 가입자 계정 추가 + 예치금 부족 결제 전 차단 (2026-12-15)

- 요청: `2026-12-15` 사용자 선택 — ① `-24005` 수정 `진행` ② 예치금 가드 `함께 진행`
- 규모·실행: **Full(직렬) · 절약(lite) 프로필** — Developer-lite(구현만) → Reviewer-lite(필수) → Tester-lite(테스트 작성 전담) → `bin/ci`+시스템 테스트
- 배경(운영 실측 `2026-12-15` 10:05): 바로빌 과금은 파트너 결제 방식 — 파트너 예치금(`GetBalanceCostAmountOfInterOPEx`) 11,000원·회원사 지갑 0원·단가 세금계산서(코드 1) 110원 + 휴폐업조회(건, 코드 51) 11원 = **건당 121원 ≈ 90건**. 운영 발행 이력 0건. 과금 전환 때문에 바꿀 코드는 없다(모든 호출이 이미 CERTKEY+회원사 사업자번호).

## ① 기존 바로빌 가입 사업자번호 → 계정 추가(Q52)

- 결함: `TaxInvoices::RegisterCorpService#register_with_barobill`가 `RegistCorp` `-32000`(이미 가입)을 성공으로 흡수 → 받을돈 아이디(`bd…011`)는 그 회원사에 실제로 없음 → `GetBaroBillURL`이 `-24005`(사업자번호와 아이디가 맞지 않음). 운영 user 11(벨로루프 5391403399)이 `2026-12-14` 15:53에 겪음.
- 스펙(공통 API 문서·RELEASE WSDL 실측): `AddUserToCorp(CERTKEY, CorpNum, MemberName, JuminNum"", ID 6~20자, PWD 6~20자, Grade"", TEL, HP"", Email)` → `1` 성공. 오류코드 — `-32015` 해당 아이디는 이미 사용중 · `-10001` 해당 인증키와 연결된 연계사가 아닙니다(파트너 미연결 회원사 — 연결은 개발자센터 콘솔 「회원사 추가」로만 가능).
- 수정 위치: `app/services/baro_bill/client_service.rb`(메서드 `add_user_to_corp`·상수 `ID_IN_USE_CODE`·`NOT_LINKED_MEMBER_CODE` 추가), `app/services/tax_invoices/register_corp_service.rb`(`call` 시작에 영속 아이디·사업자번호 백업 → `-32000` 분기를 `link_existing_member`로 교체), 관리자 메일(②의 공용 액션).
- 분기: `AddUserToCorp` 1 → 통과(정상 가입과 같은 문구로 저장) · `-32015`(아이디 사용중)이면 **그 아이디가 해당 사업자번호에 등록돼 있는지 `GetBaroBillURL`(`certificate_register_url`)로 확인**해 성공하면 통과(재저장·외부 등록 뒤 로컬 저장 실패의 재시도 모두 — 리뷰 지적 반영, 영속값 비교 방식은 뒤로 미룸) · `-10001` 또는 `-32015`인데 확인 실패 → `errors.add(:base, "이미 바로빌에 가입된 사업자번호입니다. 고객지원(문의)으로 연락해 주시면 발행 설정을 연결해 드립니다.")` + 소유자 관리자 메일(회원 id·사업자번호 뒤 4자리·오류코드) · 그 외 → "바로빌 회원사 연결에 실패했습니다(오류코드 X). 잠시 후 다시 시도해 주세요."
- 검증 한계: 5391403399에 대한 실제 `AddUserToCorp` 성공은 **배포 뒤 사용자가 발행 설정을 다시 저장할 때**만 확인된다(운영 실호출은 그 정상 경로로만 — runner로 미리 호출하지 않는다).

## ② 예치금 부족 → 결제 전 차단 + 소유자 관리자 메일(Q53)

- 단일 출처 문구: `TaxInvoice::DEPOSIT_SHORTAGE_NOTICE = "지금은 전자세금계산서 발행을 진행할 수 없습니다. 잠시 후 다시 시도해 주세요."` (`app/models/tax_invoice.rb`)
- 신규 `app/services/tax_invoices/deposit_guard.rb` — `TaxInvoices::DepositGuard.new(user:, client: nil, cache: Rails.cache)`
  - `blocked?`: 캐시(`tax_invoices:deposit_state`, TTL 60초)가 없으면 `check!` — 필요액 = `unit_cost(corp_num, 1) + unit_cost(corp_num, 51)`, 잔액 = `partner_balance` → `잔액 < 필요액`이면 차단(`:shortage`), `잔액 < 필요액 × 10`이면 저잔액(`:low_balance`, 차단 아님), API 실패(`BaroBill::ClientService::ApiError`)는 **차단(`:error`)** — 돈을 받은 뒤 실패하는 쪽보다 닫는 방향. 클라이언트는 호출 시점에 `BaroBill::ClientService.new`(늦은 생성 — `with_baro_bill_client` 스텁이 가로챈다).
  - `cached_blocked?`: 캐시만 읽는다(외부 호출 없음 — 청구 상세 패널 표시용).
  - 알림: 종류별 24시간 1회(`tax_invoices:deposit_alert:<kind>`) — `Admin.owners` 각각 `AdminMailer.operations_alert(admin, subject:, lines:).deliver_later`. 종류 `shortage`·`error`·`low_balance`(제목 예 — `[받을돈 관리자] 바로빌 예치금 부족`, 본문에 잔액·필요액·확인 시각 또는 오류코드).
- `BaroBill::ClientService` 메서드: `partner_balance` → `GetBalanceCostAmountOfInterOPEx(CERTKEY)`, `unit_cost(corp_num:, charge_code:)` → `GetChargeUnitCostEx(CERTKEY, CorpNum, ChargeCode)` — 둘 다 double을 **문자열**(`"11000"`·`"110"`)로 돌려주므로 `.to_f`, 음수는 `ApiError`(공통 `call_common_number`).
- 차단 지점(TAX-3·Q50 자기 발행과 같은 구조, 판정 순서는 `self_issued` 다음·`ready` 이전):
  1. `App::InvoicesController#set_tax_invoice_context` — `elsif TaxInvoices::DepositGuard.new(user: Current.user).cached_blocked?` → `:deposit_shortage`
  2. `app/views/app/invoices/_tax_invoice_panel.html.erb` — `:deposit_shortage` 카드(`TaxInvoice::DEPOSIT_SHORTAGE_NOTICE`, 발행 버튼 없음) + 머리 주석 갱신
  3. `App::TaxInvoicesController#issue_guard_message` — `return TaxInvoice::DEPOSIT_SHORTAGE_NOTICE if …blocked?`("이미 발행 요청" 판정 앞), `create`의 `rescue`에 `TaxInvoices::DepositGuard::Shortage` 추가
  4. `TaxInvoices::CreateOrderService.call` — `raise DepositGuard::Shortage, TaxInvoice::DEPOSIT_SHORTAGE_NOTICE if …blocked?`(**결제 전 차단 핵심 지점**, `SelfRecipient` 다음)
  5. `TaxInvoiceGate#tax_invoice_payment_block_notice` — pending 주문 결제 화면도 같은 문구로 결제 위젯 대신 안내(`invoice.user`)
- `IssueService#verify_guards!`에는 넣지 않는다(결제 완료 뒤 경로 — 실패는 Q50의 `failed` 표시를 따른다).
- 메일: `AdminMailer.operations_alert(admin, subject:, lines:)` + `app/views/admin_mailer/operations_alert.html.erb`·`.text.erb`(기존 3종과 같은 형식·제목 접두 `[받을돈 관리자]`).

## 문서 현행화(Phase 2)

- `PRD.md` — 253행 TAX-1에 ⑧(기존 가입 회원사 계정 추가)·⑨(예치금 부족 결제 전 차단) 문언, 결정 기록 `Q52`·`Q53` 신설(514행 뒤), 버전 `v0.59`(5행). 해당 절: §6.15(251~256행)·§10(458행~).
- `AGENTS.md` — LEGAL/REF/TAX 행에 Q52·Q53 요약(89줄 유지).

## PRD 참조 범위(서브에이전트 브리핑용)

- `PRD.md` 253행(TAX-1 — ⑦ 자기 발행 차단의 결제 전 차단 구조 4지점)·255행(TAX-3)·256행(TAX-4)·513행(Q50).

## 검증

- Developer: `bin/rubocop`, `bin/rails zeitwerk:check` + 관련 단위 테스트(`test/services/baro_bill test/services/tax_invoices test/controllers/app/tax_invoice*_test.rb`) — 깨지는 기존 테스트는 **테스트 파일을 고치지 말고** 목록·원인만 보고(테스트는 Tester 전담)
- Tester: `FakeBaroBillClient`에 `partner_balance`(기본 11_000)·`unit_cost`(charge_code 1→110, 51→11) 추가, 발행 미리보기·주문 생성·pending 주문 화면 경로 테스트를 `with_baro_bill_client`로 전부 감싸기(**바로빌 실호출 금지** — 가드가 새로 바로빌을 호출한다), 신규 시나리오(차단 4지점·저잔액·API 오류 fail-closed·알림 24시간 1회·-32000 분기 4종) — 메일은 `assert_emails`·외부 메일 스텁
- Phase 8: `bin/ci` + `bin/rails test:system`

## 리스크·주의

- 가드는 **파트너 예치금** 기준이다 — 바로빌 과금이 회원사 결제 방식으로 돌아가면 전부 막힌다(의도 — 다른 사용자의 발행이 어차피 실패하는 구조).
- 바로빌 점검·오류 동안엔 발행 결제가 60초 단위로 막힌다(fail-closed) — 사용자 문구는 원인을 드러내지 않는 일시 중단 안내.
- 커밋 전 워크트리에 문서 미커밋 변경 3개(`AGENTS.md`·`docs/OPERATIONS_LOG.md`·`LAUNCH_TEST_CHECKLIST.md`)가 이미 있다 — 코드와 문서 커밋을 나눠 처리한다.
- 미커밋 소스 변경 없음(`git status` 확인). 배포 시각은 발송 시간대(평일 09:00~09:35·14:00~14:15·06:05~06:35)를 피한다.
