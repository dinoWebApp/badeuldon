# T6 — 블로그·도구·오류 화면 (절약 Developer 지시서)

배치: 런칭 테스트 결함 일괄 수정(병렬·절약). 계획 `_workspace/01_plan.md`. 관련 Rule: BLOG-2(메타·색인)·SURF-3(공개 표면)·LP-11(도구).
목적: 블로그 상세 head 중복(SEO), 카테고리 페이지 메타, 페이지 제목·오탈자, 영어 기본 오류 화면을 고친다.

## 소유권 화이트리스트(이것만 수정)
`app/views/layouts/blog.html.erb`, `app/views/layouts/tools.html.erb`, `app/views/blog/*`, `app/views/tools/*`, `app/controllers/blog_controller.rb`, `app/controllers/tools_controller.rb`(title 만), `app/helpers/blog_helper.rb`·`tools_helper.rb`, `app/services/blog_posts/render_service.rb`(자동 요약만), `app/models/blog_post.rb`(display_summary만 필요 시), `public/400.html`·`public/404.html`·`public/422.html`·`public/500.html`, 관련 테스트(`test/controllers/blog_*`, `test/controllers/tools_*`, `test/services/blog_posts/*`, `test/integration/*` 신규).
**건드리면 안 되는 것**: `app/views/layouts/_head.html.erb`(다른 레이아웃과 공유 — 중복 제거는 blog·tools 레이아웃 쪽 `yield :head` 줄 삭제로), routes/db, 문서 3종, 회원·관리자 뷰.

## 현황(읽고 시작할 파일)
- `layouts/_head.html.erb` 13행과 `layouts/blog.html.erb` 7행·`layouts/tools.html.erb` 8행이 **둘 다 `yield :head`** → 게시글 상세의 canonical·OG·Article JSON-LD가 두 번 출력(운영 `curl`로 canonical 2·og:title 2·JSON-LD 2 확인 — §7 72).
- 카테고리 페이지(`/blog/category/:key` — blog_controller#index의 category 분기일 가능성)에 `<title>`·h1이 허브와 같고 canonical 없음(§7 73). 도구 4화면과 블로그 허브·주제 페이지 `<title>`이 공통(§7 3). `blog_helper.rb:23` "실전 문해"(§7 4).
- 목록 요약을 비우면 본문 선두 150자가 쓰이는데 마크다운 링크 주소가 섞여 나옴(§7 73 ②), 표 열 정렬(`---:`)이 sanitize로 빠짐(③).
- `public/404.html` 등이 Rails 기본 영어(`<html lang="en">` "The page you were looking for doesn't exist (404 Not found)") — 없는 주소·잘못된 요청에 그대로 노출(§7 6·14·31). 만료·폐기 청구 링크의 한국어 안내는 별도 뷰(수정 금지).

## 변경 항목
1. **§7 72** — `blog.html.erb`·`tools.html.erb`의 `<%= yield :head %>` 줄 삭제(공통 `_head`만 남김). 가드: `test/integration/head_single_render_test.rb`(신규) — 게시글 상세·도구 페이지의 `head link[rel=canonical]`이 정확히 1개, `script[type='application/ld+json']` 1개.
2. **§7 73 ①** — 카테고리 페이지에 `content_for :title`(예: "청구서·양식 — 받을돈 블로그")·`content_for :description`(카테고리 설명)·canonical(`blog_category_url`) 추가. 글이 없는 카테고리 페이지는 `noindex`(뷰에서 `content_for :robots` 같은 방식이 없으면 컨트롤러 인스턴스 변수로 레이아웃 분기 — 단 `_head`는 수정 금지이므로 blog 레이아웃에서 처리).
3. **§7 73 ②③** — 자동 요약: 링크는 표시 문구만 남기고 URL 제거, 표 정렬은 인라인 style 대신 `class="text-right"` 등 allowlist class로(RenderService allowlist 확인).
4. **§7 3** — 도구 4화면(`/tools`, 문구 생성기, 3.3% 계산기, 청구서 양식)·블로그 허브·주제 페이지에 `content_for :title` 지정.
5. **§7 4** — "실전 문해" → "실전 문구".
6. **§7 6·14·31** — `public/400.html`·`404.html`·`422.html`·`500.html`을 받을돈 톤(크림 배경·딥 그린·Pretendard)의 한국어 안내로 교체: 각 상황 문구 + 「홈으로」(`/`)·「로그인」(`/session/new`) 링크, `<html lang="ko">`, `noindex, nofollow` 유지. 정적 파일이라 링크는 절대 경로.

## 테스트(실행: 해당 파일만)
head 단일 렌더 가드, 카테고리 페이지 title/canonical, 도구 title, 요약 링크 제거, 정적 오류 페이지 존재·한국어 문구(`public/` 파일을 읽어 단언).

## 검증·산출물
- `bin/rubocop`(변경 파일) 0 에러, `bin/rails test <소유 테스트 파일들>`.
- `_workspace/parallel/T6/03_implementation.md`: 변경 파일·항목별 요약·테스트 결과·확인 필요 사항.

## 공통 제약
- git 명령으로 워크트리 파일을 쓰거나 되돌리지 않는다(`git show HEAD:`·`git checkout`·`git restore`·`git stash` 금지). 수정은 Edit/Write 도구만.
- 화이트리스트 밖 수정 금지(특히 `layouts/_head.html.erb`). 전체 테스트·서버 부트 금지. 픽스처 수정 금지·고정 미래 날짜 금지.
- 들여쓰기 2칸·RuboCop 0 에러·뷰에서 쿼리 금지. 커밋·푸시 금지.
