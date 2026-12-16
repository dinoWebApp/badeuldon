# 08_run_report — 원천징수 세율 인하 대응 (3.3% → 2.2%) (2026-12-16) 실행 보고

## 결과 요약
- 오케스트레이터 Full·직렬·절약(lite). 승인은 `AskUserQuestion` — "승인 — 검증 뒤 바로 배포" / 세율 기준 "만기일 기본값 + 회원 선택" / 계산기 이름 "원천징수 계산기" / 함께 할 것 3가지(영업 수수료 안내 문구·반복 청구 세율 고정 선택지·회원 공지 초안) 모두.
- Developer-lite 3단계(근원·저장 → 입력 경로 → 표시·문구, 구현 29파일 + 신규 3파일) → Reviewer-lite 지적 3건(WARNING) 수정(초안 보정 마이그레이션·반복 청구 검증·계산기 메타 설명) → 재검증 통과 → Tester-lite 2단계(신규 2파일·수정 12파일).
- 최종 `bin/ci`(2026-12-16 15:27~15:28): rubocop 508파일 0위반 · 젬 권고 0 · importmap 감사 0 · Brakeman 경고 0 · **2,337 runs · 15,272 assertions · 0 failures · 0 errors** · 시드 통과. 시스템 테스트 **32 runs · 272 assertions · 0 failures**(15:30).
- 메인이 서브에이전트 편집 뒤 삭제 줄을 전부 대조 — 새 필수 인자(`withholding_rate_per_mille`)·`payment_year: "2026"` 핀·옛 문구로 교체된 줄뿐, 의도 밖 변경 없음.

## 산출 테스트(43건 추가·교체)
- `test/models/withholding_rate_test.rb`(신규) — 경계 2026-12-31 → 33·2027-01-01 → 22, nil은 오늘 기준(travel), 라벨·선택지 문구·연도 옵션.
- `test/models/invoice_test.rb` — 22‰ 산식(1,000,000원 → 22,000원·실수령액 1,078,000원·내림 경계·상한), 만기일 기준 기본값, 명시 선택 우선, 검증(999·"abc" 거부·빈 값은 기본값), 라벨 폴백, `Invoice.new` → `issue!` 직접 발행 경로, 발행 후 불변·초안 재계산, 프리필 재계산 4경로(a~d). 기존 `compute_amounts` 호출은 전부 33 핀.
- `test/models/recurring_invoice_test.rb`·`test/services/recurring_invoices/issue_service_test.rb` — 스케줄 세율 검증(nil·33 통과·22 거부), 발행 2027년 자동 22·2026년 자동 33·33 고정.
- `test/services/tools/tax_calculator_service_test.rb` — 기존값 `payment_year: "2026"` 핀, 2027 지급·nil 올해 폴백·빈 값·범위 밖.
- 컨트롤러·뷰·PDF — `tools_controller_test`(제목·두 지급 시기 금액·기본 선택 경계·옛 명칭 부재), `app/invoices_controller_test`(새 폼 기본 선택·저장 3경로·22 상세), `viewer_controller_test`(22 뷰어), `app/recurring_invoices_controller_test`(폼·생성·상세 3종), `sales/dashboards_controller_test`(세율 숫자 없는 고지), 수금완료·내용증명 PDF 행 제목(`pdftotext`).
- `test/integration/withholding_rate_mirror_test.rb`(신규 가드) — 청구서 폼 JS의 미러 상수(`year < 2027 ? 33 : 22`)와 계산기 뷰가 `WithholdingRate`로 그리는지.

## 특기
- **날짜 폭탄**: 오늘+30일이 이미 2027년이라 기본 세율은 지금부터 22가 적용된다. 연도가 바뀌며 뒤집히는 단언(계산기 기본 연도·`Date.current + N` 만기일의 금액·라벨)은 전부 `travel_to` 고정 또는 명시적 세율로 묶었다.
- **마이그레이션 초안 보정**은 개발 DB 사본에서 실행해 확인했다 — 초안(만기일 2027-01-05) → 22, 초안(만기일 2026-12-20) → 33, 발행본(만기일 2027) → 33 그대로.
- **공포문**: 국가법령정보센터의 소득세법 최신 공포는 법률 제21221호(2025-12-23)이고 제129조 제1항 제3호도 "100분의 3" 그대로다(15:20 확인). 12-02 본회의 통과분은 **아직 공포 전** — 개정 내용(3% → 2%, 2027-01-01 이후 지급분, 예외 업종)은 언론·회계법인 자료에서 일관된다. 배포 뒤 공포가 나면 `app/models/withholding_rate.rb` 한 파일을 다시 대조한다.
- 계산기 URL에 선택지 밖의 `payment_year`(예: 2028·오타)가 있으면 서버 계산은 올해 기준으로 하지만 라디오는 아무 것도 선택되지 않는다(조작된 URL에서만 생기는 가장자리 — 후속).
- 프리필 만기일(작성일+30)을 그대로 둔 초안에서 회원이 기본값과 같은 세율을 골랐는지는 구분되지 않는다 — 발행 때 만기일이 재계산되면 세율도 새 만기일 기준으로 바뀐다(2026-12-02 이전에 만든 초안만 해당).

## 함께 배포 — 블로그 글 화면 가독성(본문 타이포그래피, BLOG-4·SURF-6)
- 운영자 결정(15:40경): 세율 커밋 `dc981bf`는 단독 배포하지 않고 이 제안(`docs/marketing/2026-12-16-blog-readability-proposal.md`)을 먼저 반영해 한 번에 배포. 7절 세 가지는 모두 권장안(글 폭 640px·본문 17px / 소제목 굵은 글자만 / 좁은 화면 목차는 범위 밖). 승인은 `AskUserQuestion` — "승인 — 함께 배포까지".
- 오케스트레이터 Standard·절약: Developer-lite(뷰 4곳 + 캐시 키 버전 `blog-body-v1` + `.blog-body` CSS 95줄 + 블로그 컨트롤러 테스트 2단언) → 메인이 CSS 블록을 제안서 코드 블록과 글자 단위 대조(동일)·머리 주석의 밀린 줄 번호를 기계적으로 수정 → Reviewer-lite **APPROVED(지적 0건)**.
- Tailwind 빌드 확인: `.blog-body h2`(`font-size:1.625rem;font-weight:700`)·`.blog-body ol{list-style:decimal}`·`.blog-body ul{list-style:outside}`(압축기가 초깃값 `disc`를 생략한 것 — 원형 불릿 그대로)·`.break-keep{word-break:keep-all}`·`lg:justify-between{justify-content:space-between}`·`lg:grid-cols-[minmax(0,40rem)_16rem]`(`grid-template-columns:minmax(0,40rem) 16rem`)·`.max-w-[40rem]` 생성, 테마 변수 11종 존재.
- 최종 `bin/ci`(15:49~15:50): rubocop 508파일 0위반 · 젬 권고 0 · Brakeman 경고 0 · **2,337 runs · 15,274 assertions · 0 failures** · 시드 통과. 시스템 테스트 **32 runs · 0 failures**.

## 배포·배포 뒤 확인(2026-12-16 15:51~15:54)
- 커밋 `dc981bf`(세율, 51파일)·`f92e99e`(블로그 가독성, 8파일) push → `bin/kamal deploy` exit 0, 47.3초, 15:52 종료. 새 컨테이너 `badeuldon-web-f92e99e…`(15:52:26 기동, ruby 5·thruster 1).
- 공개 응답 — 발행 3편(`/blog/invoice-no-response`·`/blog/overdue-payment-reminder-examples`·`/blog/unpaid-invoice-action-plan`) 200, 본문 상자 `div.blog-body mt-8` 각 1·옛 `space-y-4` 본문 상자 0(캐시 버전 적용), 운영 CSS(`tailwind-ae8b5b6e.css`, 69,340바이트)에 `.blog-body h2`·`.blog-body ol`·`.blog-body ul`·`.break-keep`·`lg:justify-between`·`lg:grid-cols-[minmax(0,40rem)_16rem]`·`.max-w-[40rem]` 각 1, 계산기 2026 지급 −33,000원·1,067,000원·"3.3%"·2026 라디오 선택 / 2027 지급 −22,000원·1,078,000원·"2.2%"·2027 라디오 선택 / 지급 시기 없음 → 2026 선택·33‰ / 부가세 포함 1,000,000 @2027 −20,000원·980,000원, 제목 "원천징수 계산기 | 받을돈", 도구·랜딩·블로그에 "3.3% 계산기"·"3.3% 원천징수" 0, `/`·`/up`·`/tools`·`/blog`·`/sitemap.xml`·`/tools/tax-calculator` 200.
- 서버 — 스키마 `20261216055203`(마이그레이션 2개 로그 확인), `WithholdingRate.per_mille_for` 2026-12-31 → 33·2027-01-01 → 22, 운영 데이터 청구서 1건(paid·33)·품목 1·결제 1·반복 청구 0·2027 만기 초안 0(보정 UPDATE 대상 없음)·발행 글 3, 컨테이너 안 뷰·CSS 대조 일치(본문 상자 `blog-body`·캐시 키 `blog-body-v1`·`.blog-body` 규칙 34곳), **저장 없는** 수금완료 PDF 렌더(`Invoice.new(status: :paid)` + `valid?` + base64로 꺼내 로컬 `pdftotext`)의 행 제목 "원천징수(3.3%)"·"원천징수(2.2%)"(확인용 레코드 0건 — 확인 뒤 건수 불변), 반복 작업 13, 큐 미완료 1건(12-02의 옛 기록), 프로세스 Supervisor(fork)·Dispatcher·Worker·Scheduler 각 1.
- 로그 오류 키워드 2줄 — 기동 중 `/up` 프록시 실패(INFO)뿐. 실제 오류 없음.
- 원격 CI — `dc981bf` 49735747168 success, `f92e99e` 49738524426 success.
- 운영 확인 스크립트의 시행착오 — ① `ReceiptPdfService`는 수금 마감 건만 허용해 미저장 객체에 `status: :paid`를 넣어야 한다. ② `SolidQueue::Execution.where(…)`·메인 접속의 `solid_queue_*` 원시 SQL은 실패한다(큐 테이블은 별도 자식 DB, `Execution`은 테이블 이름 함정) — `SolidQueue::RecurringTask`·`SolidQueue::Job`·`SolidQueue::Process` 모델을 쓰고 항목마다 `rescue`로 감싼다.
- 마케팅 문서(`docs/MARKETING_TEAM_PROMPT.md`·`docs/marketing/*`)는 두 커밋 모두에서 제외했다.
