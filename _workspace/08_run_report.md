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
- 최종 `bin/ci`(15:50~15:51): rubocop 508파일 0위반 · 젬 권고 0 · Brakeman 경고 0 · **2,337 runs · 15,274 assertions · 0 failures** · 시드 통과. 시스템 테스트 **32 runs · 0 failures**.
