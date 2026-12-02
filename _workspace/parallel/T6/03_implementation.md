# T6 구현 보고서 — 블로그·도구·오류 화면

관련 Rule ID: `BLOG-2`(메타·색인), `BLOG-4`(목록 요약·상세), `SURF-3`(공개 표면·noindex), `LP-11`(무료 도구), `DESIGN-2/3/6`.

## 변경 파일 목록 (모두 T6 소유권 화이트리스트 내)

### 수정
- `app/views/layouts/blog.html.erb`
- `app/views/layouts/tools.html.erb`
- `app/controllers/blog_controller.rb`
- `app/views/blog/index.html.erb`
- `app/helpers/blog_helper.rb`
- `app/helpers/tools_helper.rb`
- `app/services/blog_posts/render_service.rb`
- `app/models/blog_post.rb`
- `public/400.html`
- `public/404.html`
- `public/422.html`
- `public/500.html`
- `test/controllers/blog_controller_test.rb`
- `test/services/blog_posts/render_service_test.rb`

### 신규
- `test/controllers/tools_controller_test.rb`
- `test/integration/head_single_render_test.rb`
- `test/integration/static_error_pages_test.rb`

(`app/views/layouts/_head.html.erb`, routes, db, fixtures, 문서 3종은 미수정)

## 항목별 변경 요약

1. **§7 72 — 블로그·도구 레이아웃 중복 `yield :head` 제거 + 가드 테스트 (`BLOG-2`)**
   - `app/views/layouts/blog.html.erb`·`app/views/layouts/tools.html.erb`에서 `<%= yield :head %>` 중복 줄 삭제(`layouts/_head.html.erb`에서 단일 출력).
   - `test/integration/head_single_render_test.rb` 신규 작성: 블로그 상세·허브·카테고리·도구 4화면에서 `<title>`, `<meta name="description">`, `<link rel="canonical">`, (상세) `og:title`·`application/ld+json`이 각각 정확히 1개씩만 출력됨을 검증.

2. **§7 73 ① — 카테고리 페이지 메타·제목·canonical + 빈 카테고리 `noindex` (`BLOG-2`)**
   - `app/views/blog/index.html.erb`: `@category.present?` 분기에서 `content_for :title` (`"#{category_label(@category)} — 받을돈 블로그"`), `content_for :description` (`category_description(@category)`), `<link rel="canonical" href="<%= blog_category_url(@category) %>">`, 및 카테고리별 `<h1>`/부제를 출력하도록 변경.
   - `app/controllers/blog_controller.rb`: `@noindex = @category.present? && @total.zero?` 설정.
   - `app/views/layouts/blog.html.erb`: `<% if @noindex %><meta name="robots" content="noindex, nofollow"><% end %>` 분기 추가(`_head.html.erb` 미수정).

3. **§7 73 ②③ — 자동 요약 링크 URL 제거 + 표 열 정렬 allowlist class 변환 (`BLOG-4`·`BLOG-5`)**
   - `app/services/blog_posts/render_service.rb`:
     - `TABLE_ALIGN_CLASSES` 및 `convert_table_alignment` 추가: Kramdown이 표 셀(`<th>`/`<td>`)에 출력하는 `style="text-align: left|center|right"`를 `sanitize` 직전에 allowlist 클래스(`text-left`/`text-center`/`text-right`)로 변환(다른 태그·다른 `style` 속성은 기존대로 `sanitize`에서 제거).
     - `RenderService.summarize(body_md, body_html: nil, max_length: 150)` 추가: 저장된 `body_html`을 재사용(미저장 시 마크다운 렌더+sanitize)해 블록 태그 경계 공백 처리 후 HTML 태그·링크 주소·이미지 URL·bare URL을 제거하고 표시 문구만 남김.
   - `app/models/blog_post.rb`: `display_summary`가 `BlogPosts::RenderService.summarize`를 사용하도록 갱신(저장된 레코드는 재렌더 없이 `body_html` 활용).

4. **§7 3 — 도구 4화면·블로그 허브·주제 페이지 `<title>` 지정 (`LP-11`·`BLOG-2`)**
   - `app/helpers/tools_helper.rb`: `tools_meta`가 `content_for :head`에 `<title>`/`<meta name="description">`을 중복 삽입하던 결함을 고쳐 `content_for :title`·`content_for :description`을 지정하고 `content_for :head`에는 쿼리 파라미터를 제외한 clean URL `<link rel="canonical">`만 출력하도록 수정.
   - `app/views/blog/index.html.erb`: 허브(`/blog`)에도 `content_for :title` (`"프리랜서 수금 콘텐츠 — 받을돈 블로그"`), `content_for :description`, `<link rel="canonical" href="<%= blog_url %>">` 지정.

5. **§7 4 — 오탈자 수정**
   - `app/helpers/blog_helper.rb`: `"실전 문해"` → `"실전 문구"`.

6. **§7 6·14·31 — 정적 오류 페이지 4종 한국어 안내 교체 (`SURF-3`·`DESIGN-2/3/6`)**
   - `public/400.html`·`404.html`·`422.html`·`500.html`을 크림 배경(`#faf9f5`)·딥 그린(`#065f46`)·셀프호스팅 Pretendard(`/fonts/PretendardVariable.woff2`) 톤의 한국어 안내 화면으로 교체.
   - `<html lang="ko">`, `<meta name="robots" content="noindex, nofollow">`, 절대 경로 「홈으로」(`/`)·「로그인」(`/session/new`) 링크(최소 44px 터치 타깃) 유지.

## 테스트 및 정적 분석 결과

- 소유 테스트(+ `blog_post_test.rb`) 실행:
  - 대상: `test/controllers/blog_controller_test.rb`, `test/controllers/tools_controller_test.rb`, `test/services/blog_posts/render_service_test.rb`, `test/models/blog_post_test.rb`, `test/integration/head_single_render_test.rb`, `test/integration/static_error_pages_test.rb`
  - 결과: **37 runs, 382 assertions, 0 failures, 0 errors, 0 skips**
- `bin/rubocop` (수정·신규 Ruby 파일 10개): **10 files inspected, no offenses detected**

## 확인 필요 사항

- **기존 저장된 블로그 게시글의 표 정렬 재렌더**: `BlogPosts::RenderService.call`은 `BlogPost` 저장 시(`before_save :render_body`) 실행되므로, 배포 전 이미 저장되어 있던 게시글 중 마크다운 표 정렬(`---:`)을 포함한 글이 있다면 배포 후 `BlogPost.find_each(&:save!)` 등으로 `body_html`을 한 번 재저장해야 정렬 클래스가 반영된다. (자동 요약 링크 URL 제거는 읽기 시 `body_html`에서 태그·URL을 제거하므로 재저장 없이 즉시 반영됨.)
- **Tailwind CSS**: `text-left`·`text-center`·`text-right`는 기존 `app/assets/builds/tailwind.css`에 이미 포함되어 있어 별도 빌드가 필요하지 않다.
