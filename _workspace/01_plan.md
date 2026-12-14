# 01_plan — 수금 마감 감사 안내 보류 차단 및 마감 후 보류 표시 결함 수정 (2026-12-14)

- 접수: 2026-12-14 10:10 운영 청구 #48 실측 — 거래처가 「이미 입금했어요」(`paid_report`) 회신(10:09) → 회원이 「수금 마감」(10:10) 시 ① `paid_thanks`가 `SUSPENDED`("안내가 보류 중이어서 발송하지 않았습니다")로 제외되고 ② 마감(`paid`)된 청구 상세에 「보류」 배지와 "자동 안내가 보류 중입니다 / 재개하면 다음 단계 안내부터 이어집니다." 배너가 남음.
- 규모·모드: **Standard · lite** (`badeuldon-developer-lite` → `badeuldon-reviewer-lite` 필수 → `bin/ci` + 시스템 테스트 → 커밋·push·운영 배포). 스키마 변경 없음.
- Rule ID: `PAY-4` (PRD 195행) · `PROMISE-7` (188행) · `REM-7` (168행) · `VIEW-7` (228행) · 결정 기록 **Q51** 신설(Phase 2).

## 수정 범위 (3 구현 파일 + 2 테스트 파일)

1. **`app/services/reminders/send_service.rb`** (`guard_failure`, 220행 · 주석 190~197행)
   - `return "SUSPENDED" if @template_key != "paid_thanks" && (@invoice.reminders_suspended? || @invoice.client.reminders_suspended?)`
   - `paid_thanks`(PAY-4, 마감 폼에서 회원이 직접 체크/해제하는 관계 마무리 감사 안내)는 청구·거래처 보류(`SUSPENDED`)에서 제외해 `PROMISE-7` 입금 회신 보류 뒤 정상 발송을 보장한다.
   - `REFUSED`(거래처 수신 거부 — VIEW-7)는 기존대로 `paid_thanks` 포함 전 발송 차단 유지.
   - `partial_paid`·시퀀스·수동 발송은 기존 `SUSPENDED` 차단 유지(기존 테스트 391행 보존).

2. **`app/views/app/invoices/show.html.erb`** (256~300행 「자동 안내 현황」 분기)
   - `client.refused?` → `voided?` 바로 다음에 `elsif @invoice.paid?` 분기 추가:
     - `"수금이 완료된 청구서입니다 — 추가 자동 안내는 발송되지 않습니다."` (`bg-stone-50 ring-stone-200`, 무효 안내와 동일 톤)
   - 마감(`paid`)된 청구서에는 보류/종결 배너와 "재개하면 이어집니다"·"안내 다시 보내기" 문구가 노출되지 않도록 차단.

3. **`app/helpers/app/reminders_helper.rb`** (`reminder_state_badges`, 50~64행)
   - `보류`·`종결`·`상한 도달`·`자동 안내 중` 배지를 `invoice.unsettled?` 조건 안에서만 부여(이미 `paid`·`voided`인 청구서에 `보류`/`종결` 배지 미노출).
   - `수신 거부` 배지는 거래처 단위 영구 상태(VIEW-7)이므로 `unsettled?` 밖에서 유지.

4. **테스트 (`Standard` — Developer-lite가 단위/컨트롤러 회귀 테스트 포함 작성·실행)**
   - `test/services/reminders/send_service_test.rb`:
     - 청구 보류(`reminders_suspended_at` — 입금 완료 회신 포함)·거래처 보류 상태에서 `paid_thanks`는 `:sent`로 발송됨을 검증(단, `confirm_d1`·`partial_paid`는 기존대로 `SUSPENDED` 차단 유지)
     - 수신 거부(`client.refused?`) 거래처에서는 `paid_thanks`가 계속 `REFUSED` 차단됨을 유지
   - `test/controllers/app/invoices_reminders_test.rb`:
     - 보류(`reminders_suspended_at`)·종결(`sequence_finished_at`) 마킹이 남은 `paid` 청구서 상세에서 `"수금이 완료된 청구서입니다 — 추가 자동 안내는 발송되지 않습니다."` 표시, `"자동 안내가 보류 중입니다"`·`"정기 안내를 마무리했습니다"`·`보류` 배지 미노출 검증
     - `paid` + `client.refused?` 청구서에서는 수신 거부 안내가 우선 유지됨을 검증

## 검증·배포 계획
- Developer-lite: `bin/rubocop`, `bin/rails zeitwerk:check`, 대상 테스트 2파일 + 결제/약속 관련 테스트 실행
- Reviewer-lite(필수): `git diff + 1-hop` 리뷰 (`APPROVED` 확인)
- 게이트: `bin/ci` 전체 + `bin/rails test:system` 통과
- 배포: 발송 시간대(평일 09:00~09:35·14:00~14:15·06:05~06:35 KST) 회피 확인 후 커밋·push·`bin/kamal deploy` → 운영 검증(컨테이너 SHA, `/up` 200, 청구 #48 화면 렌더 확인, 원격 CI 그린)

## 리스크·비범위
- 이미 10:10에 `skipped` 처리된 청구 #48의 `paid_thanks`는 사후 자동 재발송하지 않는다(필요 시 별도 판단).
- `partial_paid`(부분입금 안내)는 미수 진행 중 안내이며 기존 테스트(391행)가 보류 차단을 고정하고 있어 이번 범위에서 제외한다.
