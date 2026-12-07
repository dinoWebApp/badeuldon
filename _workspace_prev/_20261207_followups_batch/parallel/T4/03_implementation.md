# T4 구현 — 만기 임박 묶음 알림(NOTI-1·Q43)

## 변경·생성 파일
- 신규 `app/services/reminders/due_soon_group_service.rb` — 묶음 템플릿 `noti_due_soon_group` 1통 발송. `registered?`(credentials template_ids 키 존재), 당일 09시 scheduled_at 멱등(SEC-5), find_or_create_by! 이력 재사용(failed→sent, error_code/message 비움 §7 65), NO_PHONE/NO_TEMPLATE skipped, RateLimit 서브클래스 승격 재상승(Q38), 변수 5종(만기일·건수·거래처수·금액·url=/app).
- 신규 `app/jobs/reminders/due_soon_group_job.rb` — 스칼라 인자(id 배열·ISO8601), retry_on RateLimit 70s×4, discard_on RecordNotFound.
- 수정 `app/services/reminders/prenotice_service.rb` — 모듈 주석 Q43 반영, `notify_due_soon_targets`를 `[user_id, due_on]` group_by로 2건 이상+registered?면 묶음 경로 else 기존 청구별 경로, `deliver_grouped_notice` 추가(기준 청구 min_by id·already_sent_today?·번호 카운터 간격 Q38).
- 수정 `app/helpers/app/reminders_helper.rb` — TEMPLATE_LABELS에 `"noti_due_soon_group" => "만기 임박 알림(묶음)"` 추가.

## 검증 결과
- `bin/rubocop` (4파일): 4 files inspected, no offenses
- `bin/rails zeitwerk:check`: all is good
- `bin/rails test test/services/reminders/prenotice_service_test.rb test/jobs/reminders/prenotice_job_test.rb`: 24 runs, 120 assertions, 0 failures, 0 errors, 0 skips

## 스니펫에서 바로잡은 것
- 지시서 `find_or_create_by!` 블록에서 `origin = :auto`를 문맥상 `log.origin = :auto`로 표기(블록 인자).
- spec의 `provider_message_id`는 `response["messageId"]`만 명시했으나 지시서 본문대로 `[:messageId] || ["messageId"]` 양쪽 지원.

## 우려 사항
- 묶음 경로 자체는 대역 템플릿 키가 없어 기존 청구별 경로로만 커버됨 — 테스트는 Tester 몫.
- rescue 내 `lead` 참조는 `send_alimtalk`가 lead 확정 후에만 호출되므로 안전하지만, 정적 분석 차원에서 미초기화 경로 방지용으로 `log`/`variables`만 선두 초기화했다.

## 수정 2차(Reviewer 지적) — already_sent? 회원 한정 누락
- 결함: `already_sent?`가 invoice_id·user_id 없이 template_key·recipient_role·scheduled_at·status만 봐서, 09시 다중 회원 묶음 실행에서 첫 회원 성공 시 타 회원 전부가 :duplicate로 흡수됨.
- 수정(`due_soon_group_service.rb`): `already_sent?(lead)` 인자 방식으로 lead.id·lead.user_id 한정 추가, claim_log 반환 행 `log.sent?` 경합 방어 추가(SEC-5).
- 검증: rubocop 1 file no offenses / 지정 테스트 24 runs, 120 assertions, 0 failures.

## 수정 3차(리뷰 CRITICAL 1·WARNING 1)
- CRITICAL: 모호 실패(TIMEOUT/CONNECTION) 재시도 계층 부재 — 서비스 rescue에 `raise if e.retryable?` 추가(RateLimit 승격 블록 바로 뒤, SendService#deliver!와 같은 순서), 잡에 `retry_on Solapi::ApiError, wait: 30.seconds, attempts: 4` 추가(RateLimit 70초 선언 아래 — 먼저 매칭, DeliverJob과 같은 배치), 헤더 주석 갱신.
- WARNING: `skip_no_template!` 조건에 `&& log` nil 가드 추가(failed 갱신의 `if log` 가드와 일치).
- 검증: rubocop 2 files no offenses / 지정 테스트 33 runs, 168 assertions, 0 failures.

## 수정 4차(T2 Tester 결함 전파 — retry_on 순서)
- 결함: `retry_on`은 아래 선언이 우선 매칭(ActiveJob::Exceptions 규약, DeliverJob 선례)인데 RateLimit이 위에 있어 일반 핸들러(30초)에 흡수됐다(Q38 위반).
- 수정(`due_soon_group_job.rb`): 두 retry_on 교환(일반 ApiError 30초 위 → RateLimit 70초 아래), 매칭 순서 주석 보강. 헤더 주석은 시간 서술만 있어 그대로 유지.
- 검증: rubocop 1 file no offenses / test/jobs/reminders/ + prenotice_service_test 37 runs, 179 assertions, 0 failures.
