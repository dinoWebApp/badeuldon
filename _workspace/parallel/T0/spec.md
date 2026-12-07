# T0 — 공유 결선(직렬 선행) · developer-lite 지시서

## Pipeline: **Parallel**(병렬 배치) · 테스트 파일 작성·수정 **금지**
소유권 화이트리스트(이 목록만 수정): `config/routes.rb`, `Gemfile`, `Gemfile.lock`, `app/models/message_log.rb`,
`app/helpers/app/reminders_helper.rb`, `app/services/reminders/send_schedule.rb`, `app/helpers/app/base_helper.rb`,
`app/models/invoice.rb`, `app/helpers/app/invoices_helper.rb`

## 목적
뒤의 병렬 태스크(A1·A2·B·D1·D2·D3)가 함께 쓰는 공유 파일을 미리 결선해 병렬 충돌을 없앤다. **이 태스크는 동작 변경이 없다**(기존 화면 출력·발송 결과 불변).

## 작업 6건
1. **csv 젬** — `bundle add csv`(Gemfile에 주석 한 줄 `# SEC-4 — 데이터 내보내기(회원별 CSV) 생성`). 확인: `bundle exec ruby -e 'require "csv"; puts CSV::VERSION'`. 네트워크 등으로 1회 재시도에도 안 되면 나머지는 계속하고 이 항목만 BLOCKED로 보고한다.
2. **라우트** — `config/routes.rb`의 `namespace :app` 안, `resource :report, only: :show` 바로 뒤에:
   ```ruby
   # SEC-4 — 데이터 내보내기(회원별 CSV): /app/exports/invoices.csv·payments.csv·message_logs.csv
   resources :exports, only: :show, param: :kind
   ```
   컨트롤러(`App::ExportsController`)는 뒤의 B 태스크가 만든다 — 지금은 라우트만 추가한다(부팅·zeitwerk에 영향 없음).
3. **MessageLog 라벨 단일 출처** — `app/models/message_log.rb`에 상수·클래스 메서드 추가(기존 코드 변경 없음):
   - `TEMPLATE_LABELS`: `app/helpers/app/reminders_helper.rb`의 기존 19종 그대로 + 6종(`noti_ticket_reply` "문의 답변 등록 알림"·`noti2_weekly_digest` "주간 수금 요약"·`noti_recurring_issued` "반복 청구 발행 안내"·`noti_recurring_held` "반복 청구 발행 보류 안내"·`noti_tax_issued` "세금계산서 발행 안내"·`phone_verification` "가입 인증번호")
   - `SKIP_REASON_LABELS`: 헬퍼의 기존 10종 그대로
   - `STATUS_LABELS = { "pending" => "예정", "sent" => "발송됨", "failed" => "실패", "skipped" => "제외" }`
   - `RECIPIENT_ROLE_LABELS = { "debtor" => "거래처", "user" => "회원" }`, `ORIGIN_LABELS = { "auto" => "자동", "manual" => "직접" }`
   - `def self.template_label(template_key)`(미지 키는 원문 폴백), `def self.skip_reason_label(error_code)`(미지는 "발송하지 않았습니다")
   - 주석: 한글 라벨의 단일 출처 — 화면(헬퍼)·CSV 내보내기(Exports::CsvService)·알림톡 변수(Reminders::SendService)가 함께 쓴다.
4. **헬퍼 위임** — `app/helpers/app/reminders_helper.rb`: `TEMPLATE_LABELS = MessageLog::TEMPLATE_LABELS`, `SKIP_REASON_LABELS = MessageLog::SKIP_REASON_LABELS`, 두 메서드는 모델 클래스 메서드에 위임, `message_log_status_badge`의 라벨은 `MessageLog::STATUS_LABELS.fetch(log.status)`(톤 클래스 맵은 그대로). **출력 불변**.
5. **시각 라벨** — `app/services/reminders/send_schedule.rb`에 `def self.hour_label(time)` → "오전 9시"·"오후 2시"·"오전 9시 30분"(0분 생략). `app/helpers/app/base_helper.rb`의 `dash_action_send_time_label`은 `"오늘 #{Reminders::SendSchedule.hour_label(send_at)}"`로 바꾼다(출력 불변).
6. **Invoice 상태 라벨** — `app/models/invoice.rb`에 `STATUS_LABELS = { "draft" => "초안", "issued" => "대기 중", "viewed" => "열람", "overdue" => "연체", "promised" => "약속 대기", "partially_paid" => "부분입금", "paid" => "수금 완료", "voided" => "무효" }` + `def self.status_label(status)`(미지는 원문 폴백). `app/helpers/app/invoices_helper.rb`의 `invoice_badge_spec`에서 분기 라벨 7종을 `Invoice.status_label(...)`로 바꾼다(첫 `invoice.overdue?` 분기·else 폴백·톤 클래스는 불변).

## Rule ID·PRD 범위(이 행만 읽기 — 전문 읽기 금지)
REM-6(PRD.md 167행 — 발송 이력), DASH-2(202행 — "오늘 오후 2시" 시각 표기), SEC-4(263행).

## 검증(자기 파일 범위만)
- `bundle exec ruby -e 'require "csv"; puts CSV::VERSION'`
- `bin/rails routes -g exports` → `GET /app/exports/:kind(.:format)` 1행(`export_path` 헬퍼)
- `bin/rubocop <변경한 .rb 파일 경로들>` 0건, `bin/rails zeitwerk:check` OK
- `bin/rails test test/helpers test/models/message_log_test.rb test/models/invoice_test.rb` — 전부 통과해야 한다(동작 불변이므로 예상 실패 0건).
