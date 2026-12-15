# 01_plan.md — 세금계산서(TAX-1) 발급 결함 수정: 거래처 필수 정보 결제 전 차단 + 공급받는자 관리번호 제거 (2026-12-15)

- 계기: 사용자가 공동인증서 발급을 못 해 운영 실발행을 못 하는 상태에서 바로빌 **테스트베드**(로컬 development·테스트 키)로 실제 서비스·잡을 태워 발행 요청까지 실측했다. 자동 테스트(2,277건, 전부 대역)는 전부 통과하던 경로에서 실제 API가 **-11203(공급받는자 대표자명이 잘못되었습니다)**로 거절했다. 항목 검증을 통과하면 **-26001(발행에 필요한 공동인증서가 등록되어 있지 않습니다)** — 테스트베드도 인증서 없이는 실제 발급이 안 된다(2009년 공지 "테스트베드 발행 시 공인인증서 확인 제거"는 더 이상 사실이 아님).
- 규모·실행: **Full(직렬) · 절약(lite)** — Developer-lite(구현만) → Reviewer-lite(필수) → Tester-lite(테스트 전담) → `bin/ci`+시스템 테스트. 돈 경로(300원 결제 뒤 실패)라 리뷰를 둔다.

## 바로빌 스펙(개발자센터 세금계산서 API 레퍼런스·오류코드표 — 2026-12-15 ego-browser로 읽음 + 테스트베드 실측)

- `InvoiceParty` 필수(O): `CorpNum`·`CorpName`·**`CEOName`**·**`Addr`**·`ContactName`. `MgtNum`은 △ "정발급: 공급자 필수"(공급받는자에 넣지 않는다 — -11028 "공급자와 공급받는자의 관리번호(MgtKey)는 동일할 수 없습니다"). `ContactID`·`Email`은 △ 정발급 공급자 필수.
- 오류코드: -11203 공급받는자 대표자명 · -11204 공급받는자 주소 · -11202 상호 · -11207 담당자명 · -11028 관리번호 동일 · -26001 인증서 미등록. 검사 순서는 **항목 검증 먼저, 인증서 확인은 그 뒤**.
- `RegistAndIssueTaxInvoice` 반환 1(성공)·음수(실패). "성공 시 공급받는자에게 이메일이 발송됩니다"(공급받는자 Email이 있는 경우 바로빌이 보냄).

## 현재 코드의 결함

1. **거래처 대표자명·주소 미검증**: `IssueService#build_tax_invoice_payload`가 `client.ceo_name.to_s`·`client.corp_addr.to_s`(빈 문자열 허용)를 보내고, 가드는 `client.corp_num.blank?`만 본다(`App::InvoicesController#set_tax_invoice_context` :client_missing, `App::TaxInvoicesController#issue_guard_message`, `IssueService#verify_guards!`). 거래처 입력 화면에는 두 칸이 있지만 "선택 입력" → **비어 있으면 300원 결제 뒤 "발행 실패"**(Q50·자동 환불 없음).
2. **공급받는자 관리번호**: 양쪽 `MgtNum: generate_mgt_num`으로 같은 값을 넣는다(스펙상 공급자만).
3. `IssueService` 테스트가 요청 본문을 단언하지 않고 `FakeBaroBillClient`은 무엇이든 받는다.

## 수정 범위

- **① 거래처 정보 가드(결제 전 차단)** — 단일 출처: `Client`에 누락 항목 판정(사업자번호·대표자명·사업장 주소)과 안내 문구(`TaxInvoice::CLIENT_INFO_INCOMPLETE_NOTICE` — "거래처의 대표자명·사업장 주소를 등록해야 세금계산서를 발행할 수 있습니다. 거래처 정보를 먼저 등록해 주세요."). 사업자번호 없음은 기존 문구·상태 유지.
  차단 지점(Q50·Q53과 같은 구조): ① `App::InvoicesController#set_tax_invoice_context` — `:client_missing` 바로 뒤 `:client_info_incomplete` ② `app/views/app/invoices/_tax_invoice_panel.html.erb` — 카드(문구 + 「거래처 정보 수정」 링크 `edit_app_client_path`) ③ `App::TaxInvoicesController#issue_guard_message` ④ `TaxInvoices::CreateOrderService.call` — `ClientInfoIncomplete` 예외(컨트롤러가 안내로 수렴) ⑤ `TaxInvoiceGate#tax_invoice_payment_block_notice`(pending 주문 결제 화면) ⑥ `IssueService#verify_guards!`(최종 방어선)
- **② 요청 본문**: 공급받는자에서 `MgtNum` 제거.
- **③ 거래처 입력 화면**: 두 칸의 도움말을 "선택 입력입니다…" → "세금계산서를 발행하려면 필요합니다…"로(입력 자체는 계속 선택 — 세금계산서를 안 내는 거래처도 있으므로).
- **④ 테스트(Tester-lite 전담)**: `IssueService` 요청 본문 단언(공급받는자 키에 MgtNum 없음·CEOName/Addr/ContactName 반영), 가드 6지점(대표자명 누락·주소 누락·둘 다 있음 통과), 패널 카드·링크, `FakeBaroBillClient#regist_and_issue_tax_invoice`가 실제 API처럼 공급받는자 CEOName/Addr 누락을 -11203/-11204로 거절하게 변경(회귀 방지).
- **⑤ 문서**: `PRD.md` v0.61 — TAX-1 ⑪(공급받는자 필수 정보·관리번호·실측 근거)·`Q55`, `AGENTS.md` TAX 행(89줄 유지), 운영 로그.

## 검증

- Developer: `bin/rubocop`, `bin/rails zeitwerk:check`, 관련 단위 테스트 — 깨지는 기존 테스트는 고치지 말고 목록만 보고.
- Phase 4 점검(오케스트레이터): 수정 뒤 **테스트베드에 수정된 본문을 그대로 보내 -26001(인증서 미등록)까지만 도달하는지** 확인(항목 검증 통과의 증거 — 인증서 없이 가능한 마지막 확인). 로컬 실호출은 안전 패턴(잡 adapter :test·솔라피/메일 대역·포트원 raise)으로만.
- Phase 8: `bin/ci` + `bin/rails test:system`.

## 리스크·주의

- 실제 발급 성공(3014·NTS 4·승인번호·121원 차감)은 여전히 **공동인증서가 있어야만** 검증된다 — 이 수정은 "결제 뒤 실패"의 알려진 원인을 없앤다.
- 바로빌이 발행 성공 시 거래처 이메일로 안내 메일을 보낸다(현재 코드는 `client.email`을 넘김) — 이번 범위에서 바꾸지 않는다(거래처가 세금계산서를 받는 경로). 사용자 확인 사항.
- 테스트베드 쓰기(발급 요청)는 모두 -26001로 거절되어 테스트베드에 문서가 남지 않는다.
- 배포 시각은 발송 시간대(평일 09:00~09:35·14:00~14:15·06:05~06:35)를 피한다.

## PRD 참조 범위

- `PRD.md` 253행(TAX-1 ⑦~⑩)·255행(TAX-3)·513행(Q50)·517행(Q54).
