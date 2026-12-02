# 05_review.md — T3 가입·계정 (Phase 5)

- 리뷰어: badeuldon-reviewer-lite (읽기 전용 — 리뷰 파일은 오케스트레이터가 본문 전사 기록)
- 일시: 2026-12-02 17:5x
- status: **APPROVED** (BLOCKER 0 / CRITICAL 0 / WARNING 0)
- 테스트: 소유 7파일 82 runs, 513 assertions, 0 failures (리뷰어 재실행)

## 초점별 판정
1. **비밀번호 8자(Q39·AUTH-1) 통과** — `validates :password, length: { minimum: 8, … }, allow_nil: true`(user.rb:60). 프로필 수정은 password 키를 허용하지 않아(nil) 기존 회원 수정 무관, 로그인은 모델 검증을 타지 않아 기존 짧은 비밀번호 계정 유지. 가입 화면 `minlength: 8`·안내 문구 확인.
2. **rate_limit name 분리(AUTH-9) 통과** — `signup`(10/3분)·`phone_code`(20/1시간, IP 기준) 분리, 제한 의미·응답 방식 유지.
3. **인증 상태 복원 통과** — `new`는 항상 false 초기화, `create`은 매 요청 `phone_verified?`(서명 세션 + 소비 기록 이중 검증)로 DOM 위조 우회 불가. 번호 자체 오류(중복) 시에만 재인증 해제. JS는 verifiedValue 복원 + `textContent`만 사용(XSS 없음).
4. **attach_referral! 가드 통과** — blank 즉시 반환, 유효 코드 흐름 무변경.
5. **중복 안내·이스케이프 통과** — uniqueness message 지정, 뷰 전체 `<%= %>` 이스케이프.

## 후속(범위 밖)
- 비밀번호 재설정 화면 minlength·안내는 **오케스트레이터가 3-S에서 이미 반영**(`app/views/passwords/edit.html.erb` — minlength 8·"8자 이상 입력해 주세요.", passwords_controller_test 11 runs 0F 확인). `PasswordsController#update` 고정 alert 문구는 후속 과제로 남긴다.
