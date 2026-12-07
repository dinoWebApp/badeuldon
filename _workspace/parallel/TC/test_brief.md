# TC — 테스트 지시서(요금제 안내·환불 확인창·모바일 레이아웃: D2·D3) · tester-lite · 7-P

## Pipeline: Parallel · 소유권(이 테스트 파일들만 생성·수정)
`test/helpers/app/billings_helper_test.rb`(또는 `plan_status_description`을 시험하는 기존 파일), `test/controllers/app/subscriptions_controller_test.rb`,
`test/services/orders/refund_service_test.rb`(또는 환불 서비스 기존 테스트 파일), `test/controllers/admin/orders*_test.rb`(기존 파일),
`test/system/app_mobile_layout_test.rb`(신규), `test/controllers/app/reports_controller_test.rb`, `test/controllers/app/invoices_controller_test.rb`

**앱 코드(app/**)는 수정하지 않는다** — 결함을 발견하면 `BUG` 항목으로 보고한다(수정은 오케스트레이터가 위임).
**다른 Tester(TA·TB)와 겹치지 않는다** — 목록 밖 테스트 파일은 손대지 않는다(특히 `landing_controller_test.rb`·`invoices_reminders_test.rb`·`app_invoice_reminders_test.rb`·`exports`·`tools`·`send_service_test.rb`).

## 공통 제약
- git 명령으로 워크트리 파일을 쓰거나 되돌리지 않는다. 문서·`.zcode/progress.json`·`config/credentials.yml.enc` 수정 금지.
- **포트원·솔라피 실호출 금지** — 환불 서비스 테스트는 기존 stub(`with_portone_client`·`FakePortoneClient` 등 `test/test_helpers/portone_stubbing.rb`)과 인큐 단언만 쓴다. `pass_in_use?`는 순수 조회라 stub 없이 가능.
- 전역 카운트 단언 금지. 픽스처 고정 미래 날짜 금지. 시스템 테스트의 `evaluate_script`는 **한 줄로만**.
- 자기 테스트 파일만 실행(전체 `bin/rails test` 금지). 로그는 건수와 실패 스택 30~50줄만. 같은 오류 2회 연속 실패 시 `BLOCKED`.
- 보고: `_workspace/parallel/TC/07_test_report.md` — 추가·갱신한 테스트 수, 파일별 runs/failures, BUG 목록. 랜딩 보조 CTA·"예정" 배지 단언은 TB 담당(여기서 손대지 않음).

## 1. 기존 단언 갱신
- 요금제 안내 문구(`plan_status_description` 해지 분기)·해지 플래시·환불 확인창 문구가 바뀌었다 — 실행해 보고 어긋나는 단언을 새 기준으로 고친다(이유 한 줄씩 보고).
- `test/controllers/app/invoices_controller_test.rb:573·581` 부근(목록 상태 뱃지) — 청구 목록이 표(`hidden md:block`)와 카드 목록(`md:hidden`) 두 벌로 렌더되어 `span.bg-orange-50` 개수 단언이 2 → 4로 바뀌었다(의도된 중복). 표 영역(`table`)으로 셀렉터 범위를 좁혀 표 기준 개수를 유지한다 — 카드 목록 단언은 아래 6번에서 따로 추가. 전역 `assert_select "span.bg-orange-50", count: N`을 4로 바꾸는 방식은 쓰지 않는다.
- 시스템 테스트는 빌드된 CSS(`app/assets/builds/tailwind.css`, git 제외)를 쓴다 — 새 클래스는 16:27에 재빌드되어 있다. 가시성 단언이 `hidden` 클래스와 어긋나면 `bin/rails tailwindcss:build`를 한 번만 다시 실행해 본다.

## 2. 새로 추가할 테스트
### PLAN-5 — 해지 안내 강등 시점 (§7 80)
1. 해지(cancelled) 구독의 상태 설명에 "까지 Plus로 이용할 수 있습니다"와 "Free 전환은 그 다음 날 오전에 자동으로 처리됩니다"가 들어간다(기간 종료 시각 표기 유지). 나머지 분기(trialing·active·expired) 문구는 기존 그대로.
2. 해지 성공 플래시에 "결제 기간 종료 다음 날 오전에 Free로 전환됩니다".
### Q35·ADMIN-11 — 차단 대상 환불 확인창 (§7 86)
3. `Orders::RefundService.pass_in_use?(order)`: 1건 이상 사용한 수금 패스 주문 → true / 미사용 패스 → false / 패스 없는 주문·다른 품목 주문 → false.
4. 관리자 주문 상세(owner): 사용한 패스 주문 → 확인창 문구가 "이 주문은 이미 사용한 수금 패스가 있어 환불할 수 없습니다(잔여 N건)"로 시작하고 실행 버튼이 `disabled`. 미사용 패스 주문 → 기존 문구("환불을 실행할까요? …")·버튼 활성. 기존 동작(차단된 실행 → 422·감사 `order_refund_blocked`)은 기존 테스트 유지.
### DESIGN-6 — 모바일 드로어 닫기 (§7 32) — 시스템
5. 뷰포트 390×844에서 「메뉴 열기」 클릭 → 드로어 보임·`aria-expanded="true"` → 「메뉴 닫기」 버튼으로 닫힘(드로어 `hidden`·`aria-expanded="false"`). `Escape` 키로도 닫힘. 데스크톱 폭(1280)에서는 닫기 버튼이 보이지 않는다(`lg:hidden`).
### DESIGN-6 — 회원 표 카드형 (§7 35) — 시스템·컨트롤러
6. 청구 목록(`/app/invoices`): 표 영역(`hidden md:block`)과 카드 목록(`md:hidden`)이 같은 청구번호를 모두 담고, 카드 링크가 `/app/invoices/:id`를 가리킨다. 카드에 거래처명·금액·만기일·상태 배지가 있다.
7. 청구 상세 품목: 표(`hidden sm:block`)와 카드(`sm:hidden`) 공존 — 품목명·수량·단가·금액이 카드에 있다. **품목 섹션 안의 `table` 요소가 정확히 1개**라고 단언한다(시작 태그가 중복돼 있던 결함이 리뷰에서 발견돼 수정됐다 — 재발 방지용 회귀 단언).
8. 리포트(`/app/report`): 거래처별 지연 리포트·신고 주기 집계표 각각 표와 카드 목록 공존(같은 행 제목이 양쪽에 있다).
9. 390px에서 `/app/invoices`·`/app/invoices/:id`·`/app/report`의 `document.documentElement.scrollWidth`가 뷰포트 폭을 넘지 않는다(가로 넘침 없음 — `evaluate_script` 한 줄: `return document.documentElement.scrollWidth <= window.innerWidth`). 1280px에서는 표가 보인다(`offsetWidth > 0`).
