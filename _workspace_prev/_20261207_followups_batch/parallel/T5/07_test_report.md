# T5 테스트 보고 — §7 37 주간 수금 요약 Q44 (Tester C, 2026-12-07)

## 결과
- `bin/rubocop` (소유 10파일): 0 offenses
- `bin/rails test`(소유 범위 전체): **86 runs, 408 assertions, 0 failures, 0 errors**
- 기존 실패 5건("템플릿 미등록…"·"같은 주 키 재실행…"·"전화번호가 없는…"·"집계는…"·"잡은 토글 off…") 모두 갱신해 해소.

## 작성·갱신 테스트
- `test/services/noti/weekly_digest_test.rb` — 전면 갱신(T5 1~4). 주요 신규·갱신:
  - "집계는 지난주 월~일의 만기·약속·수금을 청구서 단위 3지표로 조립하고 타 사용자 청구를 포함하지 않는다 (Q44)": 재등록 약속 2건→1건·refusal 제외, 분할 입금 2건→1건·금액 합계 50,000, 기간 표기 `11/9~11/15`, 오늘(이번 주 월요일) 데이터 제외, gamma 청구 배제
  - "기간 경계 — 지난주 일요일은 포함되고 이번 주 월요일(오늘)과 그 이전은 제외된다 (Q44)": 11/9·11/15 포함, 11/16·11/8 제외, 11/15 23:00 약속 포함·11/16 09:00 제외
  - "발행한 청구서가 없는 회원은 이력·호출 없이 조기 스킵된다 (Q44)" + "초안만 있는 계정도 제외, 무효(voided)라도 발행 이력이 있으면 포함 (Q44)"
  - NO_PHONE·NO_TEMPLATE·duplicate 테스트는 발행 이력 있는 delta로 교체
  - 멱등·재시도: failed 행 재사용→sent(오류 필드 nil) / RateLimit→failed 기록 뒤 `Solapi::ApiError::RateLimit` 재상승 / TIMEOUT→`:failed` 무재상승
  - 잡 필터 테스트: 토글 off(delta)·발행 이력 부재(gamma) 제외, epsilon만 처리 — 전역 카운트 단언 제거(사용자 한정)
- `test/jobs/noti/weekly_digest_job_test.rb` — 신규 4건(T5 5): ① 발행 이력 없는 회원 잡 대상 조기 스킵 ② 1명 거부 시 나머지 처리+재시도 예약 ③ `retry_on Solapi::ApiError::RateLimit, wait: 70.seconds, attempts: 4` 선언(소스+rescue_handlers 이중 단정) ④ 재실행 duplicate·재호출 0건
- `test/parallel_batch_3s_regression_test.rb` — 갱신(T5 6): 느슨한 `/0 9 \* \* 1/` 정규식을 `assert_equal "30 9 * * 1 Asia/Seoul", entry["schedule"]`로 조여 월요일 09:30 KST 확정(production·development)

## BUG 보고
없음 — app 코드(`weekly_digest_service.rb`·`weekly_digest_job.rb`·`recurring.yml`)가 Q44 지시대로 동작.

## 테스트로 확정하지 못한 것
- **잡의 "RateLimit 재상승"은 예외 관측이 불가** — `retry_on`이 예외를 삼키고 재시도를 예약하는 ActiveJob 계약이라, 테스트는 `assert_enqueued_with(job: Noti::WeeklyDigestJob)` + 예약 시각이 미래(70초 뒤)인 것으로 단정했다. 서비스 단위 테스트에서 `Solapi::ApiError::RateLimit` 재상승 자체는 별도 확정 완료.
- 솔라피 실호출 0건은 FakeSolapiClient 대역(with_solapi_client) 기준 — credentials 운영 키로의 우회 경로 부재는 전체 스위트 회귀에서만 확인 가능(지시서상 전체 테스트 금지).
