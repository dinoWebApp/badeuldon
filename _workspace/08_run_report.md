# 08_run_report — 블로그·랜딩 메타 태그 보완 4건 + 메타 제목·설명 자동 채움 (2026-12-16) 실행 보고

## 결과 요약
- 오케스트레이터 Full·직렬·절약(lite). 승인은 `AskUserQuestion` — "승인 — 배포까지"(제안서 5건 + 제안서 밖 추가 2건 모두). 운영자 결정(2026-12-16 17시경): 리다이렉트 방식 유지 / `article:published_time`·`article:modified_time` 포함·BreadcrumbList 제외 / 랜딩은 설명만 교체·제목 유지 / 2-5 A(자동 채움)+B(`articleSection`·`keywords`) 모두.
- Developer-lite(앱 5파일 + `public/og-default.png` 복사) → 메인이 diff 대조(삭제 8줄 전부 의도된 교체·이미지 원본과 바이트 동일) → 전체 정적 검증(rubocop 508파일 0위반·zeitwerk·Brakeman 경고 0) → Reviewer-lite **APPROVED(지적 0건)** → Tester-lite(6파일 — 옛 단언 2건 교체 + 10건 추가).
- 최종 `bin/ci` 2,343 runs 15,322 assertions 0 failures·시스템 테스트 32 runs 273 assertions 0 failures → 커밋 `adaf7a4` push → 20:18 KST **운영 배포 완료**(아래 배포 절).

## 구현 내용
- ① 글 미리보기 이미지 절대 주소 — `app/views/blog/_og_tags.html.erb`·`app/views/blog/show.html.erb`(JSON-LD `image`): `url_for` → `rails_blob_url`(리다이렉트 방식 유지).
- ② 글 트위터 카드·발행일 태그 — `_og_tags.html.erb`: 이미지가 있으면 `twitter:card summary_large_image`·`twitter:image`, 발행일이 있으면 `article:published_time`·`article:modified_time`.
- ③ 기본 미리보기 이미지 — `public/og-default.png`(1200×630 PNG, 32,781바이트, sha256 앞 16자 `a43940dd5bd10d4b`) — `SeoHelper#default_og_image_url`가 자동 전환.
- ④ 랜딩 메타 설명 — `app/views/landing/index.html.erb:8` 제안안(제목 유지).
- ⑤ 메타 자동 채움 + 구조화 데이터 — `app/models/blog_post.rb` `before_validation :fill_meta_defaults`와 `publishable?`의 채움(저장을 거치지 않은 기존 초안도 발행되게), `show.html.erb` JSON-LD `articleSection`·`keywords`.
- ⑥ 관리자 폼 라벨(제안서 밖) — `app/views/admin/blog_posts/_form.html.erb` "(발행 시 필수)" → "(비워 두면 제목·본문 요약으로 자동 채움)".
- PRD v0.64 — BLOG-2·BLOG-4·BLOG-5 보강, Q58 행.

## 산출 테스트(10건 추가·2건 교체)
- `test/models/blog_post_test.rb` — 썸네일·OG 미첨부 시 거부하고 메타 2종은 자동 채움(교체) / 직접 쓴 메타 값 유지 / 저장 안 된 기존 초안도 `publish!`에서 채워 저장 / 어절 경계 100자 절사.
- `test/controllers/blog_controller_test.rb` — JSON-LD `image` 절대 주소·`articleSection`·빈 `keywords` / 트위터 카드·발행일 태그·키워드 strip·join.
- `test/integration/head_single_render_test.rb` — 글 상세 새 태그 각 1개, 랜딩·공개 9종의 `og:image` 정확값과 `twitter:card summary_large_image`.
- `test/controllers/landing_controller_test.rb` — 새 메타 설명("3분 만에 시작" 부재).
- `test/controllers/admin/blog_posts_controller_test.rb` — 메타 두 칸이 비어도 발행, 폼 라벨.
- `test/jobs/blog_posts/publish_scheduled_job_test.rb` — 메타가 빈 예약 글도 발행 때 채움.

## 특기
- 메인이 개발 DB 롤백 트랜잭션으로 기댓값 실측 — 저장 때 채운 설명 == 저장 뒤 `display_summary`, `update_columns`로 메타를 비운 저장 글도 `publish!` true·메타 채움, 긴 본문은 92자에 "..." 절사. `errors.keys`는 Rails 8에 없다(`errors.key?`·`attribute_names` 사용).
- 리뷰가 짚은 가장자리 — 255자 넘는 제목과 빈 메타 제목 조합은 저장이 길이 검증으로 거부된다(사실상 불가능·안전 방향).
- 메신저별 실제 미리보기는 배포 뒤 사람이 카카오톡·슬랙에 붙여 확인한다(마케팅 팀).

## 배포·운영 확인 (Phase 8)
- `bin/ci`(20:14~20:17 KST): rubocop 508파일 0위반 · 젬 권고 0 · Brakeman 경고 0 · 테스트 **2,343 runs 15,322 assertions 0 failures**. 시스템 테스트 **32 runs 273 assertions 0 failures**.
- 커밋 `adaf7a4`(17파일 — 앱 5·`public/og-default.png`·테스트 6·PRD v0.64·하네스 자산 4). 마케팅 문서(`docs/MARKETING_TEAM_PROMPT.md`·`docs/marketing/`)는 추적되지 않은 채로 두었다. 20:17:34 KST push.
- `bin/kamal deploy` — 20:17~20:18:31 KST, **42.0초, exit 0**. 새 컨테이너 `badeuldon-web-adaf7a4…`(20:18:16 KST 기동).
- 서버(20:19 KST): 프로세스 ruby 5·thruster 1 · 로그 오류 키워드 2줄은 기동 중 `/up` 프록시 실패(INFO)뿐 · 스키마 불변 `20261216055203` · 반복 작업 13·큐 미완료 1건(12-02의 옛 기록) · Supervisor(fork)·Dispatcher·Worker·Scheduler 각 1 · 컨테이너 안 `public/og-default.png` 존재 · 저장 없는 runner 점검 — 메모리 객체에서 메타 제목·설명 자동 채움 동작(설명 14자), `publishable?`의 오류 속성이 썸네일·OG 이미지뿐(메타 두 칸이 비어도 거절하지 않는다), 운영 글 published 3·draft 2·scheduled 0이고 메타가 빈 초안 0.
- 공개 경로(20:22 KST):
  - `/blog/invoice-no-response` 200 — `og:image` 1개, `https://badeuldon.kr/rails/active_storage/blobs/redirect/…`(절대 주소·리다이렉트 방식 유지). JSON-LD `image`도 같은 절대 주소. `twitter:card summary_large_image` 1개·`twitter:image` 1개. `article:published_time 2026-12-16T14:58:46+09:00`·`article:modified_time 2026-12-16T17:03:48+09:00` 각 1개. JSON-LD `articleSection "독촉·수금 시나리오"`·`keywords "청구서, 입금 지연, 열람 추적, 독촉, 프리랜서 수금"`.
  - `/og-default.png` — `HTTP/2 200`, `image/png`, 32,781바이트.
  - 랜딩 `/` — 제목 "받을돈 — 독촉하기 어려울 때, 받을돈이 대신합니다"(유지), `meta description`·`og:description`이 새 문구로 일치, `og:image https://badeuldon.kr/og-default.png?v=1`, `twitter:card summary_large_image`.
  - `/blog`·`/tools`·`/tools/tax-calculator`·`/terms` — 200, `twitter:card summary_large_image`·`og:image …/og-default.png?v=1`.
  - 다른 발행 글 2편(`overdue-payment-reminder-examples`·`unpaid-invoice-action-plan`) — `og:image` `https://badeuldon.kr/rails/active_storage/…`.
- 원격 CI 49784067345 `adaf7a4` **success**.
- 남은 것(사람) — 카카오톡·인스타그램 DM·Slack에 글·랜딩 링크를 붙여 실제 미리보기 확인(마케팅 팀), 채널 주소 3개 `sameAs`, 검색 도구 사이트맵 제출(운영자).
