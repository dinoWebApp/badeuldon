# T9 구현 산출물 — PC 카드 등록 전용 페이지·요금제 문구 (PLAN-5·Q40·§7 51·56)

## 변경 파일 목록

### 신규
- `/Users/gimgeonjun/products/badeuldon/app/controllers/app/card_registrations_controller.rb`
- `/Users/gimgeonjun/products/badeuldon/app/views/app/card_registrations/show.html.erb`
- `/Users/gimgeonjun/products/badeuldon/test/controllers/app/card_registrations_controller_test.rb`

### 수정
- `/Users/gimgeonjun/products/badeuldon/app/models/card_registration_token.rb`
- `/Users/gimgeonjun/products/badeuldon/app/controllers/app/subscriptions_controller.rb`
- `/Users/gimgeonjun/products/badeuldon/app/controllers/app/billings_controller.rb`
- `/Users/gimgeonjun/products/badeuldon/app/helpers/app/billings_helper.rb`
- `/Users/gimgeonjun/products/badeuldon/app/views/app/billings/show.html.erb`
- `/Users/gimgeonjun/products/badeuldon/app/javascript/controllers/card_registration_poll_controller.js`
- `/Users/gimgeonjun/products/badeuldon/test/models/card_registration_token_test.rb`
- `/Users/gimgeonjun/products/badeuldon/test/controllers/app/subscriptions_controller_test.rb`
- `/Users/gimgeonjun/products/badeuldon/test/controllers/app/billings_controller_test.rb`

*(건드리지 않음: `app/services/subscriptions/upgrade_service.rb`, `app/models/subscription.rb`, `app/services/port_one/billing_key_verifier.rb`, `app/controllers/concerns/allow_all_browsers.rb` — 기존 concern을 `include`만 함, routes/db/fixtures/문서)*

---

## 항목별 변경 요약

1. **토큰 모델·발행 (`CardRegistrationToken`, `App::SubscriptionsController#create_card_registration_token`)**
   - `CardRegistrationToken.issue_for!` 트랜잭션 내부에서 같은 회원의 기존 사용 가능 토큰을 일괄 무효화(`revoke_active_for!`)해 한 번에 하나만 유효하도록 보장.
   - `CardRegistrationToken.find_by_plain`·`#used?`·`#expired?` 및 `CardRegistrationToken.qr_svg_data_uri(url)` (`rqrcode` SVG Base64 data URI) 추가.
   - `POST /app/subscription/card_registration_tokens`(로그인 필요): 이미 활성/체험 구독에 카드가 등록된 경우 422 반환, 그 외 201 JSON `{ url, qr_data_uri, expires_in_hours: 24 }`.

2. **PC 요금제 화면 QR·폴링 (`App::BillingsController#show`, `app/views/app/billings/show.html.erb`, `card_registration_poll_controller.js`)**
   - `App::BillingsController#show`에 `format.json` 추가 → `{ card_registered: @subscription.pg_billing_key.present? }`.
   - 요금제 카드 등록 섹션을 UA 스니핑 없이 CSS 반응형 분기:
     - 넓은 화면(`hidden md:block`): 「QR로 카드 등록하기」 버튼 → 토큰 발행 → QR 이미지·링크 복사·`"휴대폰 카메라로 스캔해 주세요. 링크는 24시간 동안 한 번만 쓸 수 있습니다."` 표시 + 3초 간격 폴링 → `card_registered: true` 감지 시 `"카드 등록이 완료되었습니다."` 배너 표시 후 Turbo/페이지 새로고침으로 등록란 제거 및 최신 상태 반영.
     - 좁은 화면(`md:hidden`): 기존 `portone-billing` 「카드 등록하기」 유지.

3. **비로그인 토큰 페이지 (`App::CardRegistrationsController#show`, `app/views/app/card_registrations/show.html.erb`)**
   - `allow_unauthenticated_access` + `include AllowAllBrowsers`(카카오톡 인앱 등 구형 WebView 허용) + `rate_limit`(IP당 30회/10분).
   - 상태별 분기:
     - 유효 토큰 & 카드 미등록(`:ready`, 200): `"받을돈 Plus 카드 등록"` + 발행인 표시명 + `portone-billing` 위젯(콜백 URL = `/card_registrations/:token/callback`).
     - 사용 완료된 토큰 또는 이미 활성/체험 카드 등록 완료(`:completed`, 200): `"카드 등록이 완료되었습니다."` + `"PC 화면으로 돌아가 주세요."`
     - 미존재·만료·재발급 무효화 토큰(`:invalid`, 410 Gone): `"링크가 만료되었거나 이미 사용되었습니다. PC 화면에서 다시 발급해 주세요."`

4. **비로그인 콜백 (`App::CardRegistrationsController#callback`, `App::SubscriptionsController::CardCallback`)**
   - 로그인 콜백과 비로그인 콜백의 공통 로직(`execute_card_registration!`, 파라미터 추출, 쿠폰 감사 기록, 실패 안내)을 `App::SubscriptionsController::CardCallback` concern으로 공유해 중복 제거.
   - 기존 `Subscriptions::UpgradeService(action: :register_card)`·`PortOne::BillingKeyVerifier`·재등록 가드를 수정 없이 그대로 호출.
   - 성공 시 빌링키 저장 + 쿠폰 예약 감사 기록 + `token_record.consume!` → PRG 303으로 완료 화면 표시.
   - 사용자 취소(`code`에 `CANCEL` 또는 `message`에 `취소`)는 토큰을 소비하지 않고 `"결제창을 닫았습니다. 다시 시도할 수 있습니다."` 안내로 재시도 허용.
   - 검증 실패·재등록 가드·만료/무효 토큰(410)은 포트원 저장 없이 거부.

5. **요금제 상태별 문구 (`App::BillingsHelper`, `app/views/app/billings/show.html.erb`, §7 56)**
   - 해지(`cancelled`) + 카드 보유: `"카드 등록: 완료 — 자동 결제 정지(yyyy-mm-dd까지 이용)"`
   - 체험 중 카드 등록(`trialing_with_card?`): `"Plus 체험 중 ~ yyyy-mm-dd, 그 뒤 자동 결제(매월 9,900원)"` (배지 `"Plus 체험 중"`, 카드 등록 줄 `"카드 등록: 완료 — 체험 종료(yyyy-mm-dd) 후 자동 결제 예정"`)
   - 활성(`active`) + 카드 보유: `"카드 등록: 완료 — 자동 결제 이용 중(다음 결제일 yyyy-mm-dd)"`

6. **보안·noindex (SURF-3)**
   - `App::CardRegistrationsController` 전 액션에 `X-Robots-Tag: noindex, nofollow` 응답 헤더 및 뷰 `<meta name="robots" content="noindex, nofollow">` 출력(`unless noindex?`로 3-S 통합 후 중복 방지).
   - 평문 토큰·빌링키 값은 로그·플래시에 남기지 않음.

---

## UX 흐름

1. **PC 요금제 화면**: 카드 미등록 회원이 `/app/billing` 접속 → 「QR로 카드 등록하기」 클릭 → 서버가 24시간·1회용 토큰 발급(이전 활성 토큰 무효화) → 화면에 QR·전용 링크 표시 및 3초 폴링 시작.
2. **휴대폰(비로그인)**: 카메라/인앱 브라우저로 QR 스캔 → `/card_registrations/:token` 진입(로그인 없이) → 「카드 등록하기」 → 포트원 모바일 빌링키 결제창(공동인증서 불필요) → `/card_registrations/:token/callback` → `UpgradeService`+`BillingKeyVerifier` 검증·저장 → 토큰 `consume!` → `"카드 등록이 완료되었습니다. PC 화면으로 돌아가 주세요."` 표시.
3. **PC 자동 반영**: 폴링(`GET /app/billing.json`)이 `card_registered: true` 수신 → `"카드 등록이 완료되었습니다."` 표시 → 1.2초 후 Turbo 새로고침으로 등록란 제거 및 상태별 요금제 문구 표시.
4. **모바일 요금제 화면**: `md:hidden` 영역으로 기존 「카드 등록하기」 버튼 직접 사용.

---

## 테스트 및 정적 점검 결과

- **소유 테스트 5파일**: `65 runs, 443 assertions, 0 failures, 0 errors, 0 skips`
  - `test/models/card_registration_token_test.rb`
  - `test/controllers/app/subscriptions_controller_test.rb`
  - `test/controllers/app/subscriptions_coupon_test.rb`
  - `test/controllers/app/billings_controller_test.rb`
  - `test/controllers/app/card_registrations_controller_test.rb`
- **JS importmap 가드**: `test/integration/javascript_importmap_test.rb` — `2 runs, 12 assertions, 0 failures`
- **RuboCop**: 변경·신규 Ruby 9파일 검사 — `0 offenses`
- **Zeitwerk**: `bin/rails zeitwerk:check` — 통과

---

## 3-S 통합 메모
- **Tailwind 리빌드 필요**: `app/views/app/billings/show.html.erb`에 `md:block`, `md:hidden` 사용(현재 `app/assets/builds/tailwind.css` 미포함 — T2의 `sm:table-cell`과 함께 3-S에서 리빌드).
- **SURF-3 전역 목록 동기화(권장)**: `ApplicationHelper::NOINDEX_PATH_PREFIXES`와 `public/robots.txt`에 `"/card_registrations/"` 추가 권장(현재 컨트롤러 헤더·뷰 메타는 이미 독립 출력 중이며 `unless noindex?`로 중복 방지됨).

## 운영 배포 후 실측할 것
1. PC 브라우저(≥768px) `/app/billing`에서 「QR로 카드 등록하기」 클릭 → QR 스캔·링크 복사 정상 동작 및 3초 폴링 요청 확인.
2. iOS Safari·Android Chrome·카카오톡 인앱 브라우저에서 QR 스캔 → 비로그인 토큰 페이지 200 렌더 → 포트원 모바일 카드 등록 → 콜백 검증 통과·토큰 소비·완료 화면 확인.
3. 휴대폰 등록 완료 직후 PC `/app/billing`이 자동으로 완료 배너 표시 후 새로고침되어 등록란이 사라지고 상태별 요금제 문구(체험 중 등록 / 활성 / 해지)가 정확히 표시되는지 확인.
4. 완료된 링크 재오픈 시 `"카드 등록이 완료되었습니다."` 표시 및 만료/재발급 이전 링크 오픈 시 410 안내 확인.
