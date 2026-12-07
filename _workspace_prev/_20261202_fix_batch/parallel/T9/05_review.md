# 05_review.md — T9 PC 카드 등록 전용 페이지 (Phase 5)

- 리뷰어: badeuldon-reviewer-lite (본문은 오케스트레이터가 전사 기록)
- status: **CHANGES_REQUESTED** → Phase 6 수정 완료(아래 반영 기록) · B0 · C2 · W2

## CRITICAL
- **C-1 coupon_redeemed 감사 소실** — 즉시 차감 경로(Q34)에서 서비스가 같은 호출 안에서 쿠폰을 소비(coupon_id → nil)해 컨트롤러의 기존 `coupon_id.blank?` 판정이 감사를 건너뜀(통합 트리에서 소유 테스트 2건 실패 실측). **반영(Phase 6)**: `execute_card_registration!`이 서비스 호출 전 쿠폰 코드를 스냅샷해 성공 뒤 그것으로 감사(`reserved_coupon_code`) — 소유 테스트 5 runs 0 failures 복구.
- **C-2 즉시 과금 고지 누락** — 토큰 페이지에 가격·과금 시점 안내가 없고 PC 섹션 문구가 Free 회원에게 거짓("체험이 끝난 뒤 자동 결제"). **반영(Phase 6)**: 토큰 페이지에 상태별 고지(체험 중: "체험 종료(yyyy-mm-dd) 뒤에 월 9,900원 자동 결제" / 그 외: "등록하는 즉시 월 9,900원 결제" + 주기 유료 고지), 요금제 PC 섹션도 trialing 분기. 테스트 26 runs 0 failures.

## WARNING
- **W-1 토큰 URL 보유자에게 발행인 이메일·전화번호가 data 속성으로 노출** — KG 위젯이 클라이언트에서 customer를 조립하는 구조상 완전 제거는 어려움. **수용(관찰로 기록)** — 포트원 SDK 요구 값이며 토큰 URL 자체가 24시간·1회용·발행인 스코프. 후속: SDK 서버사이드 조립 가능 여부 확인 시 재검토.
- **W-2 billingKey 쿼리가 운영 로그에 필터 없이 기록** — 기존 로그인 콜백과 동일한 선존재(회귀 아님). **수용(후속)** — `config/initializers/filter_parameter_logging.rb` 확장은 배치 공유 파일이라 별도 반영(다음 배치 후보로 기록).

## 검증 통과(리뷰어 실측)
토큰 1회성(with_lock·TOCTOU 재가드)·재발급 무효화·토큰↔user 결합(verifier 고객 대조 fail-closed)·취소 시 토큰 유지·CardCallback 모듈이 기존 판정과 동일(git diff 원문 대조)·noindex 3중·폴링 최소 응답·importmap 규약·뷰 쿼리 0. 테스트 전부 stub 경유(실호출 0).
## 기타
- `application_helper.rb`·`public/robots.txt` 수정은 3-S 오케스트레이터 반영분(SURF-3 이중 방어 — 소유권 장부에 기록).
