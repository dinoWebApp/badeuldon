# 01_plan.md — 블로그 글 화면 가독성(본문 타이포그래피) + 세율 커밋과 함께 배포 (2026-12-16)

- 계기·결정: 운영자 결정(2026-12-16 15:40경, 마케팅 팀장 세션) "배포 전 수정까지는 완료. 해당 제안서 반영 후 같이 배포 처리" — 세율 커밋 `dc981bf`는 단독 배포하지 않고, `docs/marketing/2026-12-16-blog-readability-proposal.md`를 먼저 반영한 뒤 한 번에 배포한다. 제안서 7절 세 가지는 모두 권장안(글 폭 640px·본문 17px / 소제목은 굵은 글자만 / 좁은 화면 목차 3-3은 범위 밖). 관리자 콘솔 작업은 끝났으니 배포 시점 제약 없음(발송 시간대 회피는 그대로).
- 규모·실행: **Standard · 절약(lite)** — 뷰 1파일(클래스 4곳 + 캐시 키 버전)·CSS 1블록·테스트 1건. Developer-lite → Reviewer-lite(필수) → 메인이 Tailwind 빌드로 클래스 생성을 검증 → `bin/ci` + 시스템 테스트 → 커밋·push → 운영 배포(`dc981bf` 포함) → 운영 확인.

## 구현 범위
### A. `app/views/blog/show.html.erb`
- 27행 `grid gap-10 lg:grid-cols-[1fr_16rem]` → `grid gap-10 lg:grid-cols-[minmax(0,40rem)_16rem] lg:justify-between`
- 28행 `min-w-0` → `mx-auto w-full max-w-[40rem] min-w-0`
- 35행 h1 클래스에 `break-keep` 추가
- 48행 `mt-8 space-y-4 leading-relaxed text-stone-700` → `blog-body mt-8`
- 45행 `cache @post do` → **`cache [@post, "blog-body-v1"] do`** — 운영 캐시(`solid_cache_store`)에 남은 옛 조각(옛 클래스)을 버린다. 키 버전만으로 해결되므로 배포 뒤 캐시를 지우는 운영 조치는 하지 않는다.

### B. `app/assets/tailwind/application.css`
- 끝에 제안서 3-2의 `@layer components { .blog-body … }` 블록을 그대로 추가(BLOG-4 주석 포함).

### C. 테스트
- `test/controllers/blog_controller_test.rb` show 테스트에 `assert_select "div.blog-body"` + 본문 상자에 옛 `space-y-4`가 없는지 1건.

### D. PRD(Phase 2 — 오케스트레이터)
- 372행 BLOG-4에 본문 타이포그래피 결정 보강(표시 규칙·640px·17px·소제목 굵은 글자만·좁은 화면 목차 범위 밖·캐시 키 버전). 신규 Rule ID·Q 행 없음, 버전 번호 그대로(v0.63).

## 내가 읽어서 확인한 것(코드 수정 없음)
- 줄 번호 일치 — 27·28·35·45·48. 57행은 `dc981bf`가 바꾼 안내 문구("원천징수 계산")라 겹치지 않는다.
- 현재 빌드 CSS(`app/assets/builds/tailwind.css`)의 `:root`에 테마 변수 11종(stone-50·100·200·600·700·800·900, emerald-50·700·800·950)이 모두 있다. `break-keep`은 이미 빌드에 있고, `lg:justify-between`·`lg:grid-cols-[minmax(0,40rem)_16rem]`·`max-w-[40rem]`·`.blog-body`는 아직 없다(사용 전이라 당연). 변경 뒤 `bin/rails tailwindcss:build`로 네 가지가 생기는지 확인한다 — 제안서가 빌드로 확인하지 못한 부분.
- test 환경은 `null_store`·캐시 미수행이라 `assert_select`는 항상 새로 렌더한 본문을 본다.
- 블로그 글 화면의 옛 클래스를 참조하는 테스트는 없다(`space-y-4`는 `test/controllers/tools_controller_test.rb:60` 한 곳 — 도구 화면).

## 배포·확인
- 커밋(마케팅 문서 2건 제외)·push → 원격 CI → 발송 시간대(평일 06:05~06:35·09:00~09:35·14:00~14:15 KST)를 피해 `bin/kamal deploy` — 세율 마이그레이션 포함(스키마 `20261216055203`).
- 운영 확인(운영 데이터에 글·청구서를 만들지 않는다): ① 발행 3편(`/blog/invoice-no-response`·`/blog/overdue-payment-reminder-examples`·`/blog/unpaid-invoice-action-plan`)의 본문 상자가 `blog-body`이고 옛 `space-y-4`가 없는지(캐시 버전 적용) ② 운영 CSS에 `.blog-body h2`·`lg:justify-between`·`lg:grid-cols-[minmax(0,40rem)_16rem]`·`break-keep` ③ 세율 — 계산기 두 지급 시기 금액·라벨, 저장 없는 PDF 렌더(수금완료·내용증명 행 제목), 스키마 버전, 컨테이너·로그.
- 공포문: 국가법령정보센터 최신 공포는 법률 제21221호(2025-12-23) — 12-02 본회의 통과분은 공포 전. 배포 뒤 공포가 나면 `app/models/withholding_rate.rb`를 다시 대조한다.
- Phase 9: 운영 로그·AGENTS.md·`08_run_report.md`·progress 리셋, 회원 공지 초안 전달, 완료 보고.

## 승인 게이트에서 확인하는 것
1. 이 플랜대로 반영하고 세율 커밋과 함께 운영까지 배포하는지(승인 / 수정 요청 / 중단 — 세율만 먼저 배포).
