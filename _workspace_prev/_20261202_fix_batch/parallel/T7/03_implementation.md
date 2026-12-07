# T7 구현 결과 — 관리자 콘솔 (절약 Developer)

배치: 런칭 테스트 결함 일괄 수정(병렬·절약). 관련 Rule: ADMIN-2·ADMIN-6·ADMIN-7.2·SALES-1·DESIGN-6.

## 변경 파일 목록

### 앱 코드
- `app/models/notice.rb` — `scheduled?` 상태 술어 추가, `ended?`가 미래 시작 공지(`published_at > Time.current`)를 종료로 오분류하지 않도록 보정
- `app/controllers/admin/notices_controller.rb` — `notice_status_badge`에 `scheduled?` 분기(`["예약", "bg-blue-50 text-blue-700"]`, `blog_status_badge` 톤 통일) 추가
- `app/services/admins/member_admin_service.rb` — `change_plan!` 거부 경로 전체에서 `AuditLogs::RecordService` 경유로 `member_plan_change_denied` 감사 기록(요청·사유·`ip: @ip`)
- `app/views/admin/admins/new.html.erb` — 이메일 `autocomplete: "off"`, 비밀번호 `autocomplete: "new-password"` 추가
- `app/views/layouts/admin.html.erb` — `.admin-nav a`에 `white-space: nowrap`, `<nav>`에 `flex-wrap whitespace-nowrap`, `<header>`에 `flex-wrap gap-2` 추가
- `app/views/admin/members/index.html.erb` — 상단 검색 카드와 `<div class="admin-card overflow-x-auto p-0">` 표 컨테이너 분리
- `app/views/admin/members/show.html.erb` — 최근 발송 이력 표에 `overflow-x-auto` 래퍼 추가
- `app/views/admin/admins/index.html.erb` — 상단 카드와 `<div class="admin-card overflow-x-auto p-0">` 표 컨테이너 분리
- `app/views/admin/notices/index.html.erb` — 상단 필터 카드와 `<div class="admin-card overflow-x-auto p-0">` 표 컨테이너 분리(주석에 4상태 반영)
- `app/views/admin/notices/_form.html.erb` — 게시 시작/종료 입력 행에 `flex-wrap` 추가
- `app/views/admin/audit_logs/index.html.erb` — 행위 필터 선택지에 `member_plan_change_denied` 추가, 상단 필터 카드와 `<div class="admin-card overflow-x-auto p-0">` 표 컨테이너 분리
- `app/views/admin/coupons/index.html.erb` — 상단 카드와 `<div class="admin-card overflow-x-auto p-0">` 표 컨테이너 분리
- `app/views/admin/tickets/index.html.erb` — 필터 폼 `flex-wrap` + 상단 카드와 `<div class="admin-card overflow-x-auto p-0">` 표 컨테이너 분리
- `app/views/admin/blog_posts/index.html.erb` — 필터 폼 `flex-wrap` + 상단 카드와 `<div class="admin-card overflow-x-auto p-0">` 표 컨테이너 분리

### 테스트
- `test/models/notice_test.rb` — `scheduled?`·`live?`·`ended?`·`draft?` 4상태 전이 검증(`travel_to`)
- `test/controllers/admin/notices_controller_test.rb` — 공지 목록 4상태 배지(`초안`·`예약`·`게시 중`·`종료`, `travel_to`)·내비 `flex-wrap whitespace-nowrap`·표 스크롤 컨테이너 검증
- `test/controllers/admin/sales_reps_controller_test.rb` — `rotate_code` 성공/무변경 뒤 `follow_redirect!`로 화면 `#notice`·`#alert` 렌더 확인
- `test/services/admins/member_admin_service_test.rb` — 거부 경로의 `member_plan_change` 0건 + `member_plan_change_denied` 기록(요청·사유 포함) 검증
- `test/controllers/admin/members_controller_test.rb` — 거부된 플랜 변경의 `member_plan_change_denied` 감사(`CF-Connecting-IP` 전달 포함)·내비·스크롤 컨테이너 검증
- `test/controllers/admin/admins_controller_test.rb` — 신규 관리자 폼 `autocomplete="off"`·`autocomplete="new-password"` 및 목록 스크롤 컨테이너 검증
- `test/controllers/admin/audit_logs_controller_test.rb` — `member_plan_change_denied` 필터 옵션 및 목록 스크롤 컨테이너 검증

## 항목별 요약

1. **§7 48 공지 예약 상태 (ADMIN-6)**
   - `Notice#scheduled?` = `published_at.present? && published_at > Time.current`, `Notice#ended?` = `published_at.present? && published_at <= Time.current && expires_at.present? && expires_at < Time.current`로 4상태(`draft?`/`scheduled?`/`live?`/`ended?`)가 상호 배타적이게 정리했다.
   - `Admin::NoticesController#notice_status_badge`에 `scheduled?` 분기를 추가해 `예약` 배지(`bg-blue-50 text-blue-700` — `Admin::BlogPostsController#blog_status_badge`와 동일)를 표시한다.
2. **§7 49 영업 직원 코드 재생성 결과 안내 (SALES-1) — 확인만**
   - `app/controllers/admin/sales_reps_controller.rb` 81~86행에 이미 성공(`notice: "새 추천 코드: #{code.code}"`)과 당일 재실행 무변경(`alert: "오늘 이미 발급된 코드가 있어 무변경했습니다(멱등)."`) 플래시가 구현되어 있고, `app/views/layouts/admin.html.erb` 64행에서 `layouts/flash`가 `#notice`·`#alert`를 렌더링한다. 컨트롤러 코드는 무변경으로 두고 `sales_reps_controller_test.rb`에 `follow_redirect!` 렌더 확인을 추가했다.
3. **§7 57 거부된 플랜 변경 감사 로그 (ADMIN-2)**
   - `Admins::MemberAdminService#change_plan!`의 모든 거부 경로(`grant_trial`·`extend_trial`·`cancel_subscription`·알 수 없는 action)가 실패 Result를 반환하기 직전 `AuditLogs::RecordService.call(admin:, action: "member_plan_change_denied", target: user, detail: ..., ip: @ip)`를 호출하도록 추가했다.
   - `app/views/admin/audit_logs/index.html.erb` 행위 필터 선택지에도 `member_plan_change_denied`를 추가했다.
4. **§7 70 관리자 계정 생성 폼 `autocomplete` (AUTH-7.2)**
   - `app/views/admin/admins/new.html.erb` 이메일 입력란에 `autocomplete: "off"`, 비밀번호 입력란에 `autocomplete: "new-password"`를 지정해 저장된 owner 로그인 자격증명의 자동 채움을 막았다.
5. **§7 71 폰 폭 내비 줄바꿈·표 스크롤 컨테이너 (DESIGN-6)**
   - `app/views/layouts/admin.html.erb` 내비에 `flex-wrap whitespace-nowrap`과 `.admin-nav a { white-space: nowrap; }`, 헤더에 `flex-wrap gap-2`를 적용해 1280px 1줄 모양은 유지하면서 320/390px에서 자연스럽게 줄바꿈되도록 했다.
   - 회원·관리자 계정·공지·감사 로그·쿠폰·티켓·블로그 표를 영업 직원 표 관례인 `<div class="admin-card overflow-x-auto p-0">` 컨테이너로 감싸고, 회원 상세 발송 이력 표에도 `overflow-x-auto`를 적용했다. 사용한 모든 유틸리티 클래스(`flex-wrap`, `whitespace-nowrap`, `overflow-x-auto`, `p-0`, `bg-blue-50`, `text-blue-700`)는 기존 빌드 CSS에 존재해 Tailwind 리빌드가 불필요하다.

## 테스트·검증 결과

- 소유 테스트 10파일 실행 (`bin/rails test test/models/notice_test.rb test/services/admins/member_admin_service_test.rb test/controllers/admin/{notices,sales_reps,members,admins,audit_logs,coupons,tickets,blog_posts}_controller_test.rb`)
  - **103 runs, 828 assertions, 0 failures, 0 errors, 0 skips**
- RuboCop (`bin/rubocop` 변경 Ruby 10파일): **10 files inspected, no offenses detected**
- `bin/rails zeitwerk:check`: 통과

## 확인 필요 사항 (3-S 통합 / T8 연계)

- **결제 목록 표 스크롤 컨테이너(`app/views/admin/orders/index.html.erb`)**: §7 71 대상 중 결제 표는 화이트리스트 제약(`app/views/admin/orders/*`는 T8 소유 — 수정 금지)에 따라 수정하지 않았다. T8 작업 또는 3-S 통합 시 `<div class="admin-card overflow-x-auto p-0">` 적용 여부를 확인해야 한다.
- **§7 49 문구 확인**: 기존 구현의 무변경 안내 문구는 `"오늘 이미 발급된 코드가 있어 무변경했습니다(멱등)."`이며 `sales_reps_controller_test.rb`가 `/멱등/`을 단언하고 있어 지시서("이미 있으면 변경 없이 산출물에 '확인만' 기록")대로 유지했다. 문구 자체를 `"오늘 이미 발급된 코드가 있어 그대로 사용합니다"`로 바꿀지는 리뷰/3-S에서 결정한다.
