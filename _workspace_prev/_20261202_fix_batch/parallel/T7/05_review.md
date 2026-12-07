# T7 리뷰 — 관리자 콘솔 (절약 Reviewer)

**status: APPROVED** (BLOCKER 0 · CRITICAL 0 · WARNING 2 — 주석 정합성 2건, 재리뷰 없이 수정 가능)

## 검증 실측

- 소유 테스트 10파일 재실행: **103 runs, 828 assertions, 0 failures, 0 errors, 0 skips** — 03 문서 기록과 일치. (첫 실행에서 7 errors가 나왔으나 전부 `SQLite3::BusyException: database is locked` 경합 — setup 단계, 재실행으로 소거. 코드 결함 아님)
- RuboCop(변경 Ruby 10파일): 10 files inspected, no offenses.

## 초점별 판정

### ① `scheduled?`·`ended?` 경계 (notice.rb:22-25) — PASS
4술어는 상호 배타·전포집이다. `published_at == now`는 `scheduled?`(엄격 `>`)가 아니라 `live?`(`<=`), `expires_at == now`는 `live?`(`>=`)가 아니라 `ended?`(엄격 `<`) — **`published_now` 스코프(notice.rb:15-18, `..Time.current`·`expires_at >=`)와 경계가 정확히 일치**한다. 모델 목록 배지와 U1 노출 스코프가 같은 시각에 상태가 뒤집히지 않는다. `expires_at <= published_at` 검증(notice.rb:29-32)이 "시작 미래+만료 과거" 조합을 원천 차단한다. `notice_status_badge`의 else 분기는 전포집이 성립하므로 안전. 테스트는 travel_to 절대 시각 3시점(예약→게시→종료) 전이를 고정 — 오늘 날짜 의존 없음(날짜 폭탄 아님).

### ② 거부 감사 `member_plan_change_denied` (member_admin_service.rb:40·110-116) — PASS
- **민감 정보 없음**: detail = "플랜 수동 변경 거부({action|action(N개월)}): {사유}" — strong params가 `plan_change: [ :action, :months ]`뿐이라 비밀번호가 서비스에 유입 경로 자체가 없다. 사유는 서비스 고정 문자열뿐.
- **ADMIN-2 정합**: PRD ADMIN-2는 "모든 관리 행위(일시·대상·행위·사유)" 기록이 기준이고 action 문자열 고정 목록은 없다. 2026-11-26 확정 문단은 서비스 계층 감사 대상에 "거부 기록"을 명시 — 신규 action은 정합. ip는 `@ip`(Q32)로 전달, 컨트롤러 E2E 테스트가 `CF-Connecting-IP` → 감사 ip까지 고정.
- 미지 action 원문(action)이 detail에 들어가지만 감사 로그 뷰는 `<%= %>` + `title="..."`(따옴표 이스케이프)라 안전하고 관리자 전용 표면이다. 문제 없음.
- 인접 확인: `Admins::RoleService`의 생성 감사 detail도 email+role만이라 비밀번호 미포함.

### ③ autocomplete (admins/new.html.erb:11·16) — PASS
email `autocomplete: "off"`·password `autocomplete: "new-password"` — 지시서 그대로. 테스트가 속성 선택자로 고정.

### ④ 레이아웃·스크롤 컨테이너 (DESIGN-6) — PASS
- 내비: `flex-wrap whitespace-nowrap` + `.admin-nav a { white-space: nowrap }`. 셸 콘텐츠 폭 848px(56rem−48px) 대비 11개 링크 합계 약 795px → **1280에서 1줄 유지**, 좁은 폭에서 링크 단위 줄바꿈. 헤더 `flex-wrap gap-2` 양호.
- 표 7곳에 `admin-card overflow-x-auto p-0`: **마크업 관점 중요 사실 — `p-0`는 무효**다. admin 레이아웃의 인라인 `<style>`이 `_head`의 stylesheet_link_tag보다 문서 순서상 뒤라 동일 특이성에서 `.admin-card { padding: 1.25rem }`가 이긴다. 결과적으로 패딩은 변경 전과 동일하게 유지(= "1280 모양 유지" 문자 충족)되고 `overflow-x-auto` 수용만 추가된다 — 영업 직원 표 선례와 동일 조합이라 운영 모양과도 일치. 빌드 CSS에 `flex-wrap`·`whitespace-nowrap`·`overflow-x-auto`·`bg-blue-50`·`text-blue-700` 전부 존재 확인(리빌드 불요 주장 사실).
- 결제 표(orders/index)는 T8 소유라 미적용 — 03 문서가 3-S 확인 항목으로 명시한 것은 올바른 범위 처리.

### ⑤ 소유권 (git status 대조) — PASS
03 문서 선언 파일 전부가 화이트리스트 내. worktree의 `admin/orders*`·routes·db 변경은 T8/T9 몫이고 T7 선언과 무관. 헬퍼·문서 3종 미수정.

## 이슈

| severity | file:line | 내용 | 제안 |
|:---|:---|:---|:---|
| WARNING | test/services/admins/member_admin_service_test.rb:8-9 | 헤더 주석 "⑤ 성공 전건 감사…·실패 미기록(ADMIN-2)"가 같은 커밋이 바꾼 동작(거부 시 `member_plan_change_denied` 기록)과 모순 — "member_plan_change(성공) 실패 시 미기록·거부는 별도 action으로 기록"으로 읽어야 한다 | 주석을 "성공 감사는 실패 시 미기록·거부는 member_plan_change_denied로 기록(ADMIN-2)"으로 정정 |
| WARNING | app/services/audit_logs/record_service.rb:2-4 (T7 소유 밖 — 3-S 참고) | "action 확정값" 주석 목록에 `member_plan_change_denied` 미추가. 단 이 목록은 기존에도 member_plan_change·sales_rep_*·order_refund_* 등 다수가 빠진 낡은 목록이고, audit_log.rb 주석이 "자유 확장"을 규정하므로 규약 위반은 아님 | 3-S에서 주석을 "확정값 예시(자유 확장 — audit_log.rb 참조)"로 정리하거나 목록 갱신. T7 단독 수정 대상 아님 |

## 확인 사항(결함 아님 — Tester 참고)

1. `NoticesController#close`는 `live?`가 아니면 갱신 없이 "종료되었습니다" 플래시(예약 공지에 직접 PATCH 시 no-op+성공 안내). 목록 UI는 live에만 종료 버튼을 보이므로 UI 경로로는 도달 불가 — 기존 동작·§7 48 범위 밖.
2. `sales_reps` rotate 무변경 문구는 지시서 예시("그대로 사용합니다")와 다른 기존 문구("무변경했습니다(멱등)") — 지시서의 "이미 있으면 유지" 조항대로 유지됐고 테스트가 고정. 3-S에서 문구 통일 여부만 선택.

## Rule ID 준수 매핑

| Rule | 판정 | 근거 |
|:---|:---|:---|
| ADMIN-6 (공지 상태) | 준수 | 4분할 배지·published_now 경계 일치(초점 ①) |
| ADMIN-2 (감사) | 준수 | 거부 기록·사유·ip(Q32)·필터 선택지 추가·E2E 테스트 |
| AUTH-7.2 (계정 생성) | 준수 | autocomplete 지정·테스트 고정 |
| SALES-1 (§7 49) | 준수(확인만) | 기존 notice/alert 분기 + flash #notice/#alert + redirect 렌더 테스트 |
| DESIGN-6 (§7 71) | 준수 | 내비 줄바꿈·표 overflow 수용·1280 모양 유지(초점 ④) |
| P4 (모든 행위 기록) | 준수 | RecordService 경유만 사용, 컨트롤러 직접 create 없음 |

## Tester 중점 제안

1. **공지 경계 수동 확인**: published_at 직후(=게시 중 전환)·expires_at 직후 1초(=종료 전환)·예약 공지 재발행(현재 시각으로 전환)·예약 공지 close 직접 PATCH(위 확인 1 — no-op+성공 플래시).
2. **거부 감사 화면**: 감사 로그 필터에서 `member_plan_change_denied` 선택 시 해당 행만 나오는지, detail에 요청 action·사유·IP가 보이는지.
3. **375px 폭 실기기**: 회원·관리자 계정·공지·감사 로그 표가 페이지 수평 스크롤 없이 카드 안에서만 스크롤되는지 — **결제 표는 미적용 상태(T8/3-S)**라 넘치는 것이 정상이다.
4. 수정 후 소유 테스트 10파일 재실행(103 runs 기준).
