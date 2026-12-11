# 01_plan — 전자세금계산서: 자기 발행 결제 전 차단 · 결제 뒤 발행 실패 표시 (2026-12-11)

- 접수: 2026-12-11 사용자 승인("네, 진행해주세요") — 런칭 테스트 체크리스트 §8-8(코드 대조로 찾은 결함)
- 직전 `_workspace` 루트 산출물(12-07 결정 필요 17건 배치)은 HEAD와 동일해 git 이력에 보존돼 있다.
- 규모: **Full**(소스 9파일 — 3파일 기준) · **단일 태스크 직렬**(두 수정이 패널 뷰를 공유해 병렬 불가) · lite 프로필
- Rule: **TAX-1**(PRD 253행)·**TAX-2**(254행) + 신규 결정 기록 **Q50**(§10 — Q49 다음 행)

## 결함(현재)

1. 거래처 사업자번호가 회원 사업자번호와 같아도 결제 전에 막는 곳이 없다 → 300원 결제 후 발행 실패.
2. 결제 뒤 발행이 실패해도 "발행 처리 중"에 멈춘다.
   - 바로빌이 발행 요청을 즉시 거절(음수 코드) → `tax_invoices.status`가 `pending`으로 남고 폴링 잡도 올라가지 않는다(`Orders::FulfillTaxInvoiceService#issue_after_payment`가 예외를 로그만 남기고 흡수).
   - 발행 직전 차단(거래처 폐업)·휴폐업 조회 오류 → 기록이 생기지 않아 청구 상세가 `paid_pending`("발행 처리 확인")에 머문다.
   - 화면은 실패 상태에서 승인번호란이 "승인 대기 중"이고 안내 문구가 없다.

## 설계

### ① 자기 발행(같은 사업자번호) 결제 전 차단 — TAX-3의 4지점 구조와 동일

- 단일 출처: `TaxInvoice::SELF_ISSUED_NOTICE` / `Invoice#tax_invoice_self_issued?`(`client.corp_num`이 있고 `user.corp_num`과 같다 — 둘 다 하이픈 제거 숫자)
- 문구: "거래처 사업자번호가 회원님의 사업자번호와 같아 전자세금계산서를 발행할 수 없습니다. 거래처 정보를 확인해 주세요."
- 차단 지점(판정 우선순위 — 거래처 사업자번호 없음 바로 뒤):
  1. 청구 상세 패널: `App::InvoicesController#set_tax_invoice_context` → `:self_issued` → "전자세금계산서 발행 비대상" 안내 + 「거래처 정보 수정」(발행 링크 없음)
  2. 발행 화면 진입(new·create): `App::TaxInvoicesController#issue_guard_message` → 청구 상세로 되돌림
  3. 주문 생성(결제 전): `TaxInvoices::CreateOrderService` → `SelfRecipient` 예외(컨트롤러가 같은 문구로 흡수)
  4. 발행 서비스 최종 방어: `TaxInvoices::IssueService#verify_guards!`
  - pending 주문 상세(결제 화면): `TaxInvoiceGate#tax_invoice_payment_block_notice(invoice:)`가 같은 문구를 돌려주면 결제 위젯 대신 안내

### ② 결제 뒤 발행 실패를 "발행 실패"로 확정 — TAX-2

- `IssueService#call` 순서: 가드 → **기록 생성(pending)** → 휴폐업 조회 → 발행 요청. 기록 생성 뒤 구간을 감싼다.
  - 바로빌 음수 코드(명시 거절) → `failed`
  - `GuardFailed`(거래처 폐업) → `failed`
  - 휴폐업 조회 오류(음수 코드) → `failed`
  - `ApiError.code == "SOAP"`(전송 실패 — 발행됐는지 알 수 없음) → 레코드는 `pending` 유지, `PollStateJob` 인큐(수신됐으면 상태 폴링으로 issued/failed 확정, 미수신이면 재시도 소진 뒤 failed)
  - 모든 경우 예외는 그대로 올려 기존 로그(`[TAX-1] 발행 실패`)를 유지
  - 가드 위반(기록 생성 전)은 기존대로 기록 없음(로그 추적)
- 화면: 청구 상세 패널·주문 상세에 failed 안내 "발행에 실패했습니다. 재발행이 필요한 경우 고객지원(문의)으로 연락해 주세요." 승인번호란은 issued는 키·pending은 "승인 대기 중"·그 외 "-"(모델 헬퍼 `nts_send_key_display`)

## 변경 파일

| # | 파일 | 변경 |
|:--|:--|:--|
| 1 | `app/models/tax_invoice.rb` | `SELF_ISSUED_NOTICE`·`nts_send_key_display` |
| 2 | `app/models/invoice.rb` | `tax_invoice_self_issued?` |
| 3 | `app/controllers/app/invoices_controller.rb` | `set_tax_invoice_context` `:self_issued` 분기 |
| 4 | `app/controllers/app/tax_invoices_controller.rb` | 진입 가드 문구·`SelfRecipient` 흡수·pending 상세 차단 안내 |
| 5 | `app/controllers/concerns/tax_invoice_gate.rb` | `tax_invoice_payment_block_notice(invoice:)` |
| 6 | `app/services/tax_invoices/create_order_service.rb` | `SelfRecipient` |
| 7 | `app/services/tax_invoices/issue_service.rb` | 자기 발행 가드·실패 확정 |
| 8 | `app/views/app/invoices/_tax_invoice_panel.html.erb` | `:self_issued` 분기·failed 안내·승인번호 표기 |
| 9 | `app/views/app/tax_invoices/show.html.erb` | failed 안내·승인번호 표기 |

스키마 변경 없음(실패 사유는 기존 로그로 추적).

## 파이프라인

Developer-lite(구현만) → Phase 4(`bin/rubocop`·`bin/rails zeitwerk:check`) → Reviewer-lite → Tester-lite(테스트 작성·실행 — `test/services/tax_invoices/issue_service_test.rb`·`test/services/orders/fulfill_tax_invoice_service_test.rb`·`test/controllers/app/tax_invoices_controller_test.rb`·`tax_invoice_gate_test.rb`·패널·주문 상세 시스템 테스트) → Phase 8(`bin/ci`).

기존 테스트 영향: `fulfill_tax_invoice_service_test`의 "SOAP 실패(ApiError)도 흡수된다 … pending"(음수 코드 -871202를 SOAP 대신 쓰고 있음) → 기대를 `failed`로 바꾸고 진짜 SOAP(`code: "SOAP"`) 케이스를 추가한다.

## 범위 밖(후속 결정)

- 실패 수수료 자동 환불(관리자 콘솔 환불 경로 유지 — PLAN-9)
- 실패 사유 컬럼·발행 실패 관리자 알림
- 거래처 폐업의 미리보기 단계 사전 조회(건당 10원 과금)
- 지점 사업장번호(공급자 번호와 다른 번호)는 다른 사업자로 취급 — 바로빌·국세청 판정에 맡김

## Git

작업 트리에 문서 4파일 미커밋(`.zcode/progress.json`·`AGENTS.md`·`LAUNCH_TEST_CHECKLIST.md`·`docs/OPERATIONS_LOG.md` — 소스 아님) → 그대로 두고 진행. 커밋·배포는 사용자 요청 시(`badeuldon-git-deploy`).
