# TB — 테스트 지시서(내보내기·무료 도구·랜딩·라벨: T0·B·D1 + 랜딩 D2분) · tester-lite · 7-P

## Pipeline: Parallel · 소유권(이 테스트 파일들만 생성·수정)
`test/controllers/app/exports_controller_test.rb`(신규), `test/services/exports/csv_service_test.rb`(신규),
`test/system/app_data_export_test.rb`(신규), `test/services/tools/reminder_text_library_test.rb`,
`test/services/tools/tax_calculator_service_test.rb`, `test/controllers/tools_controller_test.rb`,
`test/controllers/landing_controller_test.rb`, `test/helpers/app/reminders_helper_test.rb`(또는 `test/helpers`의 해당 파일),
`test/models/message_log_test.rb`, `test/models/invoice_test.rb`

**앱 코드(app/**)는 수정하지 않는다** — 결함을 발견하면 `BUG` 항목으로 보고한다(수정은 오케스트레이터가 위임).
**다른 Tester(TA·TC)와 겹치지 않는다** — 목록 밖 테스트 파일은 손대지 않는다(특히 `reminders/send_service_test.rb`·`promises`·`payments`·`billings`·`admin/orders`·시스템 `app_mobile*`).

## 공통 제약
- git 명령으로 워크트리 파일을 쓰거나 되돌리지 않는다. 문서·`.zcode/progress.json`·`config/credentials.yml.enc` 수정 금지.
- 외부 API(솔라피·메일·포트원) 실호출 금지 — 이 지시서의 범위에는 발송 경로가 없다(인큐 단언·stub이 필요하면 기존 `with_solapi_client`만).
- 전역 카운트 단언 금지(자기가 만든 레코드 스코프로만). 픽스처 고정 미래 날짜 금지. 시스템 테스트의 `evaluate_script`는 **한 줄로만** 쓴다(여러 줄이면 첫 줄에서 끝난다).
- 자기 테스트 파일만 실행(전체 `bin/rails test` 금지). 로그는 건수와 실패 스택 30~50줄만. 같은 오류 2회 연속 실패 시 `BLOCKED`.
- 보고: `_workspace/parallel/TB/07_test_report.md` — 추가·갱신한 테스트 수, 파일별 runs/failures, BUG 목록.

## 1. 기존 단언 갱신
- `test/controllers/landing_controller_test.rb:34` — 보조 CTA가 `a[href="#how-it-works"]`(작동 방식 보기)로 바뀌었고 `disabled` 버튼이 없다(§7 1·LP-1). 같은 파일 409~418행 — "예정" 배지 0건, "데이터 내보내기" 카드에 배지 없음·상세 문구에 "프로필 설정 화면에서 내려받을 수 있습니다"(§7 16·SEC-4). 같은 파일에 작동 방식 섹션 `section#how-it-works` 존재 단언 추가.
- `test/services/tools/reminder_text_library_test.rb`·`tax_calculator_service_test.rb`·`tools_controller_test.rb` — 실행해 보고 옛 문구·`net_amount`(화면 강조 값이 `received_amount`로 바뀜)·`data-role` 단언을 새 기준으로 고친다.

## 2. 새로 추가할 테스트
### SEC-4 — 데이터 내보내기 CSV (`exports_controller_test`·`csv_service_test`)
1. 로그인 회원 `GET /app/exports/invoices.csv` → 200·`text/csv`·본문이 UTF-8 BOM(`\uFEFF`)로 시작·첫 줄 헤더. 본인 청구번호는 포함, **다른 회원의 청구번호는 미포함**(소유권 격리). `payments.csv`·`message_logs.csv`도 같은 격리 확인.
2. `message_logs.csv`에 수신 전화번호·`provider_message_id`·변수값이 나오지 않는다(전화번호를 넣은 발송 이력을 만들어 본문 미포함 단언). skipped → 한국어 사유, failed → "발송 실패(코드)", sent → 빈 사유.
3. 열 값: 청구 행은 청구번호·상태(연체·수금 완료 등 `Invoice.status_label`)·날짜(`%Y-%m-%d`)·금액·잔액. 발송 이력의 일시는 KST `%Y-%m-%d %H:%M`. 행 순서는 **최신순(id 내림차순)** — 각 종에서 가장 최근 레코드가 첫 데이터 행인지 단언한다(리뷰에서 정렬이 무시되던 결함을 수정했다: `find_each(order: :desc)`). 청구 행의 "입금 합계"는 그 청구의 입금 합계와 같다(입금 2건 이상인 청구로 확인).
3-1. (동작 기록) 거래처명·비고가 `=`·`+`·`-`·`@`로 시작해도 **가공 없이 그대로** 출력된다 — 내보내기 열은 회원 본인 입력값뿐이라 수식 주입 대응(선행 `'`)은 하지 않기로 판정했다. 이 동작을 고정하는 단언 1건을 남긴다.
4. 알 수 없는 kind(`GET /app/exports/nope.csv`) → 404. 비로그인 → 인증 가드로 리다이렉트. 프로필 미완료 회원 → 프로필 설정으로 리다이렉트(기존 가드).
5. `Exports::CsvService.call`에 KINDS 밖 kind → `UnknownKind`.
6. 시스템: 프로필 설정 화면에 "청구 내역 CSV"·"입금 내역 CSV"·"발송 이력 CSV" 링크 3종이 각각 `/app/exports/invoices.csv` 등을 가리킨다(클릭하지 말고 `href` 단언 — 다운로드).
### LP-11 — 무료 도구 (§7 2·§7 5)
7. 문구 생성기: 4톤 × (전부 비움 / 전부 입력 / 일부 입력) 문장이 자연스럽다 — 단언 예: 빈 값일 때 "담당자님"·"금액"·"앞서 안내드린"이 들어가고 조사가 어긋나는 "가 아직"(빈 금액 뒤 "가")·"접어봅니다"가 없다. 토큰 8종이 전부 치환된다(본문에 `{`가 남지 않는다). 입력값일 때 "가나디자인 담당자님"·"1,000,000원"·"12월 1일 만기의" 포함.
8. 계산기 서비스: 부가세 포함 1,000,000원 → 공급가액 909,091·부가세 90,909·청구 총액 1,000,000·원천징수 30,000·`received_amount` 970,000·`net_amount` 879,091. 미포함 1,000,000원 → 1,000,000·100,000·1,100,000·33,000·1,067,000·967,000.
9. 계산기 화면: 결과에 "청구 총액"·"실수령액"(1,067,000원)·보조 줄 "부가세 제외 공급가액 기준 순액"(967,000원)과 `data-role="total"`·`net`·`net-supply` 요소가 있다.
### T0 라벨 단일 출처
10. `MessageLog.template_label`·`skip_reason_label`·`STATUS_LABELS`·`RECIPIENT_ROLE_LABELS`·`ORIGIN_LABELS`의 대표값과 미지 키 폴백(원문). `Invoice.status_label` 8종과 폴백. 헬퍼(`message_template_label`·`message_log_status_badge`·`invoice_status_badge`)의 출력이 상수와 같다.
