# T5 구현 — 주간 수금 요약 집계 단위·기간·발송 시각·재시도 (NOTI-2·Q44)

## 변경 파일 (화이트리스트 3개만)
- `app/services/noti/weekly_digest_service.rb` — (a) 모듈 주석 Q44 갱신 (b) `call`: 청구 0건 회원 `:skipped` 조기 반환, 실패 이력 행 재사용(`find_or_create_log`), sent 시 error_code/message nil 리셋, rate_limited? 시 RateLimit 승격 재상승 (c) 멱등 판정을 `status: [:sent, :skipped]` 한정으로 변경 — failed는 재시도 통과 (d) 집계: 기간 완전한 지난 주(period_start = 지난주 월 00:00, period_end = +7일 미만), 약속/수금 청구서 단위(distinct invoice), 표기 `period_end - 1.day` (e) variables 주석·키 갱신
- `app/jobs/noti/weekly_digest_job.rb` — `retry_on Solapi::ApiError::RateLimit, wait: 70.seconds, attempts: 4`, 루프 내 RateLimit 별도 수집 후 루프 종료 시 1회 재상승, 머리 주석 09:00→09:30
- `config/recurring.yml` — production/development `noti2_weekly_digest` 스케줄 `0 9 * * 1` → `30 9 * * 1 Asia/Seoul`, 주석에 Q44 사유 추가

## 검증 결과
1. `bin/rubocop app/services/noti/... app/jobs/noti/...` — 2 files, 0 offenses
2. `bin/rails zeitwerk:check` — 통과 (test/mailers/previews 미 eager-load 안내는 기존 정보성 메시지)
3. `bin/rails test test/services/noti/weekly_digest_test.rb test/parallel_batch_3s_regression_test.rb` — 17 runs, 68 assertions, 4 failures, 1 errors

### 예상 실패 (동작 변화 — 수정하지 않음, 지시서 지정 범주)
- `weekly_digest_test.rb` "집계는 직전 7일의 만기·약속·수금을 3지표로…" — 93행 수금건수 expected "2" actual "1" (기록 수 → 청구서 단위, Q44 의도)
- `weekly_digest_test.rb` "템플릿 미등록 상태의 발송은 skipped(NO_TEMPLATE)…" — gamma 청구서 0건 → 로그 미생성(38행 assert_not_nil log)
- `weekly_digest_test.rb` "같은 주 키 재실행은 duplicate로 흡수…" — 동일(청구 0건 사용자, :duplicate → :skipped)
- `weekly_digest_test.rb` "전화번호가 없는 사용자는 NO_PHONE…" — 동일(66행 digest_log nil)
- "기간 경계" 테스트는 통과함 (기간이 완전한 지난 주로 바뀌면서 11/8 데이터가 두 기간 모두 밖이 되어 통과)

### 그 밖 실패 — 없음
- `parallel_batch_3s_regression_test.rb` 단독 재실행 — 8 runs, 0 failures, 0 errors

## 스니펫에서 바로잡은 것 — 없음 (지시서 스니펫 그대로 유효)

## 우려 사항
- NO_TEMPLATE·duplicate·NO_PHONE 3개 테스트가 모두 gamma(청구 0건 fixture) 의존 — Tester가 fixture 변경 또는 테스트 갱신 필요(Q44 동작 반영)
- 개발 서버 recurring 재적용 시 Solid Queue 재시작 필요(스케줄 yml 변경)

## 리뷰 반영 수정 (APPROVED — 사양 해석 확정·주석 정합 3건)
1. `weekly_digest_service.rb` — 청구 없는 회원 판정을 발행 이력 기준으로: `@user.invoices.none?` → `@user.invoices.where.not(issued_at: nil).none?`(초안만 있는 계정 제외, 무효 처리 청구는 issued_at 채워진 행이라 포함). 주석 갱신
2. `call` 위 반환 주석에 "(청구서가 없는 회원은 발송 시도 자체가 없어 기록하지 않는다)" 덧붙임(P4 정합)
3. `config/recurring.yml` — sales_referral_codes_rotate 주석 "다이제스트(09시)보다" → "주간 수금 요약(09시 30분)보다"(스케줄 값 미변경)

## 리뷰 반영 검증 결과
- `bin/rubocop app/services/noti/weekly_digest_service.rb` — 1 file, 0 offenses
- `bin/rails runner` YAML 확인 — `["0 0 * * 1 Asia/Seoul", "0 0 * * 1 Asia/Seoul"]`(production/development 모두 불변)
- `bin/rails test test/parallel_batch_3s_regression_test.rb` — 8 runs, 44 assertions, 0 failures, 0 errors
