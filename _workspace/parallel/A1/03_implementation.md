# A1 — 약속·입금 동작(§7 62·10·26) 구현 기록 (developer-lite, W1)

## 변경 파일 (화이트리스트 7종 전부)
- `app/services/promises/register_service.rb` — apply_reminder_state에 `this_week? || date_selected?` 분기 추가(Q45) → `release_hold_from_paid_report(promise)` private 신설: 보류 중 아님/거래처 단위 보류 시 no-op, 직전 최신 응답(`where.not(id).order(:created_at,:id).last`)이 paid_report일 때만 회신 created_at −1초~+5초 창 안의 보류만 `update_column(nil)`. 헤더·메서드 주석 Q45 보강.
- `app/models/promise.rb` — `scope :latest_per_invoice`(Q45, MAX(id) group invoice_id), `self.this_week_target_date(base:)` 신설(Q48 — 금·토·일 접수 → 다음 주 금요일, offset 11/4 단일 출처), `compute_this_week_promised_on` 위임 변경, 헤더 주석 갱신.
- `app/controllers/app/dashboards_controller.rb` — 마감 대기 산정 `Promise.paid_report` → `Promise.latest_per_invoice.paid_report`(Q45 — 새 약속이 회신을 대체하면 카드에서 제외).
- `app/services/payments/record_service.rb` — 전액 마감 분기 `return unless @notify_thanks && over_amount.zero?`(Q47 — 초과분 마감은 paid_thanks 미발송), 주석 보강.
- `app/controllers/app/payments_controller.rb` — `over_notice` 끝에 "초과분이 있어 이번 마감에서는 감사 안내는 보내지 않습니다." 추가(Q47).
- `app/controllers/viewer_controller.rb` — `before_action :set_this_week_context, only: %i[ show create ]`(Q48 — 422 재렌더 대비 create 포함).
- `app/views/viewer/show.html.erb` — this_week 버튼 라벨 `@this_week_next_week` 분기("다음 주까지/이번 주 내에 입금할게요"), 버튼 아래 `text-xs text-stone-400` 기준일 안내 1줄(기존 `display_date` 헬퍼 재사용 — 새 헬퍼·뷰 쿼리 없음), 주석 Q48 갱신.

## Rule ID 매핑
- §7 62 → Q45·PROMISE-7·REM-7 (register_service, promise 스코프, dashboards)
- §7 10 → Q47·PAY-2·PAY-4 (record_service, payments_controller)
- §7 26 → Q48·PROMISE-1·PROMISE-4·TIME-1 (promise 산정, viewer_controller, viewer/show)

## 검증
- `bin/rubocop` (6 ruby 파일) — 6 files, 0 offenses
- `bin/rails zeitwerk:check` — 통과, `bin/rails runner` 부팅 — ok, ERB 구문 — erb ok
- `bin/rails test test/services/promises test/models/promise_test.rb test/controllers/viewer_promises_test.rb test/controllers/app/payments_reminders_test.rb test/services/payments` — **74 runs, 336 assertions, 1 failure, 0 errors**

## 예상 실패 (동작 개정으로 인한 것 — Tester 검토 대상, 수정하지 않음)
- `test/models/promise_test.rb:28` `test_금요일_접수_this_week는_당일_금요일로_산정된다_(당일_경계)` — Q48 이전 "금요일 접수 = 당일" 기대. 신규 기준(금 접수 → 다음 주 금요일 +7일)으로 재작성 필요.

## 메모
- A2 소유 파일(reminders/*, invoices_controller 등)은 일절 건드리지 않음. 커밋·푸시 없음.
- 재위임 1건(시각 비교 대상 정정) — `release_hold_from_paid_report`: `previous.created_at.between?(Time.current…)` → `@invoice.reminders_suspended_at.between?(previous.created_at - 1.second, previous.created_at + 5.second)` (보류가 그 회신으로 생긴 값인지를 봄 — Q45). 주석 동기. 검증: rubocop 0건 · `register_service_test` 24 runs, 113 assertions, 0 failures.

## 리뷰 반영 1건(Q45 — 회신 이력 전체 창 판정)
- `app/services/promises/register_service.rb` `release_hold_from_paid_report`: 직전 응답 단건 대조를 paid_report 회신 이력 전체 `exists?` 판정으로 교체(보류 시각 기준 회신 created_at −5초 ~ +1초 창, 동일 창).
- 이유: 회신은 보류 중이면 시각을 다시 새기지 않아 더블 회신 후 직전 응답 창이 어긋나는 결함 해소. 불필요한 `previous` 조회 제거, 메서드 주석 갱신, 두 가드와 `update_column` 유지.
- 검증: rubocop 위반 0, 대상 테스트 60 runs 0 failures.
