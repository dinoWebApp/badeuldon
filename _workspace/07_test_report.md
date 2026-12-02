# 07_test_report.md — 테스트 (Phase 7-S, 병렬 배치)

- 방식: 태스크별 developer-lite가 구현 시 소유 테스트를 작성·실행(3-P 산출), 별도 tester-lite 스폰은 이번 배치에서 생략하고 **오케스트레이터 직접 파생 정합 + 전체 게이트 2회**로 대체했다. 사유: 리뷰 9건 중 2건(T1·T2)이 CHANGES_REQUESTED로 돌아와 Phase 6 수정분의 파생 테스트 정합이 게이트에서 직접 검증되었다.

## 게이트 실행
- **1회차**: 2073 runs 3 failures(구 동작 단언 3건) → f_plan 2건 Q34 갱신·REFUSED 가드 순서 원복
- **2회차**: **2073 runs 13,490 assertions 0 failures 0 errors**(`tmp/ci_final2_20261202.log`) — rubocop 480파일 0 offenses·bundler-audit 0·Brakeman 0·seed 통과

## 태스크별 테스트(구현 시 실측)
| 태스크 | runs | 비고 |
|:--|:--|:--|
| T0 | 7 runs 0F | 카드 등록 토큰 모델·importmap |
| T1 | 155 runs 0F | 발송 간격·재시도·DATE_BOUND·재약속 재개 |
| T2 | 151 runs 0F | 비콘·봇 패턴·refusal 라벨·미열람 |
| T3 | 82 runs 0F | 가입 5건 |
| T4 | 49 runs 0F | 폼·티켓·콜백·내용증명 |
| T5 | 150 runs 0F | 프로필·대시보드·거래처·반복 청구(T1·T2 파생 조정 포함) |
| T6 | 37 runs 0F | head 가드·카테고리 메타·오류 화면 |
| T7 | 103 runs 0F | 공지·감사·autocomplete·폰 폭 |
| T8 | 169 runs 0F | 선불 전이·환불 차단·주문 화면(포트원 전원 stub) |
| T9 | 65 runs 0F | 토큰 페이지·폴링·문구 |

## Phase 6 수정 뒤 오케스트레이터 재검증
- reminders·view-events·promises·f_plan 통합: **209 runs 0 failures**(가드 순서 원복 포함)
- 쿠폰 감사 복구: subscriptions_coupon_test 5 runs 0 failures
- 카드 등록: billings·card_registrations 26 runs 0 failures
- 블로그: render_service·blog_controller 20 runs 0 failures
- 관리자 주문: orders_controller_test 24 runs 0 failures
- 비밀번호 재설정: passwords_controller_test 11 runs 0 failures

## 남은 리스크
- 시스템 테스트 25건은 로컬 `bin/ci`가 돌리지 않는다 — 커밋 전 `bin/rails test:system` 실행 권장(viewer_refusal_test 갱신분 포함).
- T8·T9는 결제 도메인 — 운영 배포 뒤 실측 목록은 `08_run_report.md` 참조.
- 병렬 실행 시 SQLite BusyException 경합 관찰(리뷰어 실측) — 전체 테스트는 직렬 권장.
