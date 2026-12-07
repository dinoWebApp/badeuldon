# TC 테스트 보고서 — 요금제 안내·환불 확인창·모바일 레이아웃(D2·D3) · tester-lite · 7-P

일시: 2026-12-07 · 실행: 자기 테스트 파일 7종만(전체 실행 금지 준수)

## 요약

- 추가·갱신 테스트: **갱신 4건, 신규 11건(테스트 메서드 기준)**
- 최종 결과: **143 runs, 1 failure, 0 errors** — 유일한 실패는 BUG-1(Escape 닫기 미동작) 검증 테스트
- RuboCop: 7파일 0위반
- 외부 API 실호출 0건(PortOne stub/FakePortOneClient만 사용), 전역 카운트 단언 없음, 픽스처 고정 미래 날짜 없음

## BUG 목록

### BUG-1 — 모바일 드로어 Escape 닫기 미동작 (DESIGN-6·§7 32) · 코드 버그
- `app/views/layouts/app.html.erb:11` 컨테이너에 `data-action="keydown.escape->sidebar#close"`가 선언돼 있으나 실제로 닫히지 않는다. 닫기 버튼 클릭(같은 `sidebar#close` 메서드)은 정상 동작.
- 검증 근거(시스템 테스트 디버깅, test/system/app_mobile_layout_test.rb의 Escape 단정 실패):
  1. 컨테이너에 keydown 리스너는 존재 — 버튼에서 발행한 KeyboardEvent(key: Escape, bubbles)가 컨테이너까지 버블됨(probe listener count 1).
  2. 그러나 컨트롤러 `close()`가 호출되지 않음(monkey-patch 카운터 0) — 물리 키(chromedriver actions send_keys, 닫기 버튼 focus)와 합성 이벤트 모두 동일.
  3. 브라우저 콘솔 에러 0건 · `window.Stimulus` 연결 정상(같은 컨트롤러의 isOpen/close 직접 호출은 동작).
- 실패 테스트: `test/system/app_mobile_layout_test.rb:46` — 수정 전제의 회귀 테스트로 남겨둠(Developer 수정 후 즉시 녹색).
- 영향: 390px 드로어에서 뒤로가기 등의 Escape 경로만 봉쇄(닫기 버튼·백드롭은 동작).

### BUG 목록 외: 없음(표·카드 이중 렌더·차단 확인창·PLAN-5 문구 모두 구현 정상)

## 파일별 결과

| 파일 | 조치 | runs/failures |
|---|---|---|
| `test/helpers/app/billings_helper_test.rb` | 신규(4 tests) — PLAN-5 해지 분기 문구·기존 분기 회귀 | 4/0 |
| `test/controllers/app/subscriptions_controller_test.rb` | 갱신 — 해지 플래시에 "결제 기간 종료 다음 날 오전에 Free로 전환됩니다" 단언 추가(PLAN-5) | 18/0 |
| `test/services/orders/refund_service_test.rb` | 신규 2 tests — `pass_in_use?` true(사용 9/10)·false(미사용/패스 없음/문서 주문) | 38/0 |
| `test/controllers/admin/orders_controller_test.rb` | 갱신·신규 — 아래 상세 | 20/0 |
| `test/controllers/app/reports_controller_test.rb` | 갱신 — 지연 리포트·신고 주기 카드 목록(aria-label) 단언 추가(DESIGN-6) | 3/0 |
| `test/controllers/app/invoices_controller_test.rb` | 갱신 — 상태 뱃지 단언을 `table` 스코프로 좁힘(아래 상세) | 42/0 |
| `test/system/app_mobile_layout_test.rb` | 신규(4 tests) — 드로어·카드형·가로 넘침·표 가시 | 4/1(BUG-1) |

## 기존 단언 갱신 사유(§1)

1. `invoices_controller_test.rb:581~588` — 목록이 표(`hidden md:block`)+카드(`md:hidden`) 두 벌 렌더로 `span.bg-orange-50` 2→4. 카드 목록 단언은 시스템 테스트에서 담당하므로 컨트롤러 단언은 `table span…`으로 스코프를 좁혀 표 기준 개수 유지(4로 늘리는 방식 미사용).
2. `admin/orders_controller_test.rb` "주문 상세 확인창…" 테스트 — 사용(8/10) 패스는 이제 차단 확인창이 렌더되므로 기존 문구 검증은 미사용(10/10) 패스로 좁힘(원래 검증 대상인 잔여·소요 기간 안내 유지).
3. 동일 파일에 §7 86 신규 2 tests — 차단 주문: 확인창 첫 문장 "이 주문은 이미 사용한 수금 패스가 있어 환불할 수 없습니다(잔여 7건). PG 취소 요청은 보내지 않습니다."·버튼 `disabled`. 미차단: "환불을 실행할까요?"·버튼 활성.

## 시스템 테스트 실행 노트

- 창 크기: `page.driver.browser.manage.window.size = Selenium::WebDriver::Dimension.new(390,844 / 1280,900)` — 정상 동작 확인.
- 390px에서 `md:block`/`sm:block` 표는 `display:none`이므로 표 존재는 `visible: false`(DOM), 데스크톱 가시는 `offsetWidth > 0`(evaluate_script 한 줄)으로 단언.
- 「메뉴 닫기」 버튼은 svg·aria-label만 있어 텍스트 매칭이 안 됨 — CSS 셀렉터 DOM 클릭으로 자극.
- 간헐 실패 없음(단독 3회 재실행 포함 동일 결과).
