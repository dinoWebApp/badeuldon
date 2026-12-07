# Tester A — T4 테스트 보고 (§7 82·Q43 만기 임박 묶음 알림)

날짜: 2026-12-07 · 실행: `bin/rails test test/services/reminders/ test/jobs/reminders/` + `bin/rubocop` (지시서 명령어 준수)

## 결과
- reminders 전체 153 runs, 853 assertions, **0 failures, 0 errors**. rubocop 위반 0.

## 작성 테스트
- 신규 `test/services/reminders/due_soon_group_service_test.rb` (7건 + 라벨 1건)
  - 변수·이력: 만기일 "12월 8일(화)"·건수 "2"·거래처수 "1"·금액 "220,000"(총액 쉼표)·url "badeuldon.kr/app", 기준 청구(최소 id)에 1행 — user·noti_due_soon_group·당일 09시 scheduled_at·sent
  - 회원 간 간섭 없음(치명 결함 회귀): 타 회원 같은 시각 키 sent 이력 있어도 :sent(발송 1회), 재실행 :duplicate(추가 발송 0)
  - RateLimit 거부 → failed+HTTP_400 재상승 → 재시도 같은 행 sent·오류 필드 nil(행 수 불변)
  - TIMEOUT 모호 실패 → failed 재상승 → 재시도 같은 행 sent(이중 발송 없음) / HTTP_400 확정 실패는 재상승 없이 :failed
  - NO_PHONE skipped(오류 메시지 nil) / MISSING_TEMPLATE → skipped+NO_TEMPLATE
  - TEMPLATE_LABELS["noti_due_soon_group"] == "만기 임박 알림(묶음)"
- 신규 `test/jobs/reminders/due_soon_group_job_test.rb` (4건)
  - RateLimit → 재시도 wait 70초(exception_executions [Solapi::ApiError::RateLimit]) — 30초면 실패하므로 retry_on 선언 순서 회귀 감지(좌표: deliver_job.rb 배치)
  - TIMEOUT → 30초 / 존재하지 않는 청구 discard_on 흡수·발송 호출 0 / 스칼라 인자(id 배열·ISO8601)로 서비스 호출·scheduled_at 유지
- 갱신 `test/services/reminders/prenotice_service_test.rb` (2건 추가)
  - 미등록: 같은 회원·같은 만기일 2건 → noti_due_soon 청구별 2통(묶음 잡 없음)
  - 등록(금요일 토·일 범위): 같은 만기일 2건 → DueSoonGroupJob 1건 enqueue(args [ids, 당일 09시 ISO8601])·청구별 noti_due_soon 잡 없음, 수행 후 기준 청구에 묶음 이력 sent / 다른 만기일 1건은 noti_due_soon 1통
- 신규 `test/helpers/app/reminders_helper_test.rb` (2건) — 묶음 라벨 + 기존 라벨·미지 키 폴백

## BUG 보고
- 없음. 잡 retry_on 선언 순서(RateLimit이 30초로 매칭되던 T2 보고분)는 앱 수정 후 동작 단언으로 통과 확인.

## 테스트로 확정하지 못한 것
- 운영 credentials 등록 전환 시 실제 스캔 자동 전환(대역 template_ids로만 검증)
- DueSoonGroupService.registered? 단독(실 ClientService가 운영 credentials를 읽어 동작 단위 테스트는 PrenoticeService 경유로 대체)
