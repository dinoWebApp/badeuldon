# 08_run_report — 전자세금계산서 자기 발행 차단·결제 뒤 발행 실패 표시 (2026-12-11) 실행 보고

## 결과 요약
- **구현·리뷰·테스트 완료**(오케스트레이터 lite·Full 단일 태스크 직렬) — 기준 커밋 `15b72a7` → **커밋 `3f1b119`·`ab29bc4`·`321d07a`, 2026-12-11 10:48 운영 배포 완료**(아래 「운영 반영」).
- 최종 `bin/ci`(2026-12-11 10:31): rubocop 501파일 0위반 · 젬 권고 DB 갱신·젬 감사 0 · importmap 감사 0 · Brakeman 경고 0 · **2,239 runs · 14,603 assertions · 0 failures · 0 errors** · 시드 통과. 시스템 테스트 **32 runs · 0 failures**.

## 단계별
- Phase 0~1: 발행 경로 4지점 가드(`set_tax_invoice_context`·`issue_guard_message`·`CreateOrderService`·`IssueService#verify_guards!`)와 실패 경로(`FulfillTaxInvoiceService#issue_after_payment`가 예외를 로그만 남기고 흡수) 코드 대조 → `01_plan.md`.
- Phase 2: PRD v0.57 — TAX-1 ⑦·TAX-2 결제 뒤 발행 실패 표시·Q50 신규, `AGENTS.md` TAX 행 → `02_prd_update.md`.
- Phase 3 Developer-lite: 소스 9파일(모델 2·컨트롤러 3·서비스 2·뷰 2 — 96 insertions/19 deletions). rubocop 0건·zeitwerk OK. 기존 테스트 93 runs 중 기대가 바뀐 3건 실패(예상대로).
- Phase 4: `bin/rubocop` 501파일 0건 · `bin/rails zeitwerk:check` OK.
- Phase 5 Reviewer-lite: **APPROVED** — 4지점 단일 문구·우회 경로 없음·SOAP 인큐 1회·W-1 구조 불변. 비차단 WARNING 1건 → `05_review.md`.
- Phase 6 Developer-lite 후속: `TaxInvoice#nts_send_key_display` — issued인데 승인번호가 빈 경우 "-".
- Phase 7 Tester-lite: 기존 3건을 음수 코드·SOAP 6건으로 분리, 신규 시나리오(이슈 서비스 3·주문 생성 1·컨트롤러 6·모델 8·상수 1) → 대상 10파일 203 runs 0 failures · rubocop test/ 248파일 0건 · BUG 없음.
- Phase 8: `bin/ci` 1회차 1실패·시스템 테스트 1회차 1실패 — 모두 이번 작업과 무관한 기존 테스트의 날짜·요일 폭탄(아래). Tester-lite가 테스트만 고쳐 재실행 통과.

## 작업 범위 밖에서 고친 것(테스트만)
1. `test/queries/admins/message_stats_query_test.rb` — setup이 `travel_to("2026-11-10 09:00")` 안에서 만든 발송 기록을 travel 밖(실제 오늘)에서 `30.days.ago.beginning_of_day` 창으로 조회해 **2026-12-11부터** 0건으로 실패(어제까지 통과 — 다음 푸시에서 원격 CI 빨강 예정이었다). 조회를 고정 시각 안으로 옮김.
2. `test/system/viewer_refusal_test.rb:41` — travel 없이 「이번 주 내에 입금할게요」 라벨을 단언해 **금·토·일에만** 실패(Q48 — 라벨이 「다음 주까지 입금할게요」로 바뀐 뒤). 둘 다 허용하는 정규식 단언으로 교체.

## 운영 반영 전 확인할 것
- 배포 전 커밋 필수(Kamal은 HEAD 클론 빌드). 스키마 변경 없음 — 배포 후 청구 상세(자기 발행 거래처) 패널과 세금계산서 주문 상세 화면이 정상 렌더되는지 1회 확인.
- 운영에서 아직 자기 발행 시도·발행 실패 기록이 없어(`tax_invoices` 0건 — 첫 실발행 전) 과거 데이터 영향 없음.
- 후속 결정: 실패 수수료 자동 환불 여부 · 실패 사유 컬럼·관리자 알림 · 거래처 폐업의 미리보기 단계 사전 조회(건당 10원).

## 운영 반영(2026-12-11 10:46~10:54)
- 사용자 요청("커밋 배포해주세요")으로 3커밋(기능 `3f1b119` → 테스트 `ab29bc4` → 문서 `321d07a`)을 main에 올리고 `bin/kamal deploy` — 종료 코드 0(133초), 운영 web·job 컨테이너 `321d07a`(이전 `15b72a7` 정지).
- 운영 점검: `/`·`/session/new` 200, 가짜 뷰어 토큰 404 · 컨테이너 안 소스 일치(`SELF_ISSUED_NOTICE` 6파일·`tax_invoice_self_issued?`·`nts_send_key_display`) · 스키마 `20261207030000` 불변 · 반복 작업 13·프로세스(Dispatcher·Scheduler·Supervisor·Worker 각 1) · 세금계산서 스위치 on · `TaxInvoice` 0건 · 템플릿 지문 `115420293a02` 일치 · 원격 CI 48692881462 success.
- 바뀐 뷰 2종을 운영 이미지에서 저장 없이 렌더(runner — `ApplicationController.render`에 저장하지 않은 주문·기록 전달): 청구 상세 패널 `self_issued`(안내 문구·「거래처 정보 수정」 링크)·`ready`·`client_missing`·`failed`(「발행 실패」·실패 안내·승인번호 "-"), 발행 주문 상세 `failed`·pending+자기 발행 차단(결제 위젯 없음)·paid+기록 없음 — 모두 정상.
- 기존 것(이번 배포와 무관): 실패 잡 1건·미완료 잡 1건 — 2026-12-02 09:00 `Reminders::PrenoticeJob`의 솔라피 타임아웃(`Net::ReadTimeout`) 기록.
- 러너 메모: `SolidQueue::Execution`은 테이블명이 없어(`table_name` nil) 그룹 집계가 실패한다 — 잡 상태는 `SolidQueue::Job`·`FailedExecution`·`ScheduledExecution`·`RecurringExecution`으로 읽는다.
