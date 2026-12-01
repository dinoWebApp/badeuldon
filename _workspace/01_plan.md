# 01_plan.md — 카드 등록 콜백이 포트원 SDK의 `billingKey` 응답을 처리하도록 수정

- 요청: `/badeuldon_orchestrator_lite` "카드 등록 콜백이 포트원 SDK의 billingKey 응답을 처리하도록 수정(PLAN-5·런칭 체크리스트 §7 52)" (2026-12-01)
- 파이프라인: **Full** (0→1→✋→2→3→4→5→(6)→7→8→9) · 실행 모드: **절약** (developer-lite / reviewer-lite / tester-lite)
- 규모 판정 근거: 돈 경로(빌링키 저장)의 로직 수정이면서 앱 파일 6개(컨트롤러·서비스·클라이언트·검증기 신설·JS·뷰 주석)·테스트 5개+를 건드리고, PRD에 구현 확정 문단이 필요하며, 실행 검증(부트·경로 응답)이 필요하다.

## 1. 배경 — 운영 실측(2026-12-01)

- 15:44 사용자가 iPhone Safari에서 U1-N으로 「카드 등록하기」 → KG이니시스 모바일 결제창에서 **인증서 요구 없이**(카드 번호·유효기간·생년월일만 입력 — 카드 비밀번호 없음) 빌링키가 발급됐다. 운영 웹 로그: `Started GET "/app/subscription/card_callback?billingKey=<48자>&transactionType=ISSUE_BILLING_KEY"`.
- 그런데 화면에는 `"카드 인증 정보(발급 토큰)가 없습니다"`가 뜨고 구독의 `pg_billing_key`는 그대로 빈 값이다(요금제 "카드 등록: 미등록"). 발급된 키는 포트원에는 남아 있다(아래 §2-4 실측 — `status "ISSUED"`).
- 원인: `App::SubscriptionsController#issue_token`은 `params[:issue_token]`·`params[:billingIssueToken]`만 읽고, `Subscriptions::UpgradeService#register_card`는 토큰이 없으면 거부하며, `PortOne::ClientService#issue_billing_key`는 `POST /billing-keys/confirm`(토큰 교환)만 부른다. JS 폴백(`portone_billing_controller.js:61`)도 `response.billingIssueToken ?? ""`를 넘긴다. **SDK의 기본 응답은 `billingKey`다.**
- PC에서는 KG이니시스 정책(결제창 빌링키 발급 시 PC 공인인증 필수) 때문에 인증서 없이는 발급 자체가 불가해 이 결함이 가려져 있었다(체크리스트 §7 51 — 별건·결정 대기). 이번 수정은 §7 52만 다룬다.
- 자동 테스트가 놓친 이유: SDK·리디렉션의 실제 응답 형태를 다루는 테스트가 없었다(대역·테스트가 토큰 경로만 가정). 11-25 결제 확정 검증 사고와 같은 유형.

## 2. 직접 확인한 외부 사실 (오케스트레이터가 원문·실측으로 확인 — 지시서에 그대로 쓴다)

1. **포트원 브라우저 SDK 스키마 원문** (`https://developers.portone.io/schema/browser-sdk.yml`, `IssueBillingKeyResponse`): "리디렉션 없이 빌링키 발급 UI가 표시된 경우 반환값" — 필드 `transactionType: "ISSUE_BILLING_KEY"`, `billingKey`(**빌링키 — 필수**, "수동 승인 사용시 'NEEDS_CONFIRMATION'으로 전달됩니다"), `billingIssueToken`(**선택** — "수동 승인 사용시 수동 승인 API 호출에 필요한 토큰입니다"), `code`, `message`. 즉 `billingIssueToken`은 수동 승인 모드에서만 나온다.
2. **SDK 번들(`cdn.portone.io/v2/browser-sdk.js`)의 리디렉션 조립 코드(원문)**:
   `for (let [u, m] of Object.entries(r)) d.searchParams.set(u, m); d.searchParams.set("billingKey", f.billingKey), f.billingIssueToken && d.searchParams.set("billingIssueToken", f.billingIssueToken), f.code && d.searchParams.set("code", f.code), f.message && d.searchParams.set("message", f.message), f.pgCode && …("pgCode"), f.pgMessage && …("pgMessage")`
   → 리디렉션 쿼리는 **성공: `billingKey`(+`transactionType`)**, 수동 승인 모드면 `billingKey=NEEDS_CONFIRMATION`과 `billingIssueToken`, **실패·취소: `code`·`message`·`pgCode`·`pgMessage`** (`errorCode`/`errorMessage`라는 이름은 없다).
3. **서버 REST API(포트원 공식 OpenAPI v2 원문)**:
   - `GET /billing-keys/{billingKey}?storeId=` — 빌링키 단건 조회. 200 응답은 `oneOf` [빌링키 삭제 완료 상태 건(`deletedAt` 필수) | 빌링키 발급 완료 상태 건(`deletedAt` 없음)]. 공통 필드: `status`, `billingKey`, `merchantId`, `storeId`, `methods[]`, `channels[]`(항목 `{ type: "채널 타입", id, key, name, pgProvider: "PG사 결제 모듈", pgMerchantId }` — required `type`·`pgProvider`·`pgMerchantId`), `customer{ id, name, email, phoneNumber, … }`, `customData`, `issueId`, `issueName`, `requestedAt`, `issuedAt`, `channelGroup{ id, name, isForTest }`, `pgBillingKeyIssueResponses[]`. `status`의 enum은 스펙에 없다.
   - `POST /billing-keys/confirm` — 빌링키 발급 수동 승인. 본문 `storeId?`, `billingIssueToken`(필수), `isTest?`, `skipWebhook?`. 200 응답 `billingKey`(필수). (기존 `issue_billing_key`와 일치.)
4. **실제 응답 실측(운영, 15:44에 발급된 키로 읽기 전용 조회 — 값은 출력하지 않음)**:
   - 최상위 키(심볼): `[:status, :billingKey, :merchantId, :storeId, :methods, :channels, :customer, :issueId, :issueName, :requestedAt, :issuedAt, :pgBillingKeyIssueResponses]` — **`channelGroup`은 응답에 없다(스펙과 다름 → 검증에 쓰지 않는다)**.
   - `status = "ISSUED"`, `issuedAt = "2026-12-01T06:44:05Z"`, `requestedAt = "2026-12-01T06:43:14Z"`, `deletedAt` 키 없음.
   - `customer = { id, name, email, phoneNumber }`, `customer.id == 구독.pg_customer_key` → true.
   - `channels`는 배열 1건: `{ type: "LIVE", id, key, name, pgProvider: "INICIS_V2", pgMerchantId }`, **`key == PortOne::ChannelKey.billing` → true**.
   - `issueName = "받을돈 정기결제 등록"`, `methods = [{ type, card }]`.
5. **클라이언트 파싱 규칙**: `PortOne::ClientService#parse`는 `JSON.parse(symbolize_names: true)` — 응답 해시의 키는 심볼이다(`PaymentVerifier` 주석의 전제와 같음).

## 3. 설계 (구현 지침)

- **컨트롤러** `App::SubscriptionsController#update`(GET `/app/subscription/card_callback`):
  - 입력 3종: `params[:billingIssueToken]`(또는 기존 `params[:issue_token]`) / `params[:billingKey]` / `params[:code]`+`params[:message]`.
  - 우선순위: **토큰이 있으면 토큰 경로, 없으면 `billingKey` 경로**. 둘 다 없으면 실패 안내(아래)로 요금제에 303.
  - 실패·취소 리디렉션(`code`가 있고 키·토큰이 없음): `alert: "카드 등록이 완료되지 않았습니다 (#{message})"` — message가 없으면 code. 토큰·키·code 모두 없으면 기존 문구 "카드 인증 정보(발급 토큰)가 없습니다"를 쓸 수 있으나, 더 읽기 쉬운 "카드 등록 정보가 없습니다. 다시 시도해 주세요"로 바꿔도 좋다(둘 중 하나를 테스트로 고정).
  - 서비스 호출 인자: `Subscriptions::UpgradeService.new(user: Current.user, action: :register_card, billing_key:, issue_token:).call`. 액션 본문 10줄 이내·Strong Parameters는 `params.expect`를 쓰지 않아도 되는 단일 값 읽기(`params[:x].presence`) 관례 유지.
- **서비스** `Subscriptions::UpgradeService#register_card`:
  1. 키 확보 — `billing_key`가 비어 있고 토큰이 있으면 `@client.issue_billing_key(issue_token:, channel_key:, customer_id:)`의 `:billingKey`.
  2. **검증** — `PortOne::BillingKeyVerifier.verify!(info: @client.get_billing_key(billing_key:), customer_id: subscription.pg_customer_key, channel_key: PortOne::ChannelKey.billing, live_channel: PortOne::ChannelKey.live_channel?)`.
  3. 통과 시에만 `subscription.activate!(billing_key:)`(동작 불변 — 체험 중 등록이면 `status active`, `current_period_end = max(오늘, 체험 종료) + 1개월`).
  4. 검증 실패·API 오류는 `UpgradeError`(사유만 — 키·토큰 값은 메시지·로그에 넣지 않음) + `Rails.logger.warn`(사유·회원 id만). 구독은 변경하지 않는다(fail-closed).
- **검증기 신설** `app/services/port_one/billing_key_verifier.rb` (`PortOne::BillingKeyVerifier` — ActiveRecord에 의존하지 않는 순수 Ruby 클래스, `PaymentVerifier` 선례):
  - `VerificationError(reason:, detail:)`, reasons: `malformed` / `customer_mismatch` / `channel_mismatch` / `env_mismatch` / `deleted` / `key_mismatch`.
  - 검증(전부 §2-4 실측 형태 기준, 모르는 형태는 전부 실패):
    ① `info`가 심볼 키 Hash일 것(문자열 키·배열·문자열·nil은 `malformed`) ② `info.dig(:customer, :id)`가 `customer_id`와 같을 것 ③ `info[:channels]`가 Array이고 그 중 `key == channel_key`인 항목이 있을 것 ④ 그 항목의 `type`이 환경 기대값과 같을 것(운영 `LIVE`, 그 외 `TEST` — `live_channel:` 인자로 받음. `PaymentVerifier`의 채널 종류 판정과 같은 기대값) ⑤ `info[:deletedAt]`이 없거나 nil일 것(삭제 완료 변형이면 `deleted`) ⑥ `info[:billingKey]`가 조회한 키와 같을 것.
  - `channelGroup`·`status` 값은 판정에 쓰지 않는다(실응답에 없음·enum 미공개).
- **클라이언트** `PortOne::ClientService#get_billing_key(billing_key:, store_id: default_store_id)` — `get_payment`와 같은 형태로 `GET /billing-keys/#{escape(billing_key)}?storeId=#{escape(store_id)}`. `issue_billing_key`(confirm)는 토큰 경로용으로 유지.
- **JS** `app/javascript/controllers/portone_billing_controller.js`:
  - Promise 응답에 `code`가 없으면: `response.billingIssueToken`이 있으면 `?billingIssueToken=`, 없으면 `response.billingKey`를 `?billingKey=`로 실어 콜백 URL로 이동(둘 다 없으면 "카드 등록 결과를 확인할 수 없습니다" 안내). 기존 `issue_token` 쿼리는 더 이상 쓰지 않아도 된다(컨트롤러가 수용하므로 남겨도 무해).
  - 실패 안내 문구를 "카드 등록에 실패했습니다"에서 **"카드 등록이 완료되지 않았습니다 (message ?? code)"**로(사용자가 직접 닫은 경우 — PC 실측 메시지 "사용자가 빌링키 발급을 취소하였습니다").
  - 주석을 실제 흐름대로 갱신. **import는 importmap 이름만**(`controllers/portone_shared`) — 상대 경로 금지(2026-11-27 운영 결함).
- **뷰 주석** `app/views/app/billings/show.html.erb` 117~121행의 흐름 주석을 실제와 맞게 갱신(표시 변경 없음). ERB 주석(`<%# %>`) 안에 `%>`·`<% end %>`를 넣지 않는다(2026-11-27 프로필 화면 결함).

## 4. 대상 파일 (예상)

| 구분 | 파일 | 변경 |
|:---|:---|:---|
| app | `app/controllers/app/subscriptions_controller.rb` | `update`·토큰/키/실패 입력 분기 |
| app | `app/services/subscriptions/upgrade_service.rb` | `register_card`·키 확정·검증·저장 |
| app | `app/services/port_one/client_service.rb` | `get_billing_key` 추가 |
| app(신설) | `app/services/port_one/billing_key_verifier.rb` | 검증기 |
| app | `app/javascript/controllers/portone_billing_controller.js` | 폴백 URL·문구·주석 |
| app | `app/views/app/billings/show.html.erb` | 주석만 |
| test | `test/services/port_one/billing_key_verifier_test.rb`(신설), `test/services/port_one/client_service_test.rb`, `test/services/subscriptions/upgrade_service_test.rb`, `test/controllers/app/subscriptions_controller_test.rb`, `test/test_helpers/fake_portone_client.rb` | 아래 §5 |
| 문서 | `PRD.md`(PLAN-5 구현 확정 문단·KG PC 인증서 제약 알려진 한계), `AGENTS.md`(운영 노트·진행 상황) | Phase 2·9 (오케스트레이터) |

마이그레이션·라우트 변경 없음.

## 5. 테스트 시나리오 (Rule ID: PLAN-5 — 카드 등록 결과 확정)

- 검증기: 정상(§2-4 실측 형태 그대로의 해시) / `customer.id` 불일치 / 채널 키 불일치 / `type` 불일치(운영에서 TEST, 비운영에서 LIVE) / `deletedAt` 있음 / `billingKey` 불일치 / 문자열 키 해시·`channels`가 배열 아님·nil → 전부 실패.
- 클라이언트: `get_billing_key`의 메서드·경로·쿼리(`client_service_test`의 HTTP transport stub 선례).
- 서비스: 키 경로(get_billing_key → 검증 → `activate!` — status active·키 저장·주기 기대값) / 토큰 경로(confirm → 검증 → `activate!`) / 검증 실패(4종) → `UpgradeError`·구독 불변 / `PortOne::ApiError` → `UpgradeError` / 토큰·키 모두 없음 → 안내.
- 컨트롤러: `billingKey` 쿼리 → 303 + notice / `billingIssueToken` 쿼리 → 303 + notice / `code`만 → 303 + alert(저장 없음) / 미로그인 → 로그인으로 / 타 회원의 키(customer 불일치 대역) → 저장 없음.
- 회귀: `test/system/javascript_controllers_load_test.rb`·`test/integration/javascript_importmap_test.rb` 통과, `bin/ci` 전체 통과, 시스템 테스트 전체.
- **대역 규칙**: `FakePortOneClient#get_billing_key`는 테스트가 준 해시를 그대로 돌려주고 **빠진 필드를 자동으로 채우지 않는다**. 실측 형태(§2-4)를 그대로 복사한 픽스처 해시 하나를 공용으로 두고 변형은 테스트 안에서 명시적으로 만든다.

## 6. 리스크

- 검증 조건이 실제 응답과 어긋나 정상 등록을 막을 수 있다 → 실측 응답으로 고정 테스트 + **배포 뒤 사용자가 휴대폰으로 실제 재등록**해 확인(J-04-1~3).
- 테스트 채널(로컬·CI)에서 `channels[].type`이 `"TEST"`인지는 미실측(운영 `LIVE`만 확인). 로컬에서 실제 등록은 하지 않는다(외부 실호출 금지) — 운영 실측으로 확인하고, 어긋나면 즉시 보고.
- 15:44에 발급된 미사용 빌링키 1건이 포트원에 남아 있다(우리 DB에는 없음·자동결제 영향 없음). 삭제 여부는 사용자 결정(범위 밖).

## 7. 범위 밖 (이번 런에서 하지 않는다)

- PC 공동인증서 제약(체크리스트 §7 51): QR 안내·다른 PG 채널·API 빌링키 발급 — 사용자 결정 대기. PRD에는 "알려진 제약"으로만 기록.
- 운영 배포·커밋: 사용자 요청 시 `badeuldon-git-deploy`.
- `LAUNCH_TEST_CHECKLIST.md`의 미커밋 변경(오늘의 테스트 기록)은 이번 변경에 포함하지 않는다 — 서브에이전트가 건드리지 않는다(백업: `tmp/backups/LAUNCH_TEST_CHECKLIST.md.*-before-orch`).

## 8. 에이전트 지시 요약

- **Developer (developer-lite)**: §2·§3·§4를 그대로 준다. "직접 확인한 사실"을 전제로 삼고 추측으로 바꾸지 않는다. 외부 스펙과 맞지 않는 점이 있으면 구현을 멈추고 보고. 수정은 Edit/Write만, git으로 워크트리 파일을 쓰거나 되돌리지 않는다, 테스트에서 포트원 실호출 금지.
- **Reviewer (reviewer-lite)**: PLAN-5 정합성·fail-closed(검증 우회 경로·토큰/키 우선순위·예외 처리)·대역이 운영 응답을 낙관적으로 만들지 않는지·JS·ERB 주석 함정·아키텍처(의존 방향·10줄).
- **Tester (tester-lite)**: §5 시나리오 + 실측 응답 형태 고정 테스트 + 회귀(`bin/ci`·시스템 테스트).
