# A1 — 약속·입금 동작(§7 62·10·26 산정·버튼) · developer-lite 지시서 · W1

## Pipeline: **Parallel**(병렬 배치) · 테스트 파일 작성·수정 **금지**
소유권 화이트리스트(이 목록만 수정): `app/services/promises/register_service.rb`, `app/models/promise.rb`,
`app/controllers/app/dashboards_controller.rb`, `app/services/payments/record_service.rb`,
`app/controllers/app/payments_controller.rb`, `app/controllers/viewer_controller.rb`, `app/views/viewer/show.html.erb`

## 공통 제약
- 화이트리스트 밖 파일이 필요하면 멈추고 보고한다(BLOCKED). git 명령(`git show HEAD:`·`checkout`·`restore`·`stash`)으로 워크트리 파일을 쓰거나 되돌리지 않는다(원본 확인은 `git diff` 읽기만, 수정은 Edit/Write만).
- 문서(PRD·AGENTS·ALIMTALK_TEMPLATES·체크리스트)·`.zcode/progress.json`·`config/credentials.yml.enc` 수정 금지. PRD는 아래 행만 읽는다.
- 자기 파일·경로 범위만 검증(전체 `bin/rails test` 금지). 로그는 통과/실패 건수와 실패 스택 30~50줄만. 솔라피 실호출 금지(기존 테스트는 `with_solapi_client` 등 stub 사용 — 임시 테스트 파일 생성 금지).
- 기존 테스트가 기대와 다르게 실패하면 고치지 말고 `03_implementation.md`의 "예상 실패"에 적는다. 같은 오류 2회 연속 실패 시 `BLOCKED` 보고.
- 완료 보고: `_workspace/parallel/A1/03_implementation.md`(불릿 위주 40줄 이내 — 변경 파일·핵심 변경·검증 건수·예상 실패).

## 작업
### 1. §7 62 — 새 날짜 약속이 입금 완료 회신을 대체한다 (Q45·PROMISE-7·REM-7)
`app/services/promises/register_service.rb#apply_reminder_state(promise)`:
- `paid_report`·`refusal` 분기는 현행 유지. 새 분기 `elsif promise.this_week? || promise.date_selected?` → `release_hold_from_paid_report` 호출.
- `release_hold_from_paid_report`(private):
  - 청구가 보류 중이 아니거나(`reminders_suspended_at` nil) 거래처 단위 보류(`client.reminders_suspended?`)면 아무것도 하지 않는다.
  - 직전 최신 응답 = `@invoice.promises.where.not(id: promise.id).order(:created_at, :id).last`. 그것이 `paid_report`가 아니면 아무것도 하지 않는다.
  - 그 회신으로 생긴 보류만 해제한다: `reminders_suspended_at`이 회신 `created_at`의 −1초 ~ +5초 안일 때만 `@invoice.update_column(:reminders_suspended_at, nil)`. (회신 접수와 같은 트랜잭션에서 새긴 값이다. 회원이 REM-7로 직접 건 보류는 시각이 달라 남는다.)
- 헤더 주석의 PROMISE-7 설명에 Q45 한 줄을 더한다.

`app/models/promise.rb` — 스코프 추가:
```ruby
# Q45 — 청구별 최신 응답(마감 대기는 최신 응답이 입금 완료 회신인 청구만 담는다). id는 접수 순과 일치한다.
scope :latest_per_invoice, -> { where(id: select("MAX(id)").group(:invoice_id)) }
```
`app/controllers/app/dashboards_controller.rb#load_action_items`: `Promise.paid_report.select(:invoice_id)` → `Promise.latest_per_invoice.paid_report.select(:invoice_id)` (새 날짜 약속 뒤 「마감 대기」 카드에서 빠진다).

### 2. §7 10 — 과다입금 마감은 감사 안내를 보내지 않는다 (Q47·PAY-2·PAY-4)
- `app/services/payments/record_service.rb#enqueue_reminder_notice`: 전액 마감 분기 `return unless @notify_thanks` → `return unless @notify_thanks && over_amount.zero?`(초과분이 있으면 `paid_thanks` 미발송). 주석 보강.
- `app/controllers/app/payments_controller.rb#over_notice`: 문구 끝에 " 초과분이 있어 이번 마감에서는 감사 안내는 보내지 않습니다."를 덧붙인다.

### 3. §7 26 — "이번 주" 약속 산정과 버튼 (Q48·PROMISE-1)
`app/models/promise.rb`:
```ruby
# Q48 — this_week 약속일 산정의 단일 출처(뷰어 버튼 안내와 저장 콜백이 같이 쓴다 — TIME-1 KST).
# 월~목 접수 → 이번 주 금요일, 금·토·일 접수 → 다음 주 금요일(주 시작은 월요일 — 주말을 약속일로 만들지 않는다).
def self.this_week_target_date(base: Date.current)
  friday_offset = base.friday? || base.saturday? || base.sunday? ? 11 : 4
  base.beginning_of_week + friday_offset
end
```
- `compute_this_week_promised_on` → `self.promised_on = self.class.this_week_target_date`. 파일 머리 주석의 "결정 #1" 설명을 Q48 기준으로 갱신.
`app/controllers/viewer_controller.rb`:
- `before_action :set_this_week_context, only: %i[ show create ]`(422 재렌더에서도 쓰이므로 create 포함).
```ruby
# PROMISE-1(Q48) — 「이번 주 내에 입금할게요」의 라벨·기준일 안내. 월~목은 이번 주 금요일, 금·토·일은 다음 주 금요일.
def set_this_week_context
  @this_week_due_on = Promise.this_week_target_date
  @this_week_next_week = @this_week_due_on > Date.current.end_of_week
end
```
`app/views/viewer/show.html.erb`(154~159행 버튼):
- 라벨: `@this_week_next_week ? "다음 주까지 입금할게요" : "이번 주 내에 입금할게요"`(버튼 클래스·params 그대로).
- 버튼 바로 아래 안내 한 줄(`text-xs text-stone-400`): "금요일(12월 11일)까지 입금하기로 약속됩니다" / 다음 주면 "다음 주 금요일(12월 18일)까지 입금하기로 약속됩니다". 날짜 표기는 이 뷰가 이미 쓰는 날짜 헬퍼를 쓴다(새 헬퍼·뷰 쿼리 금지).
- 주석 갱신(결정 #1 → Q48).

## Rule ID·PRD 범위(이 행만 읽기)
PROMISE-1(178~182행)·PROMISE-3(184행)·PROMISE-4(185행)·PROMISE-7(188행)·REM-7(168행)·PAY-2(193행)·PAY-4(195행)·DASH-2(202행)·결정 기록 Q45·Q47·Q48(508~512행).

## 검증(자기 파일 범위만)
- `bin/rubocop app/services/promises/register_service.rb app/models/promise.rb app/controllers/app/dashboards_controller.rb app/services/payments/record_service.rb app/controllers/app/payments_controller.rb app/controllers/viewer_controller.rb` 0건, `bin/rails zeitwerk:check`
- ERB 구문: `bin/rails runner 'puts "ok"'`(부팅) + `ruby -e 'require "erb"; ERB.new(File.read("app/views/viewer/show.html.erb"), trim_mode: "-").src; puts "erb ok"'`
- `bin/rails test test/services/promises test/models/promise_test.rb test/controllers/viewer_promises_test.rb test/controllers/app/payments_reminders_test.rb test/services/payments` — 동작이 바뀐 단언(보류 유지·금요일 산정 등)은 고치지 말고 예상 실패로 기록한다.
