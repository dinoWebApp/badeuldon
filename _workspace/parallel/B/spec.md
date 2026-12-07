# B — 데이터 내보내기 CSV(§7 16·SEC-4) · developer-lite 지시서 · W1

## Pipeline: **Parallel**(병렬 배치) · 테스트 파일 작성·수정 **금지**
> **지시서 코드 조각의 오기 2건(오케스트레이터 실수 — 아래 본문의 `export_path`·`Exports::CsvService::UnknownKind`는 틀린 표기)**: ① 경로 헬퍼는 `app_export_path`(16:25 재위임으로 수정). ② `UnknownKind`는 `Exports` 모듈 바로 아래에 정의돼 있어 `rescue Exports::UnknownKind`가 맞다 — 지시서대로 구현됐다가 KINDS 밖 kind 요청이 404 대신 500이 되는 결함으로 남았고, 오케스트레이터 runner 점검·리뷰 RB 모두 놓쳤다가 Tester(TB)의 404 테스트가 잡아 수정했다(2026-12-07 16:55경).
소유권 화이트리스트(이 목록만 생성·수정): `app/controllers/app/exports_controller.rb`(신규),
`app/services/exports/csv_service.rb`(신규), `app/views/app/profiles/_data_export.html.erb`(신규),
`app/views/app/profiles/edit.html.erb`(render 1줄 추가만), `app/views/landing/_all_features.html.erb`(63~66행 카드 1건)

## 공통 제약
- 화이트리스트 밖 파일이 필요하면 멈추고 보고한다(BLOCKED). git 명령으로 워크트리 파일을 쓰거나 되돌리지 않는다(읽기는 `git diff`만, 수정은 Edit/Write만).
- 문서·`.zcode/progress.json`·`config/credentials.yml.enc` 수정 금지. PRD는 아래 행만 읽는다.
- 자기 파일·경로 범위만 검증(전체 `bin/rails test` 금지). 로그는 건수와 실패 스택 30~50줄만. 임시 테스트 파일 생성 금지.
- 기존 테스트가 기대와 다르게 실패하면 고치지 말고 `03_implementation.md`의 "예상 실패"에 적는다(랜딩 "예정" 배지 단언은 예상 실패). 같은 오류 2회 연속 실패 시 `BLOCKED`.
- 완료 보고: `_workspace/parallel/B/03_implementation.md`(불릿 위주 40줄 이내).
- **정정(2026-12-07 16:25, 오케스트레이터)**: 이 지시서의 경로 헬퍼 표기 `export_path`는 오기였다. 라우트가 `namespace :app` 안이라 실제 헬퍼는 **`app_export_path`**(`bin/rails routes -g exports` → `app_export`)이고, 지시서대로 구현됐다가 프로필 설정 화면 렌더에서 `undefined method 'export_path'`로 드러나 재위임으로 수정됐다(`_data_export.html.erb` 3곳·50 runs 0F).
- **선행(T0) 산출물**: 라우트 `resources :exports, only: :show, param: :kind`(`app_export_path(:kind, format: :csv)` → `/app/exports/invoices.csv`), `csv` 젬, `MessageLog.template_label`·`skip_reason_label`·`STATUS_LABELS`·`RECIPIENT_ROLE_LABELS`·`ORIGIN_LABELS`, `Invoice.status_label`.

## 작업
### 1. 서비스 `app/services/exports/csv_service.rb`
```ruby
module Exports
  class UnknownKind < StandardError; end

  # SEC-4 — 회원별 CSV 내보내기(청구·입금·발송 이력). 회원 본인 소유 데이터만 조회하고(user_id 스코프)
  # 엑셀에서 바로 열리도록 UTF-8 BOM을 붙인다. 발송 이력에서 수신 전화번호·변수·접수 번호·원문 오류는
  # 내보내지 않는다(SEC-3 최소 수집). 순수 읽기 — 상태 변경 없음.
  class CsvService
    KINDS = %w[invoices payments message_logs].freeze
    def self.call(user:, kind:) → String
```
- 구현: `kind`이 `KINDS` 밖이면 `raise UnknownKind`. `CSV.generate(write_headers: true, row_sep: "\r\n")`로 헤더+행을 만들고 앞에 `"\uFEFF"`를 붙여 반환. 시각 표기는 KST(`strftime("%Y-%m-%d %H:%M")`), 날짜는 `%Y-%m-%d`. 연관은 `includes`로 미리 불러 N+1을 피한다. 정렬은 최신순(`order(id: :desc)`).
- `invoices` (청구): `Invoice.where(user_id: user.id).includes(:client, :payments)` — 열: 청구번호(`issue_number`, 없으면 "") / 상태(`invoice.overdue? ? "연체" : Invoice.status_label(invoice.status)`) / 거래처명 / 발행일(`issued_at`의 날짜, 없으면 "") / 만기일(`due_on`) / 공급가액(`subtotal`) / 부가세(`tax_amount`) / 원천징수액(`withholding_amount`) / 청구 총액(`total_amount`) / 입금 합계(`payments.sum(:amount)`) / 잔액(`remaining_amount`)
- `payments` (입금): `Payment.joins(:invoice).where(invoices: { user_id: user.id }).includes(invoice: :client)` — 열: 입금일(`paid_on`) / 청구번호 / 거래처명 / 금액 / 비고(`note`) / 기록일(`created_at`)
- `message_logs` (발송): `MessageLog.where(user_id: user.id).includes(invoice: :client)` — 열: 예정 일시(`scheduled_at`, 없으면 "") / 발송 일시(`sent_at`, 없으면 "") / 청구번호(없으면 "") / 거래처명(없으면 "") / 안내 종류(`MessageLog.template_label`) / 수신 대상(`RECIPIENT_ROLE_LABELS`) / 경로(`ORIGIN_LABELS`) / 결과(`STATUS_LABELS`) / 사유(skipped → `MessageLog.skip_reason_label(error_code)`, failed → `"발송 실패(#{error_code})"`, 그 외 "")
- 컨트롤러 10줄 이내, 폼·뷰에서 쿼리 금지 규칙 준수.

### 2. 컨트롤러 `app/controllers/app/exports_controller.rb`
```ruby
module App
  # SEC-4 — 데이터 내보내기(회원별 CSV): GET /app/exports/invoices.csv·payments.csv·message_logs.csv
  class ExportsController < App::BaseController
    def show
      kind = params.expect(:kind)
      csv = Exports::CsvService.call(user: Current.user, kind: kind)
      send_data csv, filename: "badeuldon-#{kind}-#{Date.current.strftime('%Y%m%d')}.csv",
                type: "text/csv; charset=utf-8", disposition: "attachment"
    rescue Exports::CsvService::UnknownKind
      head :not_found
    end
  end
end
```
(`App::BaseController` 상속 — 인증·프로필 완료 가드·`/app` noindex는 기존 공통 그대로 적용된다. 새 가드 추가 금지.)

### 3. 화면
- `app/views/app/profiles/_data_export.html.erb`(신규): `<section aria-labelledby="data-export" class="mt-6 rounded-2xl border border-stone-200 bg-white p-5 shadow-sm sm:p-6">` — 제목 "데이터 내보내기", 설명 "청구·입금·발송 이력을 CSV 파일로 내려받을 수 있습니다. 엑셀에서 바로 열리며 내 계정의 기록만 포함됩니다.", 링크 3종(버튼 모양·기존 프로필 화면 버튼 클래스 문법): "청구 내역 CSV"(`export_path(:invoices, format: "csv")`)·"입금 내역 CSV"(`:payments`)·"발송 이력 CSV"(`:message_logs`). 경로는 반드시 헬퍼.
- `app/views/app/profiles/edit.html.erb`: 168행(`<%= render "app/shared/noti_digest_setting", user: @user %>`) 바로 뒤에 `<%= render "data_export" %>` 1줄(회원 탈퇴 섹션 위).
- `app/views/landing/_all_features.html.erb` 63~66행 "데이터 내보내기" 카드: `badge: "예정"` → `badge: nil`, detail의 "준비 중인 기능입니다." → "프로필 설정 화면에서 내려받을 수 있습니다."(나머지 문구 그대로).

## Rule ID·PRD 범위(이 행만 읽기)
SEC-3(262행)·SEC-4(263행)·SURF-3(333행).

## 검증(자기 파일 범위만)
- `bin/rubocop app/controllers/app/exports_controller.rb app/services/exports/csv_service.rb` 0건, `bin/rails zeitwerk:check`
- `bin/rails routes -g exports`
- ERB 구문 3파일(`ruby -e 'require "erb"; ERB.new(File.read(ARGV[0]), trim_mode: "-").src; puts "erb ok"' <파일>`).
- 임시 테스트 없이 동작 확인: `bin/rails runner`로 **저장 없이** `Exports::CsvService.call(user: User.first, kind: "invoices")` 등 3종의 첫 줄(헤더)과 행 수만 출력해 본다(개발 DB, 외부 API 호출 없음).
- `bin/rails test test/controllers/landing_controller_test.rb`(배지 단언 1건은 예상 실패로 기록).
