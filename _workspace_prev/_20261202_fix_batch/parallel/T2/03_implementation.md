# T2 구현 보고 — 뷰어·열람·청구 상세

배치: 런칭 테스트 결함 일괄 수정(병렬·절약 모드).
근거: `_workspace/parallel/T2/spec.md`, `_workspace/01_plan.md`, `PRD.md` Q36.
관련 Rule ID: SHARE-3, SHARE-4, INV-4, INV-5, INV-6, PROMISE-3, VIEW-1, VIEW-3, VIEW-7, DASH-2, PLAN-1, REM-6, REM-8.

---

## 1. 변경 파일 목록 (전부 T2 소유권 화이트리스트 내)

### 프로덕션 코드 (11개)
- `/Users/gimgeonjun/products/badeuldon/app/models/view_event.rb`
- `/Users/gimgeonjun/products/badeuldon/app/services/view_events/track_service.rb`
- `/Users/gimgeonjun/products/badeuldon/app/controllers/viewer_controller.rb`
- `/Users/gimgeonjun/products/badeuldon/app/javascript/controllers/viewer_beacon_controller.js`
- `/Users/gimgeonjun/products/badeuldon/app/views/layouts/viewer.html.erb`
- `/Users/gimgeonjun/products/badeuldon/app/views/viewer/show.html.erb`
- `/Users/gimgeonjun/products/badeuldon/app/queries/dashboards/unviewed_idle_query.rb`
- `/Users/gimgeonjun/products/badeuldon/app/helpers/app/promises_helper.rb`
- `/Users/gimgeonjun/products/badeuldon/app/helpers/app/invoices_helper.rb`
- `/Users/gimgeonjun/products/badeuldon/app/controllers/app/invoices_controller.rb`
- `/Users/gimgeonjun/products/badeuldon/app/views/app/invoices/show.html.erb`

### 테스트 코드 (8개 — 기존 6개 수정, 신규 2개)
- `/Users/gimgeonjun/products/badeuldon/test/services/view_events/track_service_test.rb`
- `/Users/gimgeonjun/products/badeuldon/test/services/view_events/track_service_hardening_test.rb`
- `/Users/gimgeonjun/products/badeuldon/test/controllers/viewer_controller_test.rb`
- `/Users/gimgeonjun/products/badeuldon/test/queries/dashboards/unviewed_idle_query_test.rb`
- `/Users/gimgeonjun/products/badeuldon/test/helpers/app/promises_helper_test.rb` (신규)
- `/Users/gimgeonjun/products/badeuldon/test/helpers/app/invoices_helper_test.rb` (신규)
- `/Users/gimgeonjun/products/badeuldon/test/controllers/app/invoices_controller_test.rb`
- `/Users/gimgeonjun/products/badeuldon/test/controllers/app/invoices_reminders_test.rb`

---

## 2. 항목별 변경 요약 및 Rule ID 매핑

### ① 열람 기록 JS 비콘 + 봇 UA 보강 (Q36 · SHARE-3 · SHARE-4 · §7 75)
- `app/models/view_event.rb`: `BOT_UA_PATTERN`에 `XrayLinkScanner`, `scanner`, `link-?preview`, `preview`, `fetch`, `monitor`, `headless(?!chrome)`, `bots?(?![a-z])`, `kakaotalk-scrap`, `line-poker`를 추가했다. `HeadlessChrome`과 일반/인앱 브라우저(`KAKAOTALK`)는 오탐되지 않도록 제외를 유지했고 `bot?`에서 `sanitize_user_agent`를 거치게 했다.
- `app/controllers/viewer_controller.rb`: `show`에서 `ViewEvents::TrackService` 호출을 제거해 서버 GET 프리페치로 거짓 열람이 기록되지 않게 했다. `record_view` 액션을 추가하고 `allow_unauthenticated_access`·`before_action :set_invoice`에 등록했으며, `TrackService` 호출 후 `head :ok`를 응답한다. 무효/만료 토큰의 `record_view` 요청은 JSON `Accept`에서도 템플릿 오류 없이 `head :not_found`(404)로 수렴한다.
- `app/views/viewer/show.html.erb` & `app/javascript/controllers/viewer_beacon_controller.js`: `show.html.erb` 최상단 `<header>`에 `data-controller="viewer-beacon"`과 `data-viewer-beacon-url-value="<%= viewer_view_path(@invoice.token) %>"`를 부착했다(`expired`·완료 화면에는 미부착). Stimulus 컨트롤러는 Turbo 프리뷰(`data-turbo-preview`)를 건너뛰고 페이지 로드 뒤 1회만 `POST`(`credentials: "same-origin"`, `X-CSRF-Token`, `Accept: "application/json"`)를 전송하며 오류는 조용히 무시한다.

### ② 첫 열람 판정을 이력 기준으로 (Q36 · SHARE-4 · INV-4 · §7 24)
- `app/services/view_events/track_service.rb`: `first = @invoice.view_events.none?`를 기준으로 `first_viewed = first`로 알림 조건을 변경해 부분입금·연체 등 `issued` 이외 상태의 첫 열람에서도 `noti_opened`가 정상 인큐되도록 했다. 상태 전이(`@invoice.mark_viewed!`)는 `first && @invoice.issued?`일 때만 별도 수행한다.

### ③ 미열람 카드에 연체 포함 (DASH-2 · Q36 · §7 36)
- `app/queries/dashboards/unviewed_idle_query.rb`: 대상 상태를 `status: %i[ issued overdue ]`로 넓히고 `where.not(id: ViewEvent.select(:invoice_id))`로 열람 이력 0건 기준으로 판정한다(부분입금·약속 대기 제외, `idle_days` 산정·정렬 유지).

### ④ BLOCKER — refusal 라벨 및 500 해소 (VIEW-7 · PROMISE-1 · §7 67)
- `app/helpers/app/promises_helper.rb`: `KIND_LABELS`에 `"refusal" => "추가 안내 수신 거부"`를 추가하고, 미등록 kind가 들어와도 `KeyError`(500) 대신 `kind.humanize`로 폴백하도록 방어했다.
- `app/views/app/invoices/show.html.erb`: 응답·약속 이력 목록에서 `promise.refusal?` 행은 `"거부 접수 · YYYY-MM-DD HH:MM"`으로 표기한다.

### ⑤ 뷰어 화면 개선 (VIEW-1 · VIEW-3 · VIEW-7 · DESIGN-6 · §7 33·34·68·30)
- §7 33 (`app/views/layouts/viewer.html.erb`, `app/views/viewer/show.html.erb`): 뷰어 레이아웃 `<head>`에 `input[type="date"], input[type="datetime-local"] { -webkit-appearance: none; appearance: none; min-width: 0; max-width: 100%; }` CSS를 추가하고 `date_field`에도 `min-w-0 max-w-full appearance-none` 클래스를 보강했다.
- §7 34 (`app/views/viewer/show.html.erb`): 품목 표에서 `min-w-[420px]`를 제거하고 `수량`·`단가` 열에 `hidden sm:table-cell`을 적용, `금액` 열에 `whitespace-nowrap`을 부여해 폰 폭에서 금액 열이 항상 화면 안에 보이고 데스크톱(`sm` 이상)은 기존 4열을 유지하게 했다.
- §7 68 (`app/views/viewer/show.html.erb`): `@invoice.client.refused?`이면 「추가 안내 수신 거부」 펼침·버튼 대신 `"이미 추가 안내 수신을 거부하셨습니다. 청구서 확인과 입금은 그대로 가능합니다."` 안내만 표시한다.
- §7 30 (`app/views/viewer/show.html.erb`): 「추가 안내 수신 거부」 `<summary>`에 `flex min-h-11 w-full items-center justify-center`를 적용해 요약과 접수 버튼 모두 터치 영역 44px 이상을 확보했다.

### ⑥ 회원 청구 상세 개선 (REM-6 · REM-8 · PROMISE-3 · INV-6 · PLAN-1 · §7 27·25·44·45)
- §7 27 (`app/helpers/app/invoices_helper.rb`, `app/views/app/invoices/show.html.erb`): `message_log_same_number_rate_limited?`, `message_log_failure_message`, `message_log_retryable?` 헬퍼를 추가했다. `HTTP_400` + `"동일 수신번호"` 실패 행은 솔라피 원문 대신 `"같은 번호로 간 안내가 많아 잠시 거부되었습니다. 잠시 뒤 다시 보내 주세요."`를 표시하고, 활성 미수 청구의 채무자 향 단계(상한·보류·수신거부·nil 템플릿 제외)일 때 기존 `remind_app_invoice_path`를 재사용하는 「다시 보내기」 버튼을 노출한다.
- §7 25 (`app/helpers/app/invoices_helper.rb`, `app/views/app/invoices/show.html.erb`): `promise_track_schedule_notice(@promises)` 헬퍼가 컨트롤러에서 이미 적재한 `@promises` 배열을 순회해(뷰 쿼리 없음) 최신 약속(`this_week`·`date_selected`) 기준 `"다음 안내: 약속일 전날 안내(YYYY-MM-DD) · 약속일 다음 날 재요청(YYYY-MM-DD)"`을 활성 미수 청구의 「자동 안내 현황」에 표시한다(보류·종결·상한·수신거부 문구 유지).
- §7 44 (`app/views/app/invoices/show.html.erb`): 무효 청구(`@invoice.voided?`)는 종결 안내 대신 `"무효 처리된 청구서입니다 — 자동 안내가 중단되었습니다."`를 표시하고 「안내 다시 보내기」 권유 문구·버튼을 노출하지 않는다.
- §7 45 (`app/controllers/app/invoices_controller.rb`, `app/views/app/invoices/show.html.erb`): `render_issue_failure`에서 오류 문구(`@issue_error_message`)와 플랜 한도 여부(`@issue_limit_error`)를 먼저 캡처한 뒤 `@invoice.reload`로 초안 상태를 복원해 렌더한다. 기존 `#alert` 플래시 문구는 그대로 유지하며 발행 카드 안 오류 안내 옆에 「요금제 보기」(`app_billing_path`) 링크를 표시한다.

---

## 3. 검증 결과

- 소유 테스트 + JS importmap 가드:
  ```bash
  bin/rails test test/services/view_events/track_service_test.rb \
    test/services/view_events/track_service_hardening_test.rb \
    test/controllers/viewer_controller_test.rb \
    test/queries/dashboards/unviewed_idle_query_test.rb \
    test/helpers/app/promises_helper_test.rb \
    test/helpers/app/invoices_helper_test.rb \
    test/controllers/app/invoices_controller_test.rb \
    test/controllers/app/invoices_reminders_test.rb \
    test/controllers/app/invoices_legal_referral_banner_test.rb \
    test/integration/javascript_importmap_test.rb
  ```
  결과: **151 runs, 1,039 assertions, 0 failures, 0 errors, 0 skips**.
  - 참고: `test/controllers/app/invoices_reminders_test.rb:301, 328`은 병렬 T1의 `DispatchService` 비동기 enqueue 변경으로 인해 `perform_enqueued_jobs(only: Reminders::DeliverJob)`로 감싸 동기/비동기 양쪽에서 통과하도록 보강했다.
- RuboCop(변경 Ruby 파일 15개): **15 files inspected, no offenses detected**.
- Zeitwerk: `bin/rails zeitwerk:check` — **All is good!**
- 들여쓰기(탭 0건)·`raw`/`html_safe` 미사용·JS 상대 경로 import 미사용 확인 완료.

---

## 4. 시스템 테스트 영향 목록 (`test/system/*` — 미수정, 3-S 통합 단계 반영 대상)

1. **`test/system/viewer_refusal_test.rb:42` (수정 필요)**
   - 기존 단언: `mark_refused(invoice.client)` 뒤 `visit viewer_path(invoice.token)`에서 `assert_text "추가 안내 수신 거부"`를 기대한다.
   - §7 68 변경으로 이미 거부된 거래처 뷰어는 거부 버튼·펼침 대신 `"이미 추가 안내 수신을 거부하셨습니다. 청구서 확인과 입금은 그대로 가능합니다."` 안내만 표시한다.
   - 조치안: 해당 줄을 완료 안내 문구 단언 + `assert_no_button "수신 거부 접수하기"`로 교체.
2. **`test/system/viewer_refusal_test.rb` (추가 권장 — §7 67 BLOCKER E2E)**
   - 뷰어에서 수신 거부 접수 → 회원 로그인 → `/app/invoices/:id` 200 렌더 및 `"추가 안내 수신 거부"`·`"거부 접수 · …"` 표시 확인 E2E 추가 권장.
3. **`test/system/viewer_test.rb` / `test/system/viewer_promise_test.rb` (영향 없음)**
   - 두 파일 모두 `ViewEvent` 생성이나 `viewed` 전이를 GET만으로 단언하지 않는다(`viewer_test.rb`는 화면 표시·계좌 복사·앵커 0개만 검증, `viewer_promise_test.rb`는 `promised?`만 단언). 브라우저에서 `viewer_beacon_controller.js`가 자동 로드되며 `HeadlessChrome`은 `BOT_UA_PATTERN`에서 제외되어 있어 정상 동작한다.
   - `test/system/javascript_controllers_load_test.rb`: `viewer_beacon_controller.js`가 `@hotwired/stimulus`만 import하므로 정상 로드 통과 예상.
4. **`test/system/app_invoice_reminders_test.rb` / `test/system/app_dashboard_actions_test.rb` (영향 없음)**
   - 약속이 있는 청구나 무효 청구를 단언하는 케이스가 없어 기존 시스템 테스트와 충돌하지 않는다.

---

## 5. 확인 필요 사항 (3-S 통합 / 타 태스크 인계)

1. **`test/controllers/app/dashboards_actions_test.rb:188` (T5/3-S 수정 필요 — 화이트리스트 밖이라 미수정)**
   - `UnviewedIdleQuery`가 `overdue` 상태 미열람 청구를 포함하게 되면서 `delta` 픽스처의 `delta_overdue`(미열람, `issued_at: 2026-08-01`)가 집계에 추가된다.
   - 현재 실측 결과: `assert_select "span", text: "미열람", count: 3` → **Actual: 4** (신규 1 + `delta_issued` + `delta_due_soon` + `delta_overdue`). 3-S 통합(또는 T5)에서 `count: 4` 및 주석 갱신 필요.
2. **Tailwind CSS 리빌드 (`bin/rails tailwindcss:build`)**
   - `app/views/viewer/show.html.erb`에 추가한 `sm:table-cell` 클래스는 현재 커밋된 `app/assets/builds/tailwind.css`에 아직 컴파일되지 않았다(`hidden`, `whitespace-nowrap`, `min-h-11`, `min-w-0`, `max-w-full`, `appearance-none`은 기존 존재). 3-S 통합 단계(또는 배포 `assets:precompile`)에서 `bin/rails tailwindcss:build` 실행이 필요하다.
3. **iOS 실기 QA (배포 후)**
   - §7 33(날짜 입력란 돌출), §7 34(모바일 품목 표 금액 열 가시성), §7 75(실제 카카오톡 인앱에서 `POST /b/:token/view` 비콘 정상 기록 및 솔라피 스캐너 미기록)은 배포 뒤 iPhone 카카오톡 인앱·Safari에서 최종 확인이 필요하다.
