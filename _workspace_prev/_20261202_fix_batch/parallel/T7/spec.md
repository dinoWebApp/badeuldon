# T7 — 관리자 콘솔 (절약 Developer 지시서)

배치: 런칭 테스트 결함 일괄 수정(병렬·절약). 계획 `_workspace/01_plan.md`. 관련 Rule: ADMIN-2(감사)·ADMIN-6(공지)·ADMIN-7.2(계정 생성)·SALES-1(영업 직원 콘솔)·DESIGN-6.
목적: 관리자 콘솔의 개선 5건 — 공지 예약 상태, 코드 재생성 안내, 거부된 플랜 변경 감사, 계정 생성 폼 autocomplete, 폰 폭 레이아웃 — 을 고친다.

## 소유권 화이트리스트(이것만 수정)
`app/controllers/admin/notices_controller.rb`·`sales_reps_controller.rb`·`members_controller.rb`·`admins_controller.rb`, `app/services/admins/member_admin_service.rb`(거부 감사만), `app/models/notice.rb`(상태 메서드만), `app/views/admin/*`(**`app/views/admin/orders/*`는 T8 소유 — 수정 금지**), `app/views/layouts/admin.html.erb`, `app/helpers/admin/*`, 관련 테스트(`test/controllers/admin/*` — `orders`·`order_refund` 계열 제외).
**건드리면 안 되는 것**: `app/services/orders/*`·`app/models/subscription.rb`·`payment_pass.rb`(T8), 문서 3종, routes/db.

## 현황(읽고 시작할 파일)
- `Notice`: `live? = published_at.present? && published_at <= now && …`, `ended? = published_at.present? && !live?` → 시작 시각이 미래인 공지가 "종료"로 표시(§7 48).
- `sales_reps_controller` 77~85행: 코드 재생성 뒤 성공/무변경 안내가 있는지 **먼저 확인** — 무변경(`alert: "오늘 이미 발급된 코드가 있어 무변경했습니다(멱등)."`)이 이미 있으면 화면 표시 경로만 점검(§7 49는 12-01 실측 — 당시 다른 분기였을 수 있음).
- `members_controller#change_plan` → `Admins::MemberAdminService`: 거부("체험 시작" 불가 등)는 감사 로그에 남지 않는다(§7 57 — ADMIN-2 "모든 행위 기록").
- `admins/new.html.erb` 11·16행: `email_field`/`password_field`에 `autocomplete` 없음(§7 70).
- `layouts/admin.html.erb` 내비 `flex items-center gap-1`(줄바꿈 없음) — 320·390 폭에서 화면 전체가 408px까지 넘침. 회원·결제·관리자 계정·공지·감사 로그 표에 스크롤 컨테이너 없음(§7 71; 영업 직원·수수료 표는 이미 `admin-card overflow-x-auto p-0`).

## 변경 항목
1. **§7 48** — `Notice`에 `scheduled?`(published_at 미래) 추가, 목록 상태 라벨을 예약·게시 중·종료 3종으로(라벨은 헬퍼).
2. **§7 49** — 코드 재생성 결과가 항상 화면에 보이게(성공 "새 추천 코드", 무변경 "오늘 이미 발급된 코드가 있어 그대로 사용합니다"). 이미 있으면 변경 없이 산출물에 "확인만" 기록.
3. **§7 57** — 플랜 변경이 거부된 경우에도 `AuditLogs::RecordService`(action `member_plan_change_denied`, detail에 요청·사유)를 남긴다(서비스 안, 성공 기록과 같은 경유).
4. **§7 70** — 계정 생성 폼: 이메일 `autocomplete: "off"`, 비밀번호 `autocomplete: "new-password"`(로그인 화면은 `username`·`current-password`로 이미 지정됨).
5. **§7 71** — 내비에 `flex-wrap`(줄어들지 않게 `whitespace-nowrap`), 표(회원·결제·관리자 계정·공지·감사 로그)를 `<div class="admin-card overflow-x-auto p-0">` 컨테이너로(영업 직원 표 관례). 1280 폭 모양은 유지.

## 테스트(실행: 해당 파일만)
공지 상태 라벨(예약·게시·종료 — `travel_to`), 거부된 플랜 변경 감사 1건, 계정 생성 폼 `autocomplete` 속성, 레이아웃 마크업(`flex-wrap`·스크롤 컨테이너 class).

## 검증·산출물
- `bin/rubocop`(변경 파일) 0 에러, `bin/rails test <소유 테스트 파일들>`.
- `_workspace/parallel/T7/03_implementation.md`: 변경 파일·항목별 요약·테스트 결과·확인 필요 사항.

## 공통 제약
- git 명령으로 워크트리 파일을 쓰거나 되돌리지 않는다(`git show HEAD:`·`git checkout`·`git restore`·`git stash` 금지). 수정은 Edit/Write 도구만.
- 화이트리스트 밖 수정 금지. 전체 테스트·서버 부트 금지. 외부 API 실호출 금지(포트원·솔라피 stub). 픽스처 수정 금지·고정 미래 날짜 금지.
- 들여쓰기 2칸·RuboCop 0 에러. 감사 로그는 컨트롤러/서비스에서 `AuditLogs::RecordService` 경유만. 커밋·푸시 금지.
