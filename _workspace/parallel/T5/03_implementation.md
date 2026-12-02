# T5 구현 보고 — 프로필·대시보드·거래처·반복 청구

배치: 런칭 테스트 결함 일괄 수정(병렬·절약).
지시서: `_workspace/parallel/T5/spec.md`.
관련 Rule ID: AUTH-1.3 · NOTI-2 · DASH-2 · CLIENT-1 · INV-7 · INV-2 · PAY-2 · REM-3 · REM-8 · DESIGN-2/3/6.

---

## 1. 변경 파일 목록 (모두 T5 소유 화이트리스트 내)

### 애플리케이션 (12개)
- `/Users/gimgeonjun/products/badeuldon/app/views/app/shared/_noti_digest_setting.html.erb`
- `/Users/gimgeonjun/products/badeuldon/app/views/app/profiles/edit.html.erb`
- `/Users/gimgeonjun/products/badeuldon/app/controllers/app/clients_controller.rb`
- `/Users/gimgeonjun/products/badeuldon/app/views/app/clients/show.html.erb`
- `/Users/gimgeonjun/products/badeuldon/app/views/app/clients/_client.html.erb`
- `/Users/gimgeonjun/products/badeuldon/app/controllers/app/recurring_invoices_controller.rb`
- `/Users/gimgeonjun/products/badeuldon/app/views/app/recurring_invoices/show.html.erb`
- `/Users/gimgeonjun/products/badeuldon/app/views/app/recurring_invoices/index.html.erb`
- `/Users/gimgeonjun/products/badeuldon/app/services/dashboards/reminder_actions_service.rb`
- `/Users/gimgeonjun/products/badeuldon/app/helpers/app/base_helper.rb`
- `/Users/gimgeonjun/products/badeuldon/app/views/app/dashboards/show.html.erb`
- `/Users/gimgeonjun/products/badeuldon/app/views/app/dashboards/_todays_send_card.html.erb`

### 테스트 (6개)
- `/Users/gimgeonjun/products/badeuldon/test/controllers/app/profiles_controller_test.rb`
- `/Users/gimgeonjun/products/badeuldon/test/controllers/app/clients_controller_test.rb`
- `/Users/gimgeonjun/products/badeuldon/test/controllers/app/recurring_invoices_controller_test.rb`
- `/Users/gimgeonjun/products/badeuldon/test/controllers/app/dashboards_controller_test.rb`
- `/Users/gimgeonjun/products/badeuldon/test/controllers/app/dashboards_actions_test.rb`
- `/Users/gimgeonjun/products/badeuldon/test/services/dashboards/reminder_actions_service_test.rb`

---

## 2. 항목별 변경 요약

1. **§7 28 — 프로필 설정 개발용 주석 노출 제거 (AUTH-1.3 · NOTI-2)**
   - `app/views/app/shared/_noti_digest_setting.html.erb` 상단 `<%# ... %>` 주석 내부에 들어 있던 `<% end %>` 표기를 제거해 ERB 주석이 조기 종료되지 않도록 수정.
2. **§7 29 — 발송 허용 시간 선택란 스타일 누락 수정 (REM-3 · DESIGN-6)**
   - `app/views/app/profiles/edit.html.erb` 141·149행 `form.select :remind_start_hour`·`:remind_end_hour`에 옵션 해시 `{}`를 추가해 `class: profile_input_classes(...)`가 HTML `<select>` 속성으로 정상 적용되도록 수정(같은 폼의 `:bank_name`은 이미 `{ prompt: "은행 선택" }` 해시를 보유).
3. **§7 15 — 발행 이력 보유 거래처 삭제 버튼 사전 안내 및 비활성화 (CLIENT-1 · P4)**
   - `app/controllers/app/clients_controller.rb`: `show`에서 `@has_issued_invoices`, `index`에서 `@issued_client_ids`(단일 `distinct.pluck(:client_id)` 쿼리, N+1 없음)를 모델 삭제 가드와 동일한 조건(`where.not(status: :draft)`)으로 산출(뷰 쿼리 금지 준수).
   - `app/views/app/clients/show.html.erb` 및 `_client.html.erb`: 발행 이력 보유 거래처는 삭제 확인창(`button_to`) 대신 비활성화 삭제 버튼(`disabled`, `aria-disabled="true"`)과 `"발행 이력이 있어 삭제할 수 없는 거래처입니다"` 사전 안내를 표시. 초안만 보유한 거래처와 서버 `destroy` 모델 가드는 기존 동작 유지.
4. **§7 20 — 반복 청구 해지 표기 · 금액 "원" 표기 · 원천징수 기본값 일치 (INV-7 · INV-2 · DESIGN-3)**
   - `app/views/app/recurring_invoices/show.html.erb`·`index.html.erb`: 해지(`cancelled?`) 일정은 "다음 발행일" 대신 `"해지됨 — yyyy-mm-dd"`(`display_date(schedule.updated_at)`)로 표시.
   - `show.html.erb`·`index.html.erb`: `number_to_currency(..., unit: "₩")`를 프로젝트 표준 헬퍼 `won(...)`으로 통일(`"100,000원"` 형식, `"₩"` 제거).
   - `app/controllers/app/recurring_invoices_controller.rb#new`: `@schedule` 생성 시 `withholding_enabled: Current.user.freelancer?` 설정해 청구서 작성 폼과 동일한 기본값 유지.
5. **§7 63 — 「오늘 발송 예정」 카드 금액을 미수 잔액으로 표시 (DASH-2 · PAY-2)**
   - `app/services/dashboards/reminder_actions_service.rb`: `SendRow`에 `:remaining_amount` 추가. `build_todays_sends`에서 후보 청구들의 입금 누계를 단일 `Payment.where(...).group(:invoice_id).sum(:amount)` 쿼리로 조회해 `[ invoice.total_amount - paid, 0 ].max` 산출(N+1 및 뷰 쿼리 없음).
   - `app/views/app/dashboards/_todays_send_card.html.erb`: `won(row.invoice.total_amount)` → `won(row.remaining_amount)`.
6. **§7 19·46 — 대시보드 「오늘의 액션」 빈 상태 문구 분기 (DASH-2 · REM-8)**
   - `app/services/dashboards/reminder_actions_service.rb`: `Result`에 `:reminder_eligible` 추가(`@user.reminder_eligible?` 1회 산출·재사용 — `dashboards_controller.rb` 비수정·뷰 쿼리 0건 유지).
   - `app/helpers/app/base_helper.rb`: `dash_action_empty_message(reminder_eligible:)` 신설.
     - 자동 안내 자격 없음(Free·유효 수금 패스 없음): `"Plus 또는 수금 패스를 이용하면 받을돈이 거래처에 단계별 안내를 대신 보냅니다."`
     - 자동 안내 자격 있음(Plus 또는 유효 수금 패스): `"발행한 지 3일째에 열람이 없거나 만기·약속일이 다가오면 여기에 표시됩니다."`
   - `app/views/app/dashboards/show.html.erb`: 고정 문구("첫 청구서를 발행하면…")를 헬퍼 호출로 교체.
7. **§7 30 — 주간 수금 요약 "저장" 버튼 터치 영역 확보 (NOTI-2 · DESIGN-6)**
   - `app/views/app/shared/_noti_digest_setting.html.erb`: "저장" submit 버튼에 `inline-flex min-h-11 ... px-4 py-2` 및 딥 그린 액센트·포커스 링 스타일 적용(기존 빌드된 Tailwind `min-h-11` = 44px 사용).

---

## 3. 테스트 결과 및 선행 태스크(T1·T2) 반영

### 실행 명령 및 결과
- 소유 테스트 11개 파일 실행:
  `150 runs, 976 assertions, 0 failures, 0 errors, 0 skips`
- RuboCop(변경 Ruby 파일 10개):
  `10 files inspected, no offenses detected`
- 자동 로딩 검증(`bin/rails zeitwerk:check`):
  `Otherwise, all is good!`

### 신규 테스트 및 기존 테스트 조정 내역
- `profiles_controller_test.rb`: 주석 문자열 부재(`main` 텍스트 + body), `remind_start_hour`·`remind_end_hour` select 스타일 클래스, 주간 수금 요약 저장 버튼 터치 영역(`min-h-11 px-4 py-2`) 단언 추가.
- `clients_controller_test.rb`: 발행 이력 보유 거래처(상세·목록 비활성화 버튼·안내 문구·삭제 폼 미노출) 및 초안만 보유 거래처(활성 삭제 버튼 유지) 테스트 추가.
- `recurring_invoices_controller_test.rb`: 해지 일정의 `"해지됨 — yyyy-mm-dd"`·"다음 발행일" 미노출·`"원"` 표기(`"₩"` 미노출) 테스트, 프리랜서/사업자 원천징수 기본값 분기 테스트 추가.
- `dashboards_controller_test.rb`: 빈 상태 문구 분기(Free·수금 패스·Plus 구독·청구 보유 회원) 검증 갱신 및 추가.
- `dashboards_actions_test.rb`:
  - Free 회원 빈 상태 문구 단언 갱신.
  - 부분입금 후 「오늘 발송 예정」 카드 잔액 표시 테스트 추가.
  - **선행 T2(Q36 `UnviewedIdleQuery` overdue 포함) 조정**: 188행 미열람 카드 건수 단언 `3` → `4` 갱신.
- `reminder_actions_service_test.rb`:
  - `SendRow#remaining_amount`(다중 부분입금 차감) 및 `Result#reminder_eligible`(Free/자격 보유) 테스트 추가.
  - **선행 T1(Q38 비동기 enqueue) 조정**: 311·332행 `Reminders::DispatchService.new.call`을 `perform_enqueued_jobs(at: Time.current)`로 감싸 즉시 enqueue된 0초 딜레이 잡만 실행하고 미래 재예약 슬롯은 유지되도록 조정.
  - **선행 T1(Q37 `DATE_BOUND_KEYS` 당일 한정) 조정**: REM-3 비허용 요일 테스트(183행)는 소급 창이 유지되는 D+7(`requeue_d7`, `due_on: 2026-11-02`) 기준으로 월/화 대조하도록, 주말 스캔 없음 테스트(215행)는 월요일 노출 스텝을 `%w[ confirm_d1 ]`·총 1건으로 조정.

---

## 4. 확인 필요 사항 (3-S 통합·후속 참고)

- `app/views/app/shared/_noti_digest_setting.html.erb`의 저장 버튼은 기존 `app/assets/builds/tailwind.css`에 이미 컴파일된 `min-h-11`(44px)·`px-4`·`py-2`·`border-emerald-700/40` 클래스를 사용했다(Tailwind 리빌드 전에도 즉시 적용됨).
- `test/services/dashboards/reminder_actions_service_test.rb`의 선행 T1 연동 조정(311·332행 `perform_enqueued_jobs(at: Time.current)` 및 183·215행 Q37 반영)과 `test/controllers/app/dashboards_actions_test.rb:188`의 선행 T2 연동 조정을 T5 소유 파일 내에서 완료했으므로, 3-S 통합 대기 목록의 해당 항목은 해소되었다.
- 해지된 반복 청구의 해지일 표기는 `recurring_invoices` 테이블에 별도 `cancelled_at` 컬럼이 없고 해지가 종결 상태(재활성 불가)이므로 `updated_at` 날짜(`display_date(schedule.updated_at)`)를 사용했다.
