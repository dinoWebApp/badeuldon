# 08_run_report — 표면 ① 검색 노출 3건 + 네이버 소유 확인 파일 (2026-12-16) 실행 보고

## 결과 요약
- 오케스트레이터 Full·직렬·절약(lite). 승인은 `AskUserQuestion` — "승인 — 배포까지 진행" + 마케팅 문서 3개는 커밋에서 제외(재승인 없음).
- 구현(Developer-lite 8파일) → Reviewer-lite **APPROVED(지적 0건, Phase 6 생략)** → Tester-lite(테스트 3파일) → 메인이 `landing_controller_test.rb`의 의도치 않은 줄바꿈 삭제 1곳을 복원.
- 최종 `bin/ci`(2026-12-16 10:54~10:55): rubocop 503파일 0위반 · 젬 권고 0 · importmap 감사 0 · Brakeman 경고 0 · **2,294 runs · 15,021 assertions · 0 failures · 0 errors**. 시스템 테스트 **32 runs · 272 assertions · 0 failures**.
- 라우트·마이그레이션·부트 영향 변경 없음 — 바뀐 뷰는 통합 테스트가 전부 렌더했다(랜딩·도구 4화면·블로그 허브·카테고리·법적 페이지 3종·글 상세·사이트맵).

## 산출 테스트(6건 추가·교체)
- `test/controllers/blog_controller_test.rb` — 사이트맵 정적 9개(lastmod 없음)·글 있는 카테고리만·초안만 있는 카테고리 제외·글은 lastmod 유지 / 글 상세 JSON-LD의 author·publisher `@id`·`url`·`name`·`image`.
- `test/integration/head_single_render_test.rb` — 랜딩 OG 7종·twitter:card·canonical·JSON-LD 각 1개와 제목·설명 일치 / 공개 9페이지 OG·canonical 각 1개 / 인증 화면·`/app`엔 OG·canonical 없음 / 글 상세 `og:site_name`·`og:locale` 1개.
- `test/controllers/landing_controller_test.rb` — 랜딩 `@graph` Organization·WebSite 필드·`sameAs` 없음·publisher `@id`.

## 특기
- 기본 미리보기 이미지 `public/og-default.png`는 아직 없음 → `og:image`는 `/icon.png?v=1`, `twitter:card`는 `summary`. 파일을 넣으면 자동으로 그 파일·`summary_large_image`로 바뀐다(이미지를 바꿀 때 `SeoHelper::IMAGE_VERSION`을 올린다).
- `sameAs`(유튜브·인스타그램·네이버 블로그)는 채널 주소가 정해지면 `landing/index.html.erb`의 JSON-LD에 추가한다.
## 배포·배포 뒤 확인(2026-12-16 10:57~11:05)
- 커밋 `0ec36f5`(코드·테스트·PRD 14파일)·`eb01f4e`(네이버 소유 확인 파일) push → `bin/kamal deploy` exit 0, 251.7초, 11:01 종료. 새 컨테이너 `badeuldon-web-eb01f4e…`.
- 공개 응답 — 사이트맵 `<loc>` 9개(정적 lastmod 0) · 랜딩 OG 7·canonical 1·JSON-LD 1·twitter:card `summary`(`og:image` `/icon.png?v=1`) · 도구 4화면·블로그·법적 3페이지 OG 7·canonical 1 · `/session/new`·`/registration/new`·`/app` OG·canonical 0 · 네이버 파일 `HTTP/2 200`(text/html, 본문 일치) · `/up`·`/`·`/sitemap.xml`·`/icon.png` 200.
- 서버 — 컨테이너 안 소스 대조 일치(`seo_helper.rb`·랜딩·사이트맵·글 상세·naver 파일), 프로세스 5 ruby·1 thruster, 스키마 불변 `20261207030000`, 발행 글 0편, 반복 작업 13, 큐 대기 0(미완료 1건은 12-02 09:00의 옛 기록), Solid Queue Dispatcher·Scheduler·Supervisor·Worker 각 1.
- 로그 오류 키워드 4줄 — 기동 중 `/up` 프록시 실패 2줄(INFO)·메인 검증이 없는 경로(`/login`)를 요청해 만든 RoutingError 2줄. 실제 오류 아님.
- 원격 CI 49697248831 success(머리 커밋 `eb01f4e`).
- 마케팅 문서 3개(`docs/MARKETING_TEAM_PROMPT.md`·`docs/marketing/*`)는 사용자 선택으로 커밋하지 않았다.
