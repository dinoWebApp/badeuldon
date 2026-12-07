# T9 — PC 카드 등록 전용 페이지·요금제 문구 (절약 Developer 지시서)

배치: 런칭 테스트 결함 일괄 수정(병렬·절약). 계획 `_workspace/01_plan.md`, 결정 기록 `PRD.md` **Q40**(필독 — 사용자가 2026-12-02 결정한 UX 그대로). 관련 Rule: PLAN-5(카드 등록·결제 확정)·AUTH-7류 비로그인 페이지의 noindex.
목적: PC에서 카드 등록이 KG이니시스 공동인증서 때문에 막히는 문제를 **QR·24시간 1회용 토큰 페이지**로 풀고, 요금제 화면 문구를 상태별로 바로잡는다.

## 소유권 화이트리스트(이것만 수정)
`app/controllers/app/card_registrations_controller.rb`(신규 — 라우트는 T0이 이미 반영: `GET /card_registrations/:token`→`show`, `/callback`→`callback`), `app/models/card_registration_token.rb`(T0 생성 — 메서드 추가만), `app/views/app/card_registrations/*`(신규), `app/controllers/app/subscriptions_controller.rb`, `app/controllers/app/billings_controller.rb`(JSON 응답 추가), `app/views/app/billings/*`, `app/javascript/controllers/portone_billing_controller.js`, `card_registration_poll_controller.js`(T0 스텁을 채운다), `app/controllers/concerns/allow_all_browsers.rb`(새 컨트롤러 등록만), 관련 테스트(`test/controllers/app/subscriptions_*`, `billings_*`, 신규 `card_registrations_controller_test.rb`, `test/models/card_registration_token_test.rb`).
**건드리면 안 되는 것**: `app/services/subscriptions/upgrade_service.rb`·`app/models/subscription.rb`(T8 — **`register_card`는 호출만, 수정 금지**), `app/services/port_one/billing_key_verifier.rb`(수정 금지 — 그대로 사용), routes/db/문서.

## 현황(읽고 시작할 파일)
- `SubscriptionsController#card_callback`: 토큰 우선·없으면 `billingKey` → `UpgradeService(action: :register_card)`(저장 전 `PortOne::BillingKeyVerifier` 검증·재등록 가드 포함) → 성공 303 요금제 화면, 실패·취소는 안내. 로그인 필요(`require_authentication`).
- `portone_billing_controller.js`: 섹션의 data 값(store id·채널 키·customer key)으로 `PortOne.requestIssueBillingKey` → 리디렉션 `callbackUrl`(= `/app/subscription/card_callback`).
- 요금제 화면(`app/views/app/billings/show.html.erb`): `pg_billing_key.blank?`일 때만 등록 섹션. 해지 뒤에도 "카드 등록: 완료 — 자동 결제로 이용 중", 체험 중 등록 뒤 "결제 주기 12-15~01-15"만 보임(§7 56).
- QR: `rqrcode` 젬이 이미 있다(관리자 TOTP QR) — 재사용. 토큰 모델 `CardRegistrationToken.issue_for!(user, ttl: 24.hours)`(원문 반환)·`.lookup(plain)`·`#usable?`·`#consume!`는 T0이 만들었다(있으면 그대로, 없으면 산출물에 적고 최소 구현).

## 변경 항목
1. **토큰 발행** — `POST /app/subscription/card_registration_tokens`(로그인): `CardRegistrationToken.issue_for!(current_user)` → QR(SVG data URI, `rqrcode`) + URL을 JSON/ Turbo 응답. 같은 회원의 사용 가능한 이전 토큰은 무효화(used_at)해 한 번에 하나만.
2. **요금제 화면(PC)** — 넓은 화면(`md:` 이상)에서 「QR로 카드 등록하기」 버튼: 누르면 토큰 발행 → QR과 "휴대폰 카메라로 스캔해 주세요. 링크는 24시간 동안 한 번만 쓸 수 있습니다." 표시 + 폴링 시작(`card-registration-poll` 컨트롤러가 3초마다 `GET /app/billing.json`을 호출, `card_registered: true`가 오면 "카드 등록이 완료되었습니다." 안내로 바꾸고 등록 섹션 교체/Turbo 새로고침). 좁은 화면은 지금처럼 바로 「카드 등록하기」(기존 `portone-billing` 섹션). UA 스니핑 없이 CSS 분기.
3. **토큰 페이지** `GET /card_registrations/:token`(비로그인, noindex — `allow_unauthenticated_access`/`AllowAllBrowsers` 등록): 토큰이 유효하면 "받을돈 Plus 카드 등록"(발행인 표시명) + 「카드 등록하기」 버튼(`portone-billing` 섹션 재사용 — customer key·채널 키·store id는 토큰의 회원 구독에서, **콜백 URL만 `/card_registrations/:token/callback`**), 만료·사용 완료면 "링크가 만료되었거나 이미 사용되었습니다. PC 화면에서 다시 발급해 주세요." 이미 완료된 토큰으로 다시 열면 "카드 등록이 완료되었습니다." 안내.
4. **콜백** `GET /card_registrations/:token/callback`(비로그인): `code`/`message` 실패·취소 → 토큰 페이지에 안내(사용자 취소 "결제창을 닫았습니다. 다시 시도할 수 있습니다."). 성공(`billingKey` 또는 토큰) → **기존 `card_callback`의 성공 로직을 그대로 재사용**(컨트롤러 간 중복 금지 — `SubscriptionsController`의 해당 부분을 모듈/서비스 호출로 빼서 공유하거나 `UpgradeService(action: :register_card)` + verifier 경로를 호출) → 토큰 `consume!` → "카드 등록이 완료되었습니다. PC 화면으로 돌아가 주세요." 재등록 가드(이미 등록된 활성 구독)·검증 실패는 기존 안내.
5. **요금제 문구(§7 56)** — 상태별: 해지(cancelled)면 "카드 등록: 완료 — 자동 결제 정지(yyyy-mm-dd까지 이용)", 체험 중 등록이면 "Plus 체험 중 ~ yyyy-mm-dd, 그 뒤 자동 결제(매월 9,900원)", 활성이면 "자동 결제 이용 중(다음 결제일 yyyy-mm-dd)". 표현은 헬퍼(`billings_helper`).
6. 토큰·빌링키 값은 로그에 남기지 않는다. 토큰 페이지의 `noindex` 메타와 `robots` 처리(SURF-3 — `/app`·`/b/*`·`/admin`과 같은 방식)를 확인해 반영.

## 테스트(실행: 해당 파일만 — 포트원은 `with_portone_client` stub, 실호출 절대 금지)
토큰 발행(로그인 필요·이전 토큰 무효화), 토큰 페이지 200/만료·사용 완료 410 또는 안내 화면, 콜백 성공(키 저장·토큰 used·재사용 거부)·실패·취소, 요금제 JSON(`card_registered`), 문구 분기 3종, 비로그인 콜백에서 verifier 실패 시 저장 안 됨.

## 검증·산출물
- `bin/rubocop`(변경 파일) 0 에러, `bin/rails test <소유 테스트 파일들>`, `bin/rails zeitwerk:check`.
- `_workspace/parallel/T9/03_implementation.md`: 변경 파일·항목별 요약·UX 흐름·테스트 결과·운영 실측할 것(PC에서 QR → 휴대폰 등록 → PC 완료 표시).

## 공통 제약
- git 명령으로 워크트리 파일을 쓰거나 되돌리지 않는다(`git show HEAD:`·`git checkout`·`git restore`·`git stash` 금지). 수정은 Edit/Write 도구만.
- 화이트리스트 밖 수정 금지. 전체 테스트·서버 부트 금지. 픽스처 수정 금지·고정 미래 날짜 금지.
- 들여쓰기 2칸·RuboCop 0 에러·JS import는 importmap 이름만·컨트롤러 액션 10줄 이내·뷰에서 쿼리 금지. 커밋·푸시 금지.
