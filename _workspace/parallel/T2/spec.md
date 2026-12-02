# T2 — 뷰어·열람·청구 상세 (절약 Developer 지시서)

배치: 런칭 테스트 결함 일괄 수정(병렬·절약). 계획 `_workspace/01_plan.md`, 결정 기록 `PRD.md` **Q36**(필독). 관련 Rule: SHARE-3·SHARE-4·INV-4·INV-5·PROMISE-3·VIEW-7·DASH-2·PLAN-1.
목적: **BLOCKER(수신 거부 청구 상세 500)**를 비롯해, 솔라피 링크 스캐너가 만든 **거짓 "열었습니다" 알림**, 첫 열람 알림 누락, 미열람 카드 누락, 뷰어·상세 화면 결함을 고친다.

## 소유권 화이트리스트(이것만 수정)
`app/models/view_event.rb`, `app/models/invoice.rb`, `app/services/view_events/*`, `app/controllers/viewer_controller.rb`, `app/views/viewer/*`, `app/views/layouts/viewer.html.erb`, `app/javascript/controllers/viewer_beacon_controller.js`(T0 스텁을 채운다), `app/controllers/app/invoices_controller.rb`, `app/views/app/invoices/*`(**`_form.html.erb`·`_item_fields.html.erb`는 T4 소유 — 수정 금지**), `app/helpers/app/promises_helper.rb`·`invoices_helper.rb`, `app/queries/dashboards/unviewed_idle_query.rb`, 관련 테스트(`test/services/view_events/*`, `test/controllers/viewer_controller_test.rb`, `test/controllers/app/invoices_*`, `test/queries/*unviewed*`, `test/helpers/*`).
**건드리면 안 되는 것**: `app/services/reminders/*`(T1), `config/routes.rb`(T0 — `POST /b/:token/view → viewer#record_view` 라우트·`viewer_beacon` 스텁은 이미 반영돼 있다), 문서 3종.

## 현황(읽고 시작할 파일)
- `ViewerController#show`가 `ViewEvents::TrackService.new(invoice:, user_agent: request.user_agent, ip: viewer_client_ip).call`을 **서버 GET에서 바로** 실행한다. `allow_unauthenticated_access only: %i[show create promise_thanks refusal_thanks]`.
- `ViewEvent::BOT_UA_PATTERN`은 Googlebot·Yeti·curl 등 12종 — 솔라피 스캐너 `Mozilla/5.0 (compatible; XrayLinkScanner/1.0; +https://solapi.com)`는 포함되지 않는다.
- `TrackService#call`: `first = view_events.none?` → 이벤트 생성 → `first_viewed = first && @invoice.mark_viewed!` → `first_viewed`면 `noti_opened` 발송. `mark_viewed!`는 `issued→viewed`만 성공 → 부분입금·연체 청구의 첫 열람은 알림이 안 나간다(§7 24).
- `Dashboards::UnviewedIdleQuery`: `user.invoices.unsettled.where(status: :issued).where(issued_at: ...threshold)` — 07:00에 `overdue`로 바뀌면 카드에서 빠진다(§7 36).
- `App::PromisesHelper#promise_kind_label`은 4종만 라벨로 가짐(`this_week/date_selected/paid_report/inquiry`) — `refusal`이 없어 `show.html.erb:171`에서 `KeyError` → **500**(§7 67).
- `App::InvoicesController#issue`: `return render_issue_failure unless @invoice.issue!` — 한도로 실패한 뒤 초안 상세에 청구번호·"대기 중"이 보이고 「발행하기」 버튼이 사라진다(§7 45).

## 변경 항목
### 1. 열람 기록 JS 비콘 + 봇 UA 보강 (Q36 — §7 75)
- `ViewEvent::BOT_UA_PATTERN`에 `XrayLinkScanner|scanner|preview|linkpreview|link-preview|fetch|monitor|headless|bot|crawl|spider|slurp` 계열 추가(`HeadlessChrome`은 지금처럼 제외 — Capybara). 테스트에 스캐너 UA 케이스 추가.
- `show`에서는 TrackService를 부르지 않는다. 대신 뷰에 `data-controller="viewer-beacon"`·`data-viewer-beacon-url-value="<%= viewer_view_path(invoice.token) %>"`를 싣고, `viewer_beacon_controller.js`가 페이지 로드 뒤 **한 번만** `fetch(url, { method: "POST", credentials: "same-origin", headers: { "X-CSRF-Token": <meta csrf-token>, "Accept": "application/json" } })`를 보낸다(응답은 무시, 오류도 조용히 무시). 레이아웃의 `<body>` 또는 show 최상단 요소에 붙인다. 만료 화면(`expired`)에는 붙이지 않는다.
- `record_view` 액션(라우트 완료): `allow_unauthenticated_access`에 `:record_view` 추가, `before_action :set_invoice` 대상에 추가, TrackService를 `request.user_agent`·`viewer_client_ip`로 호출한 뒤 `head :ok`. POST가 아닌 요청은 404/406.
- 서버 쪽 UA 제외(TrackService `bot?`)는 이중 방어로 그대로 둔다. CSRF: 뷰어 레이아웃에 `csrf_meta_tags`가 있는지 확인(없으면 `layouts/head`에 이미 있음).
- **자동 테스트 영향**: 지금까지 컨트롤러 테스트가 `get viewer_path`만으로 열람을 단언했을 것이다 → 테스트들을 `post viewer_view_path(token)`(또는 두 단계)로 바꾼다. 시스템 테스트(`test/system/*`)가 GET만으로 "열람" 상태를 단언하면 알려준다(수정은 통합 단계).

### 2. 첫 열람 판정을 이력 기준으로 (§7 24)
- `TrackService`: `first_viewed = first`(이벤트 0건이던 청구의 첫 이벤트)로 알림 조건을 바꾼다. `mark_viewed!`는 `issued`일 때만 부르고 결과는 무시(상태 전이는 별도). 마감·무효 청구는 링크가 막혀 있어 들어오지 않는다(`link_accessible?`).

### 3. 미열람 카드에 연체 포함 (§7 36)
- `UnviewedIdleQuery`: 대상을 `user.invoices.unsettled.where(status: %i[issued overdue])` + **열람 이력 0건**(`where.not(id: ViewEvent.select(:invoice_id))`)으로 바꾼다(부분입금·약속 대기는 기존대로 제외). `idle_days` 계산 그대로.

### 4. BLOCKER — refusal 라벨 (§7 67)
- `promise_kind_label`에 `"refusal" => "추가 안내 수신 거부"` 추가. 뷰(약속 이력 목록)에서 refusal 행은 "접수" 대신 "거부 접수 · 시각"로 자연스럽게 보이게 하고, 라벨 해시에 없는 종류는 `Hash#fetch(…, kind.humanize)`로 500이 나지 않게 방어한다. 수신 거부된 청구(`client.refused_at` 있음·최신 약속 refusal)의 상세가 200으로 열리는 컨트롤러 테스트를 추가한다(현재 500).

### 5. 뷰어 화면 (§7 33·34·68·30)
- 33: 뷰어 레이아웃 CSS에 `input[type="date"], input[type="datetime-local"] { -webkit-appearance: none; appearance: none; min-width: 0; }` — iOS 인앱에서 날짜 입력란이 카드 밖으로 튀어나오는 결함.
- 34: 청구 내역 표가 `min-w-[420px]` 고정 + `overflow-x-auto`라 폰에서 "금액" 열이 화면 밖 → 폰 폭에서는 `min-w`를 빼고(또는 `sm:` 이상에서만) 수량·단가를 좁게/숨기고 금액 열이 항상 보이게. 데스크톱은 지금 모양 유지.
- 68: 거래처가 이미 수신 거부한 상태(`client.refused_at.present?`)면 「추가 안내 수신 거부」 버튼 대신 "이미 추가 안내 수신을 거부하셨습니다. 청구서 확인과 입금은 그대로 가능합니다." 안내만 보인다(요청도 서버가 거부 — 기존).
- 30: "추가 안내 수신 거부" 펼침 요약·버튼 터치 영역을 44px 이상으로.

### 6. 회원 청구 상세 (§7 27·25·44·45)
- 27: 발송 이력에서 같은 번호 반복 거부(HTTP_400 + "동일 수신번호" 메시지) 실패 행에 솔라피 원문 대신 "같은 번호로 간 안내가 많아 잠시 거부되었습니다. 잠시 뒤 다시 보내 주세요." + 채무자 향 단계일 때 「다시 보내기」(기존 `remind` 액션 경로 재사용 — 컨트롤러의 `remind`는 수정 없이). 라벨은 헬퍼(`invoices_helper`)로.
- 25: 「자동 안내 현황」에 최신 약속이 있으면 "다음 안내: 약속일 전날 안내(약속일−1) · 약속일 다음 날 재요청(약속일+1)"을 날짜와 함께 보여준다(표현 로직은 헬퍼, 뷰에서 쿼리 금지). 종결·보류 상태 문구는 유지.
- 44: 무효 청구에는 "정기 안내를 마무리했습니다 … 「안내 다시 보내기」" 배너 대신 "무효 처리된 청구서입니다 — 자동 안내가 중단되었습니다."(다시 보내기 버튼 없음).
- 45: `issue!`가 한도 등으로 false를 돌려줄 때 `render_issue_failure`가 그리는 화면이 **발행 전 상태**로 보이게 한다(실패 뒤 `@invoice.reload` 또는 상태를 다시 읽어 렌더 — 청구번호·"대기 중"이 보이지 않게) + 오류 안내 옆에 「요금제 보기」 링크. 오류 문구는 모델 검증 메시지(`Free 플랜은 매월 3건까지…`)를 그대로.

## 테스트(실행: 해당 파일만)
- 스캐너 UA가 봇으로 판정되는지(`ViewEvent.bot?`), `record_view` POST로 이벤트가 남고 GET show에서는 남지 않는지, 봇 UA의 POST는 남지 않는지.
- 부분입금 청구 첫 열람에 `noti_opened`가 enqueue되는지(`assert_enqueued_with`), issued 청구는 상태가 viewed로 바뀌는지.
- 미열람 카드: 발행 3일째 미열람 연체 청구가 포함, 열람된 청구는 제외.
- 수신 거부 청구 상세 200 + refusal 라벨.
- 무효 청구 배너 분기, 한도 발행 실패 렌더(청구번호·"대기 중" 없음·요금제 링크), 발송 이력 라벨.
- 깨지는 기존 테스트(GET 기반 열람 단언 등)는 새 동작에 맞게 고친다. 시스템 테스트는 수정하지 말고 영향 목록을 산출물에 적는다.

## 검증·산출물
- `bin/rubocop`(변경 파일) 0 에러, `bin/rails test <소유 테스트 파일들>`, `bin/rails zeitwerk:check`.
- `_workspace/parallel/T2/03_implementation.md`: 변경 파일·항목별 요약·테스트 결과·시스템 테스트 영향·확인 필요 사항.

## 공통 제약
- git 명령으로 워크트리 파일을 쓰거나 되돌리지 않는다(`git show HEAD:`·`git checkout`·`git restore`·`git stash` 금지). 수정은 Edit/Write 도구만.
- 화이트리스트 밖 수정 금지. 전체 테스트·서버 부트 금지. 외부 API 실호출 금지(`with_solapi_client` 등 stub). 픽스처 수정 금지·고정 미래 날짜 금지.
- 들여쓰기 2칸·RuboCop 0 에러·JS import는 importmap 이름만·뷰에서 쿼리 금지·`<%= %>` 이스케이프(`raw` 금지). 커밋·푸시 금지.
