# D3 — 모바일 메뉴·회원 표(§7 32·35) · developer-lite 지시서 · W2

## Pipeline: **Parallel**(병렬 배치) · 테스트 파일 작성·수정 **금지**
소유권 화이트리스트(이 목록만 수정): `app/views/layouts/app.html.erb`, `app/javascript/controllers/sidebar_controller.js`(필요할 때만),
`app/views/app/invoices/_table.html.erb`, `app/views/app/invoices/show.html.erb` — **품목 표 구간(446~472행 부근)만**(309~347행 안내 버튼 구간은 앞 태스크가 수정했다 — 건드리지 않는다), `app/views/app/reports/show.html.erb`

## 공통 제약
- 화이트리스트 밖 파일이 필요하면 멈추고 보고한다(BLOCKED). git 명령으로 워크트리 파일을 쓰거나 되돌리지 않는다(읽기는 `git diff`만, 수정은 Edit/Write만).
- 문서·`.zcode/progress.json`·`config/credentials.yml.enc` 수정 금지. PRD는 아래 행만 읽는다.
- 자기 파일·경로 범위만 검증(전체 `bin/rails test` 금지). 로그는 건수와 실패 스택 30~50줄만. 임시 테스트 파일 생성 금지.
- 기존 테스트가 기대와 다르게 실패하면 고치지 말고 `03_implementation.md`의 "예상 실패"에 적는다. 같은 오류 2회 연속 실패 시 `BLOCKED`.
- 완료 보고: `_workspace/parallel/D3/03_implementation.md`(불릿 위주 40줄 이내).
- 디자인 기준: 크림·아이보리 배경 + 딥 그린 액센트, 상태색 3종(연체 주황/대기 중립/완료 녹색), 터치 타깃 44px. 영업·관리자 화면의 표는 수정하지 않는다(좌우 스크롤 유지 — 승인안).

## 작업
### 1. §7 32 — 모바일 드로어 닫기 (DESIGN-6)
`app/views/layouts/app.html.erb`:
- 드로어(`aside#app-sidebar`) 머리글 12~19행을 `justify-between`으로 바꾸고, 로고 링크 오른쪽에 닫기 버튼을 넣는다(데스크톱 고정 사이드바에서는 보이지 않게 `lg:hidden`):
```erb
<button type="button" data-action="sidebar#close" aria-label="메뉴 닫기"
      class="inline-flex h-11 w-11 items-center justify-center rounded-lg text-stone-600 transition duration-150 hover:bg-stone-200/60 hover:text-stone-800 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-emerald-700 lg:hidden">
  <svg xmlns="http://www.w3.org/2000/svg" fill="none" viewBox="0 0 24 24" stroke-width="2" stroke="currentColor" class="h-6 w-6" aria-hidden="true">
    <path stroke-linecap="round" stroke-linejoin="round" d="M6 18 18 6M6 6l12 12" />
  </svg>
</button>
```
- `sidebar` 컨트롤러 컨테이너(`div.min-h-dvh.lg:pl-64`)의 `data-action`에 `keydown.escape->sidebar#close`를 추가한다.
- `sidebar_controller.js`는 `close`가 이미 있어 수정 없이 동작해야 한다(바꾸지 않는다).

### 2. §7 35 — 회원 표를 좁은 화면에서 카드형으로 (DESIGN-6·DESIGN-4)
방식: 표는 넓은 화면에만 보이고(`hidden md:block` / 품목 표는 `hidden sm:block`), 같은 데이터의 카드 목록을 좁은 화면에 보인다(`md:hidden` / `sm:hidden`). 표의 마크업·클래스·헬퍼 호출은 바꾸지 않고 감싸는 div의 클래스만 바꾼다. 카드에서 쓰는 값·헬퍼(`won`·`display_date`·`invoice_status_badge` 등)는 표가 쓰는 것과 같은 것을 쓴다(뷰 쿼리 금지).
- `app/views/app/invoices/_table.html.erb`(청구 목록 720px — index·대시보드 공용): 바깥 div에 `hidden md:block` 추가. 그 뒤에 카드 목록 추가:
```erb
<ul class="grid gap-3 md:hidden" aria-label="청구서 목록">
  <% invoices.each do |invoice| %>
    <li class="rounded-2xl border border-stone-200 bg-white p-4 shadow-sm">
      <%= link_to app_invoice_path(invoice), class: "block rounded-xl transition duration-150 hover:bg-stone-50 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-emerald-700" do %>
        <div class="flex items-start justify-between gap-3">
          <div class="min-w-0">
            <p class="truncate text-sm font-semibold text-stone-800"><%= invoice.client.name %></p>
            <p class="text-xs text-stone-500"><%= invoice.issue_number || "초안" %></p>
          </div>
          <p class="text-sm font-bold tabular-nums text-stone-800"><%= won(invoice.total_amount) %></p>
        </div>
        <div class="mt-2 flex flex-wrap items-center gap-2 text-xs text-stone-500">
          <%= invoice_status_badge(invoice) %>
          <span>만기일 <%= display_date(invoice.due_on) %></span>
          <% if invoice.days_overdue.positive? %>
            <span class="font-bold tabular-nums text-orange-600"><%= invoice.days_overdue %>일 연체</span>
          <% end %>
        </div>
      <% end %>
    </li>
  <% end %>
</ul>
```
- `app/views/app/invoices/show.html.erb` 품목 표(560px): 감싸는 div(`overflow-x-auto`)에 `hidden sm:block`, 그 뒤에 `sm:hidden` 카드 목록 — 항목명(굵게) / "수량 N × 단가" / 금액(오른쪽 굵게 `tabular-nums`).
- `app/views/app/reports/show.html.erb` 두 표(640px — 거래처별 지연 리포트·신고 주기 집계표): 각 감싸는 div에 `hidden md:block`, 그 뒤에 `md:hidden` 카드 목록(제목 = 행의 첫 열 값, 나머지 열은 "라벨 값" 쌍 — 연체 수치는 표와 같은 주황 강조 클래스, 지연일은 기존 `delay_days_classes`·`display_delay_days` 사용).

## Rule ID·PRD 범위(이 행만 읽기)
DESIGN-4(387행)·DESIGN-6(389행).

## 검증(자기 파일 범위만)
- ERB 구문 4파일(`ruby -e 'require "erb"; ERB.new(File.read(ARGV[0]), trim_mode: "-").src; puts "erb ok"' <파일>`)
- `bin/rails runner 'puts "ok"'`(부팅) — JS를 고치지 않았으면 `bin/rails zeitwerk:check`·`bin/rubocop` 대상 없음(JS를 고쳤으면 `bin/rails test test/javascript`의 importmap·컨트롤러 로드 테스트만 실행).
- `bin/rails test test/controllers/app/invoices_controller_test.rb test/controllers/app/reports_controller_test.rb test/controllers/app/dashboards_controller_test.rb test/system/app_invoice_reminders_test.rb`(있는 것만).
