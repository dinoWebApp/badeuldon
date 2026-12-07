# 07_test_report — 병렬 배치 2026-12-07 (§7 78·81·79·82·37)

## 최종 게이트(7-S)
`bin/ci` 통과(`tmp/ci_20261207_batch.log`, 종료 코드 0) — rubocop 491파일 0건 · bundler-audit 취약점 0 · importmap 감사 통과 · Brakeman 경고 0 · **테스트 2,135 runs / 13,897 assertions / 0 failures / 0 errors / 0 skips**(기준 2,073 → +62) · Seeds 통과.

## Tester 결과(7-P, tester-lite 3명 병렬)

| Tester | 범위 | 결과 | 비고 |
|:--|:--|:--|:--|
| A | T1(§7 78·Q41) + T4(§7 82·Q43) | 153 runs / 853 assertions / 0 failures (+ 헬퍼 2건) | §7 78 핵심 회귀(회원 알림 RateLimit에도 채무자 `sent` 불변·발송 1회)·슬롯 예약 [0초, 20초]·`follow_up_at` 6번째 인자 파싱·묶음 서비스 8건·묶음 잡(RateLimit 70초·TIMEOUT 30초 동작 단언)·헬퍼 라벨 |
| B | T2(§7 81·Q42) | 51 runs — 실패 1건 → 앱 수정 뒤 31 runs 0 failures | **BUG: `HeldNotifyJob`의 `retry_on` 선언 순서** — 같은 번호 거부가 70초가 아니라 30초에 재시도됨(Q38) |
| C | T3(§7 79) + T5(§7 37·Q44) | 86 runs / 408 assertions / 0 failures | 기존 실패 4건·오류 1건 해소(발행 이력 없는 회원으로 바뀐 대상)·지난주 월~일 집계·기간 경계·잡 70초 재시도 예약·`recurring.yml` 09:30 확정(정규식 느슨함 조임)·전역 카운트 단언 제거 |

## 테스트가 잡은 결함·오기와 처리
1. **`retry_on` 선언 순서(T2·T4 잡 — 지시서 오기)**: ActiveJob은 나중(아래)에 선언된 것이 먼저 매칭된다. 지시서가 일반 30초 줄을 RateLimit 줄 아래에 넣으라 했으므로 RateLimit이 30초에 재시도됐다. 두 잡 모두 `Reminders::DeliverJob` 선례와 같은 배치(일반 30초 위·RateLimit 70초 아래)로 교환 — Developer 재검증(T2 31건·T4 37건) + Tester A·B 동작 단언으로 확정.
2. **회원 이벤트 알림의 행 처리(지시서 오기)**: Tester A가 "거부된 회원 알림 재시도가 `failed` 행을 재사용하지 않고 새 행을 만든다"고 질의 → 기존 설계(`SendService#claim_log`·`NotifyUserService` 주석 — 이벤트마다 새 이력)가 맞고 지시서 ④가 채무자 경로와 혼동한 오기였다. 앱은 그대로, 테스트 기대값을 "앞선 `failed` 행은 시도 기록으로 남고 재시도 성공은 별도 `sent` 행"으로 확정하고 PRD Q41에 명문화.
3. (리뷰 단계) T4 모호 실패(TIMEOUT/CONNECTION) 재시도 계층 부재 — CRITICAL → 서비스 `raise if e.retryable?` + 잡 `retry_on Solapi::ApiError, wait: 30.seconds`. T2에도 같은 구조 통일 적용.

## 테스트로 확정하지 못한 것(운영 실측 몫)
- §7 78: 배포 뒤 14:00 약속일 경과 안내 실발송 1건(채무자 `sent` 유지·회원 알림 별도 잡).
- §7 81: 배포 뒤 반복 청구 스케줄의 첫 보류 알림톡 1통.
- §7 82: `noti_due_soon_group` 솔라피 실등록 뒤 전환(대역 `template_ids`로만 검증).
- §7 37: `2026-12-14` 월 09:30 첫 발송분(기간 표기·건수·금액·0건 계정 미수신).
- §7 79: 운영 문의·반복 청구 폼의 화면 문구(HTML 본문·`assert_select` 기준).
- Solid Queue의 실제 재시도 시각(enqueue 지연까지만 검증).
