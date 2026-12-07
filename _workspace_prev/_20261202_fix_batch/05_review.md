# 05_review.md — 코드 리뷰 (Phase 5, 태스크별 리뷰 시작점)

- 배치: 런칭 테스트 결함 일괄 수정(병렬·절약 모드) — T0~T9
- 방식: 태스크별 reviewer-lite 병렬 fan-out. 리뷰어는 자기 태스크 산출물(`03_implementation.md`)·지시서(`spec.md`)·PRD 결정 기록(Q34~Q40)을 읽고 읽기 전용으로 검증한다.
- 리뷰 대상 파일은 각 태스크 `03_implementation.md`의 변경 파일 목록 + `git status`의 해당 범위.

## 태스크별 리뷰 지정

| 태스크 | 리뷰 초점 | 관련 결정 |
|:---|:---|:---|
| T1 | 발송 간격·재시도가 멱등(SEC-5)을 깨지 않는지, DATE_BOUND 미발송이 REM-3 소급 창 규칙과 정합, 재약속 판정이 상한(PLAN-3)을 우회하지 않는지 | Q37·Q38 |
| T2 | 열람 비콘이 VIEW-8(마케팅 금지)·SHARE-3을 준수, 봇 패턴이 실제 브라우저를 막지 않는지(HeadlessChrome 유지), refusal 라벨·미열람 카드 판정 | Q36 |
| T3 | 비밀번호 검증이 기존 회원 로그인을 막지 않는지, rate_limit name 분리가 제한 의미를 유지하는지 | Q39 |
| T4 | 파라미터 정합(400 해소)·429 안내·결제 취소 분기가 위조 이벤트를 신뢰하지 않는지(재조회 확정 유지) | — |
| T5 | 잔액 계산 쿼리 N+1 여부, 삭제 가드 우회 없는지 | — |
| T6 | head 단일 렌더 가드가 실제로 두 레이아웃 모두를 커버하는지, 정적 오류 페이지 링크·noindex | — |
| T7 | 감사 로그 action 확정값·거부 기록이 ADMIN-2 규약에 맞는지 | — |
| T8 | **최중점** — 선불 주기 전이(체험 중 등록·해지·갱신 잡 첫 차감·dunning 3회 expire)가 Q34와 정확히 일치하는지, 환불 차단이 PG 취소 전에 걸리는지·감사 남는지, 모호 실패 pending 회복 경로가 웹훅과 정합하는지, 기존 PLAN-5 검증(재조회 확정)을 우회하지 않는지 | Q34·Q35 |
| T9 | 토큰 페이지가 비로그인·noindex·1회용을 정확히 지키는지, 콜백 공유 모듈이 기존 card_callback 동작과 동일한지(차이 없는지), 키·토큰 값이 로그·뷰에 노출되지 않는지 | Q40 |

## 출력 규약
각 리뷰어는 `_workspace/parallel/<task>/05_review.md`에 status: APPROVED | CHANGES_REQUESTED와 BLOCKER/CRITICAL/WARNING 이슈를 기록한다. BLOCKER만 재리뷰(루프 2회), CRITICAL/WARNING은 수정 후 재리뷰 없이 진행.
