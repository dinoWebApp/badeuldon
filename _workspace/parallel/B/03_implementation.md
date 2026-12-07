# B — 데이터 내보내기 CSV(§7 16·SEC-4) · 03_implementation

## 변경 파일 (화이트리스트 5건)
- `app/services/exports/csv_service.rb` (신규): `Exports::CsvService.call(user:, kind:)` → String. `KINDS = %w[invoices payments message_logs]`, 범위 밖이면 `Exports::UnknownKind` raise. `CSV.generate(write_headers: true, row_sep: "\r\n")` + 선두 `"\uFEFF"`(UTF-8 BOM). user_id 스코프 + `includes` N+1 방지 + `order(id: :desc)`. 시각 KST `%Y-%m-%d %H:%M`, 날짜 `%Y-%m-%d`. invoices(11열: 청구번호/상태[overdue? → "연체" · status_label]/거래처명/발행일/만기일/공급가액/부가세/원천징수액/총액/입금합계/잔액), payments(6열), message_logs(9열 — 전화번호·변수·접수번호·원문 오류 미포함, SEC-3). enum은 `.to_s`로 라벨 맵 조회, 사유는 skipped→`skip_reason_label` / failed→`"발송 실패(#{error_code})"`.
- `app/controllers/app/exports_controller.rb` (신규): `App::BaseController` 상속, `show` 액션 6줄(10줄 이내), `params.expect(:kind)`, `send_data` attachment, `rescue UnknownKind → head :not_found`. 새 가드 추가 없음.
- `app/views/app/profiles/_data_export.html.erb` (신규): 섹션(지정 클래스·aria-labelledby) + 설명 문구 + 버튼형 link_to 3종(`export_path(:invoices/:payments/:message_logs, format: "csv")` — 경로 헬퍼만 사용, 뷰 쿼리 없음, 기존 버튼 클래스 문법 재사용).
- `app/views/app/profiles/edit.html.erb`: 168행 noti_digest_setting render 바로 뒤에 `<%= render "data_export" %>` 1줄만 추가(회원 탈퇴 섹션 위).
- `app/views/landing/_all_features.html.erb` 63~66행: `badge: "예정" → nil`, detail "준비 중인 기능입니다." → "프로필 설정 화면에서 내려받을 수 있습니다."(나머지 문구 유지).

## Rule ID 매핑
- SEC-4(263행): CSV 내보내기 3종·회원별·UTF-8 BOM·프로필 화면 진입·랜딩 "예정" 배지 제거 — 전부 구현.
- SEC-3(262행): 발송 이력 최소 수집 — phone/variables/provider_message_id/error_message 미포함.
- SURF-3(333행): `/app` 경로이므로 기존 BaseController 공통 noindex 그대로 적용(추가 작업 없음).

## 검증 결과
- `bin/rubocop` (컨트롤러+서비스): **0건** (초기 6건 SpaceInsideArrayLiteralBrackets → `-a` 자동교정 후 0).
- `bin/rails zeitwerk:check`: 통과 ("Otherwise, all is good!").
- `bin/rails routes -g exports`: `app_export GET /app/exports/:kind(.:format)` 확인.
- ERB 구문 3파일: `erb ok` 3/3.
- `bin/rails runner` 동작 확인(저장 없음, 개발 DB): invoices 1행+헤더 / payments 1행+헤더 / message_logs 헤더만 — BOM `efbbbf` 확인, 헤더 문구 정상, UnknownKind raise 확인.
- `bin/rails test test/controllers/landing_controller_test.rb`: **39 runs, 1 failures, 0 errors**.

## 예상 실패 (수정하지 않음 — Tester 전담)
- `test/controllers/landing_controller_test.rb:409` — `test_all_features_배지는_예정_1종(데이터_내보내기)만_표기된다_(LP-16,_LP-12)`: 배지 "예정" 제거(SEC-4 구현 확정)로 인한 기대 실패. 배지 단언 1건만 실패.

## 재위임 1건(경로 헬퍼 `app_export_path` 정정)
- `_data_export.html.erb` 링크 3종 `export_path` → `app_export_path`(namespace :app 헬퍼 접두어). ERB ok, dashboards/profiles 컨트롤러 테스트 50 runs 0 failures.

## 리뷰 반영 2건(최신순 정렬·합계 N+1)
- 3빌더 `.order(id: :desc).find_each` → `.find_each(order: :desc)`(find_each 기본 PK ASC 커서가 DESC를 무시하는 문제 정정).
- `invoice.payments.sum(:amount)` → `sum(&:amount)`(includes된 연관 메모리 합계, 청구당 SUM SQL 제거).
- rubocop 0건 · 러너에서 발행 SQL 3종 모두 `ORDER BY id DESC` 확인(개발 DB 데이터가 각 1행이라 SQL 로그로 검증), 헤더·행 수 동일.

## 테스트에서 발견·수정 1건(rescue 상수 경로 — 404가 500이 되던 결함)
- `exports_controller.rb:9` `rescue Exports::CsvService::UnknownKind` → `rescue Exports::UnknownKind`(UnknownKind는 Exports 모듈 소속 — 잘못된 경로로 NameError, KINDS 밖 요청이 500). 부수: `message_log.rb:122` 주석을 코드 폴백 문구와 일치시켜 정정.
- rubocop 0건 · exports_controller_test + message_log_test: 25 runs, 0 failures, 0 errors(404 테스트 포함 통과).

## 메모
- MessageLog의 recipient_role·origin·status는 integer enum → 라벨 맵 조회 시 `.to_s` 변환 처리.
- Payment 스코프는 `Payment.joins(:invoice).where(invoices: { user_id: ... })`로 간접 소유 검증.
- 임시 테스트 파일·테스트 수정 없음. 커밋·푸시 없음.
