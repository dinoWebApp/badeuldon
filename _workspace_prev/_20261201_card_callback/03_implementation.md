# 03_implementation.md — 카드 등록 콜백이 포트원 SDK의 `billingKey` 응답을 처리하도록 수정

- 구현: Developer (2026-12-01) · Rule ID: **PLAN-5**(카드 등록 결과 확정) · 마이그레이션·라우트 변경 없음
- 전제: `01_plan.md` §2(포트원 원문·운영 실측)를 그대로 사용 — 어긋나는 점은 발견되지 않았다(아래 "우려사항"에 지시서 대비 미세 조정 2건 기록).

## 1. 변경 파일 목록

| 파일 | 변경 |
|:---|:---|
| `app/services/port_one/billing_key_verifier.rb` | **신설** — 빌링키 확정 검증기(순수 Ruby, PaymentVerifier 선례 스타일) |
| `app/services/port_one/client_service.rb` | `get_billing_key` 추가(GET `/billing-keys/{키}?storeId=`) |
| `app/services/subscriptions/upgrade_service.rb` | 생성자 `billing_key:` 추가 · `register_card` 재작성(토큰 우선 키 확정 → 재조회 검증 → 통과 시에만 `activate!`) · `verify_billing_key!` 신설(VerificationError·ApiError → UpgradeError, 로그에 사유·회원 id만) |
| `app/controllers/app/subscriptions_controller.rb` | `update` — 토큰/키/code 분기 · `billing_key`·`card_callback_alert` 헬퍼 · 헤더 주석 갱신(액션 본문 6줄+rescue) |
| `app/javascript/controllers/portone_billing_controller.js` | Promise 폴백이 `billingIssueToken` 우선 → 없으면 `billingKey`를 쿼리로 전달 · 실패 문구 "카드 등록이 완료되지 않았습니다 (…)" · 미확인 결과 안내 · 주석 갱신(import는 importmap 이름 유지) |
| `app/views/app/billings/show.html.erb` | 117~121행 흐름 주석만 갱신(표시 변경 없음, `%#` 안 `%>`·`<% end %>` 없음) |
| `test/test_helpers/fake_portone_client.rb` | `issued_billing_key` 빌더(2026-12-01 운영 실측 형태 그대로 — channelGroup 없음·status "ISSUED") · `get_billing_key` 대역(테스트가 준 해시 그대로 반환, 자동 보강 없음) |
| `test/services/port_one/billing_key_verifier_test.rb` | **신설** — 10테스트(정상 TEST/LIVE, customer·채널·환경·deletedAt·키 불일치, 문자열 키·비배열 channels·nil·문자열, TypeError 방어) |
| `test/services/port_one/client_service_test.rb` | `get_billing_key` GET 경로·쿼리·멱등 키 부재 + 404 정규화 2건 |
| `test/services/subscriptions/upgrade_service_test.rb` | 키 경로·토큰 경로(재조회 호출 단언 포함)·둘 다 없음·검증 실패 4종(키 값 비노출 단언)·조회 ApiError·발급 ApiError |
| `test/controllers/app/subscriptions_controller_test.rb` | billingKey 쿼리·billingIssueToken 쿼리(NEEDS_CONFIRMATION+토큰)·code만·모두 없음·미로그인·타 회원 고객 키(customer 불일치) — `with_portone_channel_keys`로 채널 키·환경 밀봉 |
| `test/controllers/app/subscriptions_coupon_test.rb` | 기존 3건을 검증 통과형 조회 응답+밀봉으로 갱신(동작 불변) |
| `test/f_plan_review_fix_test.rb` | 빈 콜백 alert 단언을 새 문구로 1줄 갱신 |

## 2. 요약

SDK 기본 응답 `billingKey`(및 실패·취소 `code`/`message`)를 콜백이 수용하고, 저장 전에 포트원 재조회(`get_billing_key`)로 고객·정기결제 채널·환경(LIVE/TEST)·삭제 여부·키 대조를 검증한 뒤 통과 시에만 `subscription.activate!` 한다(fail-closed — 검증 실패·API 오류 시 구독 불변, 안내는 사유 라벨만, 키·토큰 값은 로그·메시지에 노출하지 않음). PC Promise 폴백 JS도 `billingIssueToken` 우선 → `billingKey`로 전달한다.

## 3. Rule ID 매핑 (PLAN-5)

- **카드 등록 결과 확정**: 컨트롤러 `update`가 SDK 리디렉션 3형태(성공 billingKey / 수동 승인 NEEDS_CONFIRMATION+billingIssueToken / 실패 code·message)를 수용 — §3 설계 그대로. `errorCode`/`errorMessage`는 존재하지 않음이 확인된 대로 code·message만 읽는다.
- **검증기 6조건**: 심볼 키 Hash → customer.id 대조 → channels[].key 대조 → type 환경 기대값(`live_channel == true` ? LIVE : TEST, `== true` 비교) → deletedAt 부재 → billingKey 교차 대조. `status`·`channelGroup`은 판정에 쓰지 않는다(실응답 부재·enum 미공개).
- **발송·결제 무결성 기존 규칙 유지**: `activate!` 자체 무변경, 쿠폰 감사(`record_coupon_redeemed_audit`) 유지, TEST 환경 실호출 가드는 ClientService `request` 내 그대로 작동.

## 4. 실행 결과

- `bin/rails test` (변경 6파일): **81 runs, 0 failures, 0 errors**
- `bin/rubocop app test`: **413 files, no offenses**
- `bin/rails zeitwerk:check`: "Otherwise, all is good!"
- `test/integration/javascript_importmap_test.rb`: 2 runs, 0 failures (JS 변경 회귀)
- `bin/ci`·전체 테스트·시스템 테스트는 오케스트레이터·Tester 몫(실행하지 않음). 포트원 실호출 없음 — 모든 테스트가 `with_portone_client`/HTTP transport stub/채널 키 밀봉 경유.

## 5. 지시서 대비 미세 조정 (리뷰어 집중 지점)

1. **검증기 `verify!` 시그니처에 `billing_key:` 인자를 추가했다** — 지시서의 서비스 호출 예시에는 없었지만 ⑥(info[:billingKey] ↔ 전달된 키 대조) 구현에 필요. 서비스 호출은 `verify!(info:, billing_key:, customer_id:, channel_key:, live_channel:)`.
2. **토큰 우선을 서비스에서 재확정** — 수동 승인 모드 리다이렉트는 `billingKey=NEEDS_CONFIRMATION`과 토큰이 동시에 온다(§2-2). 처음 구현은 `@billing_key.presence ||` 순서라 NEEDS_CONFIRMATION을 키로 재조회해 실패했고(테스트가 잡음), `@issue_token.present? ? 발급 : 키`로 수정. 컨트롤러의 분기(토큰·키 모두 없으면 안내)와 합쳐 §3 우선순위 "토큰이 있으면 토큰 경로"를 정확히 따른다.
3. **channels 배열 아님의 사유는 `channel_mismatch`로 떨어진다** — 지시서의 reasons 목록에 어느 사유로 갈지 명시가 없어 ③(채널) 검사 안에서 처리(malformed는 최상위 Hash 형태 전용). type 누락 항목은 `env_mismatch`(fail-closed).
4. 컨트롤러·서비스·검증기의 안내 문구: 빈 요청 "카드 등록 정보가 없습니다. 다시 시도해 주세요" / 검증 실패 "카드 등록이 완료되지 않았습니다 (사유 라벨)" / API 실패 "카드 등록에 실패했습니다 (포트원 메시지)" — 지시서 문구 그대로.

## 6. 우려사항

- 테스트 채널(로컬·CI)에서 실제 `channels[].type == "TEST"`인지는 미실측(§6 리스크 유지) — 배포 뒤 사용자 휴대폰 재등록(J-04-1~3)로 확인 필요. 어긋나면 env_mismatch로 정상 등록이 막히므로 그때 즉시 보고.
- 검증기가 `status` 값을 전혀 보지 않는다 — `deletedAt`·키·채널·고객 대조로 무결성은 확보되지만, 미래에 포트원이 실패 상태의 발급 건을 다른 형태로 반환하면 malformed(키·customer 누락)로 실패해 안전 쪽이다.
- 15:44에 발급된 미사용 빌링키 1건은 포트원에 그대로 남아 있다(범위 밖 — 사용자 결정).

## 2차(리뷰 반영 — 2026-12-01)

`05_review.md`의 C-1·W-1·W-2·O-1을 최소 범위로 반영했다.

### 변경 파일·내용

| 파일 | 변경 |
|:---|:---|
| `app/services/subscriptions/upgrade_service.rb` | **C-1** `register_card` 선두(`resolve_subscription` 직후, 포트원 호출 전)에 `pg_billing_key.present? && (active? || trialing?)` 가드 추가 → `UpgradeError("이미 등록된 카드가 있습니다")`. 해지(`cancelled`) 상태 재등록 및 키 없는 `free`/`expired`는 기존대로 허용 |
| `app/controllers/app/subscriptions_controller.rb` | **W-1** `card_callback_alert`에서 `params[:message].to_s.squish.truncate(100)` 절단(빈 값이면 `params[:code]`). **W-2** `billing_key`에서 `"NEEDS_CONFIRMATION"`을 키 없음(nil)으로 처리하고, `update` 조기 리다이렉트 조건을 `issue_token.blank? && (billing_key.blank? || params[:code].present?)`로 보강해 `code`+`billingKey=undefined` 시 포트원 조회 없이 실패 안내로 흡수 |
| `app/javascript/controllers/portone_billing_controller.js` | **W-2** Promise 폴백에서 `response.billingKey`가 `"NEEDS_CONFIRMATION"`·`"undefined"`이거나 비어 있으면 서버로 보내지 않고 `"카드 등록 결과를 확인할 수 없습니다"` 알림으로 종료(토큰 우선 유지) |
| `app/services/port_one/billing_key_verifier.rb` | **O-1** `verify_customer!`에 `@customer_id.present?` 조건 추가(`nil == nil` 통과 차단) |
| `test/services/subscriptions/upgrade_service_test.rb` | **C-1** 활성 Plus+키 보유 재등록 거부(API 호출 0·주기/키 불변) 및 `trialing`(키 없음)·`cancelled`(키 있음·기존 주기 종료 뒤 연장)·`expired`(Free) 등록 허용 2테스트 추가 |
| `test/controllers/app/subscriptions_controller_test.rb` | **C-1** 활성 Plus `card_callback` 재호출 거부(303·주기 불변), **W-1** 300자+HTML `message` 절단·원문 유지, **W-2** `code`+`billingKey=undefined` 및 `billingKey=NEEDS_CONFIRMATION` 단독 차단 4테스트 추가 |
| `test/services/port_one/billing_key_verifier_test.rb` | **O-1** 기대 `customer_id` 빈 값(`nil`/`""`) 시 `customer_mismatch` 실패 1테스트 추가 |

### 실행 결과

- `bin/rails test test/services/subscriptions/upgrade_service_test.rb test/controllers/app/subscriptions_controller_test.rb test/services/port_one/billing_key_verifier_test.rb test/integration/javascript_importmap_test.rb` → **58 runs, 439 assertions, 0 failures, 0 errors**
- `bin/rubocop` (변경 Ruby 6파일) → **6 files inspected, no offenses detected**
- `bin/rails zeitwerk:check` → `"Otherwise, all is good!"`

