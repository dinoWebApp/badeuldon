# 01_plan.md — 블로그·랜딩 메타 태그 보완 4건 + 메타 자동 채움 (2026-12-16)

- 계기·결정: 마케팅 팀 제안서 `docs/marketing/2026-12-16-seo-meta-fixes-proposal.md`(미커밋). 운영자 결정(2026-12-16 17시경) "메타 태그 제안서를 지금 보내고, 자동 채움과 구조화 데이터 태그(2-5)도 함께 넣는다" — 2-1 주소는 **리다이렉트 방식 유지** / 2-2 `article:published_time`·`article:modified_time` **포함**, BreadcrumbList **제외** / 2-4 랜딩은 **설명만 교체**·제목 유지 / 2-5 **A(자동 채움)+B(articleSection·keywords) 모두**.
- 규모·실행: **Full·직렬·절약(lite)** — 앱 5파일 + 정적 이미지 1개 + 테스트 5파일(파일 수 기준 Full. 마이그레이션·JS 변경 없음). Developer-lite(구현만) → Reviewer-lite → Tester-lite(테스트 작성·수정 전담) → `bin/ci` + 시스템 테스트 → 커밋·push → 운영 배포 → 운영 확인.

## 구현 범위
### A. 글 미리보기 이미지를 절대 주소로 (제안 2-1)
- `app/views/blog/_og_tags.html.erb:10`, `app/views/blog/show.html.erb:20`(JSON-LD `image`): `url_for(@post.og_image)` → `rails_blob_url(@post.og_image)`. 리다이렉트 주소 방식은 그대로다(운영자 결정).

### B. 글에 트위터 카드·발행일 태그 (제안 2-2)
- `app/views/blog/_og_tags.html.erb` — 이미지가 있을 때 `<meta name="twitter:card" content="summary_large_image">`·`<meta name="twitter:image" content="…">`, 발행일이 있을 때 `article:published_time`(`display_published_at.iso8601`)·`article:modified_time`(`updated_at.iso8601`). BreadcrumbList는 넣지 않는다.

### C. 기본 미리보기 이미지 (제안 2-3)
- `docs/marketing/images/og-default.png`(1200×630 PNG, 32,781바이트 — 치수 확인)를 `public/og-default.png`로 복사해 커밋. 코드 변경 없음 — `SeoHelper#default_og_image_url`가 자동으로 그 파일을 쓰고 `twitter:card`를 `summary_large_image`로 바꾼다(랜딩·블로그 목록·도구 4화면·법적 3페이지).

### D. 랜딩 메타 설명 (제안 2-4)
- `app/views/landing/index.html.erb:8`의 `content_for :description`을 제안안(87자)으로 교체. 제목은 지금 것 유지. 같은 문장이 `og:description`으로도 나간다. 랜딩 본문 문구("무료 · 카드등록 없음 · 3분")는 범위 밖이라 바꾸지 않는다.

### E. 메타 제목·설명 자동 채움 + 구조화 데이터 (제안 2-5)
- `app/models/blog_post.rb`: `before_validation :fill_meta_defaults` — 메타 제목이 비었으면 제목, 메타 설명이 비었으면 본문 요약 100자(`display_summary`). 직접 쓴 값은 건드리지 않는다.
- **추가(제안서 밖 — 효과를 내기 위해 필요)**: `publishable?`가 판정 전에 같은 채움을 한 번 한다. 저장을 거치지 않은 **기존 초안**(이번 배포 전에 만들어져 메타 두 칸이 비어 있는 글)도 목록·수정 화면에서 바로 발행할 수 있게 하기 위해서다 — 발행 때 채운 값이 함께 저장된다. `publishable?`는 `publish!` 안에서만 쓰이고 `publish!`는 관리자 컨트롤러·`PublishScheduledJob`이 호출하므로 한 곳에서 모든 발행 경로에 적용된다.
- `app/views/blog/show.html.erb` Article JSON-LD에 `"articleSection" => category_label(@post.category)`, `"keywords" => 태그(쉼표 목록)`.

### F. 관리자 폼 라벨 (제안서 밖 — 사실 정합)
- `app/views/admin/blog_posts/_form.html.erb:52·56` "메타 제목(발행 시 필수)"·"메타 설명(발행 시 필수)" → "(비워 두면 제목·본문 요약으로 자동 채움)". 자동 채움을 넣으면 "필수"는 사실이 아니다.

### G. PRD (Phase 2 — 오케스트레이터)
- BLOG-2(370행: 메타 편집 "필수")·BLOG-4(372행: 상세 메타)·BLOG-5(373행: 필수 필드)에 결정 반영, §10에 **Q58** 행, 헤더 v0.64.

### H. 테스트 (Tester-lite 전담)
- `test/models/blog_post_test.rb` 64~65행(두 칸이 비면 발행이 막히기를 기대) → 자동 채움 의도로 교체. 모델 테스트 추가 — 두 칸이 비었을 때 저장 뒤 값이 채워짐 / 직접 쓴 값은 유지 / 저장 없이 `publish!`해도 채워져 저장됨.
- `test/controllers/blog_controller_test.rb` — `og:image`·JSON-LD `image`가 절대 주소, `twitter:card`·`twitter:image`·`article:published_time`·`article:modified_time`, `articleSection`·`keywords`.
- `test/integration/head_single_render_test.rb` — 글 상세의 새 태그 각 1개, 랜딩 `og:image`가 `og-default.png?v=1`·`twitter:card`가 `summary_large_image`.
- `test/controllers/landing_controller_test.rb` — 새 메타 설명. 관리자 컨트롤러 테스트 — 메타 두 칸이 비어도 발행 성공.

## 확인한 것(읽기만)
- 기존 가드 `head_single_render_test`의 `og:image` 정규식은 `og-default|icon` 둘 다 허용, `twitter:card`·`og:image` 개수 단언은 바뀌지 않는다. 테스트 중 `twitter:card`의 값("summary")을 단언하는 곳은 없다.
- 랜딩 JSON-LD의 Organization `logo`(`icon.png`)는 `og:image`와 무관해 그대로다.
- 시스템 테스트 `admin_blog_publish_test`는 메타 두 칸을 직접 채워 발행한다 — 그대로 통과.
- 메신저별 실제 미리보기는 배포 뒤 사람이 카카오톡·슬랙에 붙여 확인한다(마케팅 팀).

## 배포·확인
- `bin/ci` + 시스템 테스트 → 커밋(`public/og-default.png`·코드·테스트·PRD·하네스 자산 — 마케팅 문서 제외) → push → 발송 시간대(평일 06:05~06:35·09:00~09:35·14:00~14:15 KST)를 피해 `bin/kamal deploy`.
- 운영 확인(운영 데이터에 글을 만들지 않는다): `/blog/invoice-no-response`의 `og:image`가 `https://badeuldon.kr/`로 시작, `twitter:card` 1개·`article:published_time`, `/og-default.png` 200, 랜딩 `og:image` `og-default.png?v=1`·`twitter:card summary_large_image`·`og:description` 새 문구, JSON-LD `articleSection`·`keywords`, 기존 글 본문 상자·캐시 그대로, 로그·스키마 불변.
- Phase 9: 운영 로그·AGENTS.md·`08_run_report.md`·progress 리셋, 완료 보고(커밋 해시·배포 시각·`bin/ci` 결과·운영 확인).

## 승인 게이트에서 확인하는 것
1. 이 플랜대로 반영하고 운영까지 배포하는지(승인 — 배포까지 / 승인 — 커밋·push까지만 / 수정 요청 / 중단).
2. 제안서 밖 추가 두 가지(E의 `publishable?` 채움, F의 관리자 폼 라벨)를 함께 넣는지 — 뺄 수도 있다.
