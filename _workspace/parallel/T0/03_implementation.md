# T0 — 공유 결선 · 구현 기록

## 변경 파일(화이트리스트 내 9개 중 6개 + Gemfile.lock)
- `Gemfile` — csv 젬 주석 추가(`# SEC-4 — 데이터 내보내기(회원별 CSV) 생성`), `bundle add csv`(3.3.7)로 `Gemfile.lock` 갱신
- `config/routes.rb` — `resource :report` 뒤 `resources :exports, only: :show, param: :kind` 추가(SEC-4, 컨트롤러는 B 태스크 몫)
- `app/models/message_log.rb` — `TEMPLATE_LABELS`(기존 19종 + 신규 6종 = 25종)·`SKIP_REASON_LABELS`(9종 그대로)·`STATUS_LABELS`·`RECIPIENT_ROLE_LABELS`·`ORIGIN_LABELS` 상수 + `self.template_label`·`self.skip_reason_label` 추가. 기존 코드 무변경
- `app/helpers/app/reminders_helper.rb` — `TEMPLATE_LABELS`·`SKIP_REASON_LABELS`를 모델 상수로 위임, 두 메서드는 모델 클래스 메서드 위임, `message_log_status_badge` 라벨은 `MessageLog::STATUS_LABELS.fetch` (톤 맵은 로컬 변수화, 출력 불변)
- `app/services/reminders/send_schedule.rb` — `self.hour_label(time)` 추가(0분 생략 산식 — 기존 헬퍼 산식과 동일)
- `app/helpers/app/base_helper.rb` — `dash_action_send_time_label`을 `"오늘 #{Reminders::SendSchedule.hour_label(send_at)}"` 위임으로 교체(출력 불변)
- `app/models/invoice.rb` — `STATUS_LABELS`(8종) + `self.status_label`(미지 원문 폴백) 추가
- `app/helpers/app/invoices_helper.rb` — `invoice_badge_spec` 분기 라벨 7종을 `Invoice.status_label`로 교체. `invoice.overdue?` 분기·else 폴백·톤 클래스 불변

## Rule ID 매핑
- REM-6(PRD 167행) — MessageLog 라벨 단일 출처 + 헬퍼 위임
- DASH-2(PRD 202행) — SendSchedule.hour_label 시각 표기 단일 출처
- SEC-4(PRD 263행) — csv 젬 + exports 라우트(`GET /app/exports/:kind(.:format)` → `app_export`)

## 검증 결과
- `bundle exec ruby -e 'require "csv"; puts CSV::VERSION'` → 3.3.7
- `bin/rails routes -g exports` → `app_export GET /app/exports/:kind(.:format) app/exports#show` 1행
- `bin/rubocop <변경 .rb 8파일 + Gemfile>` → 8 files inspected, no offenses
- `bin/rails zeitwerk:check` → OK("Otherwise, all is good!")
- `bin/rails test test/helpers test/models/message_log_test.rb test/models/invoice_test.rb` → 86 runs, 344 assertions, 0 failures

## 메모
- 동작 변경 없음(출력·발송 결과 불변 확인). 테스트 파일 작성·수정 없음(Parallel 규약).
- SKIP_REASON_LABELS는 지시서에 "10종"으로 적혀 있으나 헬퍼 기존 값은 9종 — "헬퍼의 기존 값 그대로" 원칙으로 9종 유지(추가 없음).
- `App::ExportsController` 미구현 상태이나 라우트만으로 부팅·zeitwerk 영향 없음 확인(B 태스크에서 구현 예정).
- 외부 API(솔라피·메일·포트원) 호출 없음. credentials 미접촉.
