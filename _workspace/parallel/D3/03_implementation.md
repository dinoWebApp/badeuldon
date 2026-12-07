# D3 — 모바일 메뉴·회원 표(§7 32·35) 구현 결과

## 변경 파일
- `app/views/layouts/app.html.erb` — 드로어 머리글 `justify-between` + 닫기 버튼(44px, `lg:hidden`, `sidebar#close`), 컨테이너에 `data-action="keydown.escape->sidebar#close"` 추가(DESIGN-6)
- `app/views/app/invoices/_table.html.erb` — 표 div에 `hidden md:block`, 이후 `md:hidden` 카드 목록(`ul[aria-label="청구서 목록"]`) 추가. 표 마크업·헬퍼 호출 변경 없음
- `app/views/app/invoices/show.html.erb` — 품목 표 감싸는 div `hidden sm:block`, 이후 `sm:hidden` 카드 목록(항목명/수량×단가/금액, 452~491행 구간). 309~347행 안내 버튼 구간 미건드림
- `app/views/app/reports/show.html.erb` — 거래처별 지연 리포트·신고 주기 집계표 각 div `hidden md:block` + `md:hidden` 카드 목록. 연체 수치 주황 강조·`delay_days_classes`·`display_delay_days`·`tax_period_title` 기존 헬퍼 재사용
- `app/javascript/controllers/sidebar_controller.js` — `close`가 이미 존재해 **수정 없음**

## Rule ID 매핑
- DESIGN-6(PRD 389행): 드로어 닫기 버튼·Escape 키·회원 표 카드형 전환(sm/md 중단점)·터치 타깃 44px
- DESIGN-4(PRD 387행): 정보 밀도 유지 — 넓은 화면 기존 표 그대로, 좁은 화면만 카드 목록

## 검증
- ERB 구문 4파일: 4/4 통과
- `bin/rails runner 'puts "ok"'`: 통과(JS 미변경 → zeitwerk/rubocop·JS 테스트 대상 없음)
- 컨트롤러 스코프 테스트: 67 runs, 472 assertions, 1 failure, 1 error
- 시스템 테스트 `app_invoice_reminders_test.rb`: 8 runs, 0 failures

## 예상 실패(수정하지 않음 — Tester 전담)
- `test/controllers/app/invoices_controller_test.rb:573` `test_목록_상태_뱃지는...` — 카드 목록이 숨김 DOM에 뱃지를 추가해 `span.bg-orange-50` 카운트 2→4. 뷰 의도된 동작(반응형 중복 렌더링), 테스트 셀렉터에 가시성 범위(`div:not(.hidden) ...` 등) 필요
- `test/controllers/app/dashboards_controller_test.rb:18` `test_프로필_미완료...` — `export_path` 미정의(`app/views/app/profiles/_data_export.html.erb:9`). D3 소유 밖 — 다른 태스드(profiles) 미완성 변경에 의한 오염, 무관

## 메모
- 카드 목록은 모두 표가 쓰던 동일 지역/인스턴스 변수·헬퍼만 소비(뷰 쿼리 없음), 표의 내부 마크업은 감싸는 div 클래스만 변경
- 영업·관리자 화면 표는 미수정(좌우 스크롤 유지 — 승인안)

## 리뷰 반영 1건(품목 표 시작 태그 중복 제거)
- `app/views/app/invoices/show.html.erb` 457행의 중복 `<table>` 시작 태그 1줄 삭제(D3 BLOCKER 해소, DESIGN-6).
- 검증: 인접 중복 줄 0건, `invoices_controller_test` 42 runs / 1 failure(예상된 목록 뱃지 단언만, Tester 갱신 대상).

## 테스트에서 발견·수정 1건(Escape 키 필터 `esc`·`@document`)
- `app/views/layouts/app.html.erb` 11행: `keydown.escape` → `keydown.esc@document`(Stimulus 3.2.4는 `escape` 필터 미지원으로 핸들러 미실행), 10행 주석 갱신.
- 검증: `test/system/app_mobile_layout_test.rb` 4 runs / 0 failures(Escape 회귀 포함), 인접 중복 줄 0건.
