# T3 — 가입·계정 (절약 Developer 지시서)

배치: 런칭 테스트 결함 일괄 수정(병렬·절약). 계획 `_workspace/01_plan.md`, 결정 기록 `PRD.md` **Q39**(필독). 관련 Rule: AUTH-1·AUTH-9·SALES-2(추천 코드).
목적: 가입 경로의 결함 5건 — 추천 코드 없는 가입의 오류, rate_limit 캐시 키 충돌, 가입 실패 뒤 인증 상태 소실, 짧은 비밀번호, 모호한 중복 안내 — 을 고친다.

## 소유권 화이트리스트(이것만 수정)
`app/controllers/registrations_controller.rb`, `app/models/user.rb`(비밀번호 검증 추가만 — 다른 변경 금지), `app/views/registration/*`, `app/javascript/controllers/phone_verification_controller.js`, `app/services/phone_verifications/*`, `app/services/sales/*`(추천 연결 분기만 필요 시), 관련 테스트(`test/controllers/registrations_controller_test.rb`, `test/models/user_test.rb`, `test/services/sales/*`, `test/services/phone_verifications/*`).
**건드리면 안 되는 것**: `config/routes.rb`·`db/**`(T0), 문서 3종, `app/views/app/**`.

## 현황(읽고 시작할 파일)
- `registrations_controller.rb` 12·18행: `rate_limit to: 10, within: 3.minutes, only: :create, …` / `rate_limit to: 20, within: 1.hour, by: -> { ClientIp.of(request) }, only: %i[send_phone_code verify_phone_code], …` — 둘 다 `name:`이 없어 캐시 키가 같다.
- `complete_signup!`: `attach_referral!(@referral_code)` → `attach_referral!`는 코드가 nil이어도 추천 조회를 진행해 `NoMethodError(undefined method 'sales_rep_id' for nil)` → 구조 후 `referral_attribution_failed` 감사 로그.
- `verify_phone_code` 성공 시 `session[:verified_phone] = …`; 가입 실패 재렌더(`render_signup_failure`) 뒤 `phone_verification_controller.js`의 `connect()`가 `this.verified = false`로 초기화해 코드 입력란이 접히고 제출이 비활성이 된다.
- `user.rb` 3행 `has_secure_password`만 — 길이 검증 없음.

## 변경 항목
1. **§7 47** — `attach_referral!(referral_code)`: 코드가 없으면(nil/공백) 아무 일도 하지 않고 반환(추천 조회·감사 로그 없음). 테스트: 추천 코드 없는 정상 가입 후 `AuditLog.where(action: "referral_attribution_failed")`가 늘지 않고 로그에 NoMethodError가 없는지.
2. **§7 43** — 두 `rate_limit`에 각각 `name: "signup"`·`name: "phone_code"` 지정(Rails 8.1 프레임워크 주석 관례). 테스트: 코드 요청을 한도만큼 쓴 뒤에도 가입 create가 429가 아닌지(`travel_to`로 시간 고정 또는 캐시 클리어 — 기존 테스트 방식 준용).
3. **§7 41** — 가입 실패 재렌더 때 휴대폰 인증 완료 상태 유지: 서버는 `phone_verified?`가 참이면 폼 컨트롤러 요소에 `data-phone-verification-verified-value="true"`(또는 동등한 data 속성)를 싣고, JS `connect()`가 그 값으로 초기화해 제출 버튼 활성·"인증 완료" 상태를 복원한다. 인증 만료·번호 변경 시에는 기존대로 다시 인증. `complete_signup!`은 가입 성공 시에만 `session.delete(:verified_phone)`(실패에서 지우지 않는지 확인).
4. **§7 40 (Q39)** — `User`에 `validates :password, length: { minimum: 8 }, allow_nil: true`(has_secure_password의 presence 검증과 충돌하지 않게 — 기존 회원이 비밀번호를 바꾸지 않는 update는 nil이라 통과). 메시지는 ko locale: "비밀번호는 8자 이상이어야 합니다". 가입 화면 안내 "8자 이상" 추가. 비밀번호 재설정 화면(`passwords` 뷰)은 이미 8자 최소인지 **확인만** 하고 산출물에 적는다(수정 금지 — 다른 소유). 기존 테스트에서 8자 미만 비밀번호로 가입하던 것은 8자 이상으로 바꾼다(픽스처의 해시는 그대로 — 로그인 경로는 검증하지 않으므로 영향 없음).
5. **§7 42** — 휴대폰 번호 uniqueness 검증 메시지를 "이미 가입된 휴대폰 번호입니다"로(`message:` 옵션). 다른 오류와 이어져도 알아볼 수 있게.

## 테스트(실행: 해당 파일만)
위 1~5 항목별 정상/경계(7자 거부·8자 통과, 코드 없는 가입, 한도 소진 뒤 가입, 실패 재렌더 data 속성) + 깨지는 기존 테스트 갱신. 전화번호 인증 서비스 호출은 stub(`with_solapi_client`) — 실호출 금지.

## 검증·산출물
- `bin/rubocop`(변경 파일) 0 에러, `bin/rails test <소유 테스트 파일들>`.
- `_workspace/parallel/T3/03_implementation.md`: 변경 파일·항목별 요약·테스트 결과·확인 필요 사항(예: 재설정 화면 최소 길이, 다른 태스크가 바꿔야 할 테스트).

## 공통 제약
- git 명령으로 워크트리 파일을 쓰거나 되돌리지 않는다(`git show HEAD:`·`git checkout`·`git restore`·`git stash` 금지). 수정은 Edit/Write 도구만.
- 화이트리스트 밖 수정 금지. 전체 테스트·서버 부트 금지. 외부 API 실호출 금지. 픽스처 수정 금지·고정 미래 날짜 금지.
- 들여쓰기 2칸·RuboCop 0 에러·JS import는 importmap 이름만. 커밋·푸시 금지.
