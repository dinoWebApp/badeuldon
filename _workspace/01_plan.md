# 01_plan.md — 표면 ① 검색 노출 3건 + 네이버 소유 확인 파일 (2026-12-16)

- 계기: 마케팅 팀 세션 → 개발팀 세션 전달. 원 지시 "화면 수정 제안서(`docs/marketing/2026-12-16-seo-proposals.md`)를 절약모드로 반영하고 배포하라". 운영자가 `public/naverdb8554d1c118dc9f00005c0f6321d22f.html`(10:24)을 넣음.
- 규모·실행: **Full(직렬) · 절약(lite)** — 구현 파일 8개+라서 Full. 병렬은 불리(블로그 목록·상세·공용 헬퍼 공유) → 순차. Developer-lite(구현만) → Reviewer-lite(필수) → Tester-lite(테스트 전담) → `bin/ci` → 커밋·push·운영 배포.
- Rule ID: 신규 없음. **SURF-3**(`PRD.md` 330행 — 표면 ①에 "메타 태그·구조화 데이터·SEO 콘텐츠 적용")·**BLOG-2**(370행 — Article 구조화 데이터·사이트맵)·LP-11(355행 — 무료 도구 3종).

## 제안서 조각 실행 검증(2026-12-16, test env 읽기 전용)

- 라우트 헬퍼 9개 모두 존재: `root tools reminder_generator_tool tax_calculator_tool invoice_template_tool blog terms refund privacy`(+ `blog_category_url`).
- `BlogPost.published_now.with_category(key).exists?` 정상(status published + category 조건).
- `content_for(:title)` 조회 값은 헬퍼 안에서 재사용 가능, `content_for :head, x` 여러 번 호출은 누적, `tag.meta(property: "og:…")`는 `<meta property="og:…" content="…">`로 출력돼 배포 뒤 확인 grep과 맞음.
- `.to_json`은 `< > &`를 `\u003c` 등으로 이미 이스케이프한다 → 글 상세의 `raw(… .to_json)` 패턴을 그대로 준용(새 `raw` 사용처는 랜딩 JSON-LD 상수 1곳).

## 변경 파일(구현 — Developer-lite)

1. `app/controllers/sitemaps_controller.rb` — 정적 URL 9개(랜딩·무료 도구 목록·도구 3종·블로그·이용약관·환불·개인정보) + 글이 1편 이상인 카테고리만. 정적 URL의 `lastmod`(매일 오늘 날짜)는 생략, 글은 `updated_at` 유지.
2. `app/helpers/seo_helper.rb`(신규) — `share_meta_tags(url:)`: `og:type website`·`og:site_name`·`og:locale ko_KR`·`og:title`·`og:description`(그 페이지가 지정한 `:title`·`:description` 재사용)·`og:url`·`og:image` + `canonical` + `twitter:card`. 공용 머리(`layouts/_head.html.erb`)에 넣지 않는다 — 머리는 `/app`·`/b`·`/admin`(noindex)도 같이 쓰므로 페이지별로 명시해 넣는다.
   - `og:image`: `public/og-default.png`가 있으면 그 파일, 없으면 `/icon.png`(512×512). 둘 다 `?v=` 버전 쿼리. `twitter:card`는 전용 이미지가 있으면 `summary_large_image`, 없으면 `summary`.
3. `app/views/landing/index.html.erb` — `content_for :head`에 `share_meta_tags(url: root_url)` + Organization·WebSite JSON-LD(`@graph`). `sameAs`는 넣지 않음(채널 주소 없음 — 주소가 정해지면 추가). 제목·설명은 지금 문구 그대로('3분 만에 시작' 포함 — 문구 변경 없음).
4. `app/views/pages/terms.html.erb`·`refund.html.erb`·`privacy.html.erb` — `share_meta_tags` 1줄씩(canonical 신규).
5. `app/views/blog/index.html.erb` — 허브·카테고리 두 곳의 canonical 줄을 `share_meta_tags`로 교체.
6. `app/helpers/tools_helper.rb` — `tools_meta`가 canonical 대신 `share_meta_tags`를 출력(`canonical:` 인자·쿼리 제거 동작 유지).
7. `app/views/blog/_og_tags.html.erb` — `og:site_name`·`og:locale` 2줄 추가(글 상세는 자체 OG 태그가 있어 그 밖에는 더하지 않음).
8. `app/views/blog/show.html.erb` — Article JSON-LD: `author`·`publisher`에 `@id`(랜딩과 같은 `…/#organization`)·`url`(이름은 유지), `image`에 글의 OG 이미지(첨부된 경우).

## 테스트(Tester-lite — Full 규모)

- `test/controllers/blog_controller_test.rb`: 사이트맵 정적 9개·글 있는 카테고리만 포함(초안만 있는 카테고리 제외)·정적 URL에 lastmod 없음. 글 상세 JSON-LD의 `@id`·`image`.
- `test/integration/head_single_render_test.rb`: 랜딩·도구 4화면·블로그 허브·카테고리·법적 페이지 3종의 OG 태그·canonical이 각각 1개, 글 상세 `og:title` 1개 유지, `/app`·뷰어 등 noindex 표면엔 OG 태그 없음.
- `test/controllers/landing_controller_test.rb`: 랜딩 JSON-LD가 파싱되고 Organization·WebSite 노드가 랜딩과 글 상세에서 같은 `@id`를 가리킴, `sameAs` 없음.
- 요청 경로에 외부 호출 없음(솔라피·메일·포트원·바로빌 미경유) — 스텁 불필요.

## 문서

- Phase 2: `PRD.md` 330·370행에 구현 보강 한 줄씩(규칙 변경 없음 — 버전·Q 번호 그대로).
- 배포 뒤: `docs/OPERATIONS_LOG.md`·`AGENTS.md`·`.zcode/progress.json` 리셋.

## 커밋·배포

- 커밋 2개(코드+PRD 보강 / 네이버 소유 확인 파일) → push → 원격 CI 확인 → `bin/kamal deploy`(평일 06:05~06:35·09:00~09:35·14:00~14:15 회피) → 배포 뒤 확인.
- 마케팅 문서(`docs/MARKETING_TEAM_PROMPT.md`·`docs/marketing/*`)는 코드 커밋과 분리가 기본 — 포함 여부는 승인 질의에서 확인.

## 배포 뒤 확인

- `curl -s https://badeuldon.kr/sitemap.xml | grep -o "<loc>" | wc -l` → 9(글 0편).
- `curl -s https://badeuldon.kr/ | grep -o 'property="og:' | wc -l` → 7, `rel="canonical"` 1, `application/ld+json` 1.
- `curl -sI https://badeuldon.kr/naverdb8554d1c118dc9f00005c0f6321d22f.html` → 200.
- 도구·법적 페이지·블로그 목록의 OG·canonical 1개씩, 뷰어·`/app`에 OG 없음.

## 리스크·주의

- 머리 태그 이중 출력(가드 `head_single_render_test`) — `yield :head`는 공용 머리 한 곳.
- 메신저별 미리보기 모양은 배포 뒤 실제로 붙여넣어 봐야 안다(카카오톡 이미지 최소 200×200 — 아이콘 512 OK).
- 검색엔진 색인 반영은 1~2주 뒤 확인(이번 작업 범위 밖). 구글·빙·네이버 등록은 운영자 진행 중.
- `public/` 정적 파일은 1년 캐시 헤더로 나간다 — 네이버 파일 내용은 바뀌지 않는다.
