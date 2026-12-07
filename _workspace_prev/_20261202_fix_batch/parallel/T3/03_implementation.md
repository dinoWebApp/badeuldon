# T3 구현 보고서 — 가입·계정 (절약 Developer)

- 배치: 런칭 테스트 결함 일괄 수정(병렬·절약) — T3
- 관련 Rule ID / 결정 기록: AUTH-1, AUTH-9, SALES-2, SALES-3, Q39
- 수정 범위: 화이트리스트 7파일만 수정(`config/routes.rb`, `db/**`, `config/locales/**`, `test/fixtures/**`, `app/views/passwords/**`, 문서 3종 무변경)

## 변경 파일 목록

1. `app/controllers/registrations_controller.rb`
2. `app/models/user.rb`
3. `app/views/registrations/new.html.erb`
4. `app/javascript/controllers/phone_verification_controller.js`
5. `test/models/user_test.rb`
6. `test/controllers/registrations_controller_test.rb`
7. `test/controllers/registrations_phone_referral_test.rb`

## 항목별 변경 요약

### 1. §7 47 — 추천 코드 없는 가입의 `NoMethodError` 및 실패 감사 로그 제거 (SALES-3)
- `app/controllers/registrations_controller.rb`: `attach_referral!(referral_code)` 첫 줄에 `return if referral_code.blank?` 추가. 추천 코드 없이(nil 또는 공백) 정상 가입할 때 추천 조회·쿠폰 부착·오류 로그·`referral_attribution_failed` 감사 로그를 남기지 않고 즉시 반환한다.
- 테스트(`test/controllers/registrations_phone_referral_test.rb`): 추천 코드 공백 및 nil 가입에서 `AuditLog.where(action: %w[referral_attribution_failed coupon_attach_failed])` 미증가와 `Rails.logger.error`에 `NoMethodError`/`referral attach failed` 부재를 검증.

### 2. §7 43 — `rate_limit` 캐시 키 분리 (AUTH-9)
- `app/controllers/registrations_controller.rb`: `create`의 `rate_limit`에 `name: "signup"`, `send_phone_code`/`verify_phone_code`의 `rate_limit`에 `name: "phone_code"` 지정(Rails 8.1 다중 `rate_limit` 관례). 두 버킷이 `rate-limit:registrations:signup:<by>`와 `rate-limit:registrations:phone_code:<by>`로 분리된다.
- 테스트(`test/controllers/registrations_controller_test.rb`): `phone_code` 한도(20회/1시간)를 소진(21회째 429 확인)한 뒤에도 `POST /registration`이 429나 rate_limit 리다이렉트에 걸리지 않고 정상 가입(303)됨을 검증.

### 3. §7 41 — 가입 실패 재렌더 시 휴대폰 인증 완료 상태 유지 (AUTH-9)
- `app/controllers/registrations_controller.rb`:
  - `new`에서 `@phone_verified = false`, `signup_ready?`에서 `@phone_verified = phone_verified?`를 1회 산출(뷰 DB 쿼리 없음).
  - 모델 검증 실패(`render_validation_failure`) 시 휴대폰 필드 자체 오류(`@user.errors[:phone]` — 예: 중복 번호)가 있을 때만 `@phone_verified = false`로 풀어 번호를 수정·재인증할 수 있게 하고, 그 외 실패(짧은 비밀번호·이메일 중복·비밀번호 확인 불일치·추천 코드 오류)에서는 `@phone_verified = true`를 유지.
  - `session.delete(:verified_phone)`은 기존대로 `complete_signup!`(가입 성공 시)에서만 실행됨을 확인.
- `app/views/registrations/new.html.erb`:
  - 컨트롤러 루트에 `data-phone-verification-verified-value="<%= @phone_verified ? "true" : "false" %>"` 추가.
  - `@phone_verified`가 참이면 HTML 초기 렌더에서도 제출 버튼 활성(`disabled: !@phone_verified`), 전화번호 `readonly`, 인증번호 받기 버튼 `disabled`, 상태 문구 `"휴대폰 인증이 완료되었습니다."`를 반영.
- `app/javascript/controllers/phone_verification_controller.js`:
  - `static values = { verified: { type: Boolean, default: false } }` 추가.
  - `connect()`에서 `this.verified = this.verifiedValue`로 초기화하고 참이면 `applyVerifiedState()`로 제출 버튼 활성·입력 잠금·"휴대폰 인증이 완료되었습니다." 상태를 복원(`verify()` 성공 경로와 공용). `send()`에도 `this.verified` 가드 추가.
- 테스트(`test/controllers/registrations_controller_test.rb`, `test/controllers/registrations_phone_referral_test.rb`):
  - 비밀번호 오류·만료 추천 코드로 422 재렌더 시 `data-phone-verification-verified-value="true"`·제출 버튼 활성 유지 및 재인증 없는 재제출 가입 성공(303) 검증.
  - 번호 변경·30분 만료·중복 번호 오류 시 `verified-value="false"`로 해제됨을 검증.

### 4. §7 40 (Q39) — 비밀번호 최소 8자 검증 및 가입 화면 안내 (AUTH-1)
- `app/models/user.rb`: `validates :password, length: { minimum: 8, too_short: "비밀번호는 8자 이상이어야 합니다" }, allow_nil: true` 추가.
  - `has_secure_password`의 빈 비밀번호 검증(`"비밀번호를 입력해 주세요."`) 및 72자 상한 검증과 충돌하지 않으며, 비밀번호를 바꾸지 않는 기존 회원 `update`는 `allow_nil: true`로 통과하고 기존 짧은 해시 로그인(`authenticate`)도 막지 않는다.
- `app/views/registrations/new.html.erb`: 비밀번호·확인 입력란에 `minlength: 8`, 비밀번호 입력란에 `placeholder: "8자 이상 입력해 주세요"` 및 보조 안내 `<p>8자 이상 입력해 주세요.</p>` 추가.
- 테스트(`test/models/user_test.rb`, `test/controllers/registrations_controller_test.rb`): 7자 거부(`"비밀번호는 8자 이상이어야 합니다"`), 8자 통과, 기존 4자 해시 계정 로그인·프로필 수정 허용 및 비밀번호 변경 시 8자 강제 검증, 가입 폼 안내/속성 검증.

### 5. §7 42 — 휴대폰 번호 중복 안내 문구 명확화 (AUTH-9)
- `app/models/user.rb`: `validates :phone, uniqueness: { allow_blank: true, message: "이미 가입된 휴대폰 번호입니다" }` 지정. 다른 오류와 함께 노출되어도 항목이 명확히 구분된다.
- 테스트(`test/models/user_test.rb`, `test/controllers/registrations_phone_referral_test.rb`, `test/controllers/registrations_controller_test.rb`): 중복 번호 시 `"이미 가입된 휴대폰 번호입니다"` 노출 검증.

## 검증 결과

- 소유 테스트 실행 (`bin/rails test test/models/user_test.rb test/controllers/registrations_controller_test.rb test/controllers/registrations_phone_referral_test.rb test/controllers/registrations_ip_rate_limit_test.rb test/services/phone_verifications/send_service_test.rb test/services/phone_verifications/verify_service_test.rb test/services/sales/attach_first_charge_coupon_service_test.rb`):
  - **82 runs, 513 assertions, 0 failures, 0 errors, 0 skips** (기존 72건 + 신규 10건)
- RuboCop (`bin/rubocop` 변경 Ruby 5파일): **5 files inspected, no offenses detected**
- JS 구문 검증 (`node --check app/javascript/controllers/phone_verification_controller.js`): 오류 없음, 상대 경로 import 없음(`@hotwired/stimulus` importmap 이름만 사용)

## 확인 필요 사항 (후속 / 3-S 통합 검토)

1. **비밀번호 재설정 화면 (`app/views/passwords/edit.html.erb`, `app/controllers/passwords_controller.rb`) — 수정 미포함(소유권 밖)**:
   - 확인 결과 `app/views/passwords/edit.html.erb`의 비밀번호 입력란(10·16행)에는 `maxlength: 72`만 있고 **`minlength: 8` 및 "8자 이상" 안내 문구가 없다**.
   - 서버 측 `PasswordsController#update`는 `@user.update(password_params)`를 호출하므로 `User`의 8자 최소 검증이 자동 적용되어 422로 거부되지만, 현재 컨트롤러가 `flash.now[:alert] = "비밀번호를 확인해 주세요."` 고정 문구만 표시하고 `@user.errors`를 출력하지 않아 사용자가 8자 미만 사유를 바로 알기 어렵다. 후속 보강 권장.
2. **다른 테스트 파일의 8자 미만 비밀번호 영향 스캔**:
   - `test/` 전체를 grep 점검한 결과 `User` 생성·비밀번호 변경 경로에서 8자 미만 비밀번호를 쓰는 테스트는 없었다(`test/controllers/passwords_controller_test.rb`는 `"brand-new-123"`·`"no-match-1"` 사용, `test/fixtures/users.yml`은 `"password"` 8자, 발견된 `"wrong"` 5건은 관리자 로그인 실패 테스트).
3. **`config/locales/ko.yml` 정합(선택)**:
   - `config/locales/ko.yml`이 T3 소유권 밖이라 `password`의 `too_short`와 `phone`의 `taken` 메시지는 `app/models/user.rb`에 인라인 옵션(`too_short:`·`message:`)으로 지정했다(`ko.yml`에 해당 키가 없어 shadowing 없음 확인). 3-S 통합 시 일괄 locale 이관 여부를 선택할 수 있다.
