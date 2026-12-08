# §7 87·88·89 수정 계획 — Standard (2026-12-08)

## 배경
런칭 테스트 전수 대조(2026-12-08 08:30)에서 §7에 등록되지 않아 두 번의 수정 배치(12-07·12-08)에서 빠진 3건.
- §7 87 (D-03-1) — Free 회원이 거래처 5개 한도에 걸린 상태의 새 거래처 폼에 요금제 이동 버튼이 없다.
- §7 88 (공통-5·§7 13 뒤처리) — 회원 화면 `/app/referrals`의 청구 금액이 "₩" 표기다(회원 화면 표기는 "N,NNN원").
- §7 89 — 리포트 「월간 수금 추이」 차트 X축 라벨이 390px에서 겹침 · 프로필 「주간 수금 요약」 카드의 토글과 「저장」 버튼 여백이 좁음(1280px). 다른 세션의 범위 밖 관찰.

## 작업 (뷰 4파일·규칙 변경 없음)
### T1 — §7 87 요금제 이동 버튼
- `app/views/app/clients/new.html.erb` 한도 안내 배너(`role="status"`) 안에 「요금제 보기」 링크(`app_billing_path`) 추가.
  스타일은 `app/views/app/invoices/show.html.erb:56`(E-04-1 수정분)와 같은 클래스.
- 테스트: `test/controllers/app/clients_controller_test.rb` — 한도 도달 등록 화면(281행)에 링크 있음·`app_billing_path` href, 한도 미도달(93행)엔 링크 없음.
- PRD: `PRD.md:210` PLAN-1(Free 거래처 5개). 기존 거래처 목록 배너의 「요금제 알아보기」는 그대로.

### T2 — §7 88 회원 화면 금액 표기
- `app/views/app/referrals/index.html.erb:57` `number_to_currency(..., unit: "₩")` → 공용 헬퍼 `won`(`app/helpers/app/base_helper.rb:122`, "N,NNN원").
- 테스트: `test/controllers/app/referrals_controller_test.rb` — 대상 청구 금액이 "N,NNN원"으로 보이고 본문에 "₩"가 없다.
- 범위 밖(유지): 관리자 화면의 "₩"(`app/views/admin/dashboards/*`·`admin/members/show`·`admin/orders_helper`) — 관리자 콘솔 표기는 그대로 두기로 함.
- PRD: `PRD.md:387` DESIGN-3(금액은 tabular numerals).

### T3 — §7 89 리포트 차트·프로필 카드
- 원인(코드 분석): 월 라벨이 "2026.01"(7자, 약 36px)인데 390px에서는 한 칸이 약 19px라 서로 겹친다. 모바일에서는 막대 위 금액("220,000")도 항상 보여 더 넓게 겹친다.
- `app/views/app/reports/show.html.erb`(105~147행):
  - 좁은 화면(`<sm`): 월 라벨을 "1월"로 줄이고 금액은 만 원 단위 축약("110만")으로 바꾼다. 해가 바뀌는 12개월 구간을 알 수 있게 캡션에 기간을 적는다.
  - `sm` 이상: 지금처럼 "2026.01"·hover 금액 유지(두 렌더 — 기존 `hidden sm:inline` 패턴).
  - 12개 막대·접근성용 표(`sr-only`)는 그대로.
- `app/views/app/shared/_noti_digest_setting.html.erb`: 토글·「저장」 세로 쌓임의 간격을 `gap-1.5`에서 여유 있게(예: `gap-3` 이상) 벌린다. 390px에서도 터치 영역(최소 44px) 유지.
- 테스트: `test/system/app_mobile_layout_test.rb`에 390px 회귀 추가 — X축 라벨끼리·금액 라벨끼리 바운딩 박스가 겹치지 않고 figure 안에 들어간다(JS로 rect 비교), 1280px에서는 기존 라벨 유지. 빌드된 CSS에 의존하므로 Tailwind 재빌드 뒤 실행.
- PRD: `PRD.md:205` DASH-5(월간 수금 추이), `PRD.md:390` DESIGN-6(좁은 화면), `PRD.md:385~390` DESIGN-1~6.

## 파이프라인
- 규모 **Standard**: 파일은 뷰 4개지만 각각 몇 줄의 표시 수정이고 규칙·API·스키마 변동이 없다. 병렬 fan-out의 오버헤드가 이득보다 커서 단일 Developer가 3건을 한 번에 처리한다.
- Developer(절약) — 4개 뷰 수정 + T1·T2 컨트롤러 테스트 보강 + 정적 검증(`bin/rubocop` 변경 파일, `bin/rails zeitwerk:check`, 관련 테스트).
- Reviewer(절약, 읽기 전용) — `git diff` + PLAN-1·DESIGN-3·DESIGN-6·DASH-5 정합.
- Tester(절약) — 390px 겹침 회귀 시스템 테스트 작성·실행(T3), T1·T2 테스트 확인.
- 마무리: `bin/ci`, 로컬 서버 + ego-browser로 390px·1280px 스크린샷 확인, 체크리스트 §7 87·88·89·D-03-1·공통-5 갱신, `docs/OPERATIONS_LOG.md`.
- 호출 프로필(사용자 선택 2026-12-08 — lite): `badeuldon-developer-lite` → `badeuldon-reviewer-lite` → `badeuldon-tester-lite` (절약 모드).
- 사용자 결정: 다른 세션의 미커밋 파일은 그대로 두고 진행 · 차트는 라벨 축약(가로 스크롬 아님).

## 리스크·확인 필요
1. **다른 세션의 미커밋 변경이 같은 작업 트리에 있다** — `config/credentials.yml.enc`(검수 중 템플릿 코드 값 — 승인 전 커밋·배포 금지), `config/ci.rb`(bundler-audit 갱신 단계), 문서 4종, `.zcode/progress.json`. 이번 작업은 이 파일들을 건드리지 않는다. 커밋은 사용자 요청 시 **이번 작업 파일만** 따로 한다.
2. `.zcode/progress.json`·`_workspace/`를 다른 세션과 공유한다 — 직전 내용은 `tmp/backups/progress_before_s87-89_20261208.json`에 복사했고, 이번 산출물은 `_workspace/s87_89/`에 쓴다. 다른 세션에서 오케스트레이터를 동시에 돌리면 안 된다.
3. T3 설계 선택 — 라벨 축약(권장) 대신 차트를 가로로 스크롤하게 할 수도 있다.
4. 새 Tailwind 유틸리티 클래스는 빌드된 CSS 재빌드 뒤에야 화면·시스템 테스트에 반영된다.
