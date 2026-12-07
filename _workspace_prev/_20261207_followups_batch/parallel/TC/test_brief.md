# Tester C 지시서 — T3(§7 79) + T5(§7 37·Q44) 테스트

## 공통 제약(필수)
- **앱 코드(`app/`·`config/`·`db/`·`lib/`) 수정 금지** — 테스트 파일만 작성·수정한다. 앱 결함으로 보이면 고치지 말고 `BUG(파일:라인·현상)`으로 보고한다.
- 소유권(이 테스트 파일만): `test/services/tickets/create_service_test.rb`, `test/services/tickets/follow_up_service_test.rb`, `test/controllers/app/tickets_controller_test.rb`, `test/controllers/app/recurring_invoices_controller_test.rb`, `test/models/ticket_test.rb`, `test/models/ticket_message_test.rb`, `test/services/noti/weekly_digest_test.rb`, 신규 `test/jobs/noti/weekly_digest_job_test.rb`, `test/parallel_batch_3s_regression_test.rb`
- 다른 Tester 2명이 `test/services/reminders/*`·`test/jobs/reminders/*`(A), `test/services/recurring_invoices/*`·`test/jobs/recurring_invoices/*`·`test/models/message_log*_test.rb`(B)를 동시에 작업 중 — 그 파일은 손대지 않는다.
- **외부 API 실호출 금지**: 솔라피 호출은 반드시 기존 대역(`FakeSolapiClient` + `with_solapi_client(@fake)`)으로 감싼다. 이 Mac의 test 환경은 운영 credentials를 읽으므로 stub 없는 발송 경로 테스트는 절대 실행하지 않는다(잡 `perform_now`도 `with_solapi_client` 안에서만).
- 테스트 안전 규칙: 전역 카운트 단언 금지(반드시 대상 회원·티켓으로 한정 — 기존 `weekly_digest_test.rb`의 `MessageLog.where(template_key: "noti2_weekly_digest").count` 같은 전역 단언은 이번에 대상 회원 한정으로 고친다), 픽스처에 고정 미래 날짜 금지(날짜는 `travel_to` 블록 안에서 상대로 만든다 — 월요일 실행을 가정하는 테스트는 `Time.current.beginning_of_week + 9.hours` 등으로 이번 주 월요일을 잡는다), 스페이스 2칸.
- git 명령으로 워크트리 파일을 쓰거나 되돌리지 않는다(`git checkout`·`restore`·`stash` 금지). `git diff` 읽기만.
- `PRD.md` 전문 읽기 금지 — 234행(NOTI-2)·507행(Q44)만 부분 읽기.
- 구현 참고: `_workspace/parallel/T3/spec.md`·`03_implementation.md`, `_workspace/parallel/T5/spec.md`·`03_implementation.md`, `app/services/noti/weekly_digest_service.rb`·`app/jobs/noti/weekly_digest_job.rb`·`config/locales/ko.yml`.

## 실행 명령어(이것만 — 전체 테스트·`bin/ci` 금지)
```bash
bin/rubocop test/services/tickets/ test/controllers/app/tickets_controller_test.rb test/controllers/app/recurring_invoices_controller_test.rb test/models/ticket_test.rb test/models/ticket_message_test.rb test/services/noti/ test/jobs/noti/ test/parallel_batch_3s_regression_test.rb
bin/rails test test/services/tickets/ test/controllers/app/tickets_controller_test.rb test/controllers/app/recurring_invoices_controller_test.rb test/models/ticket_test.rb test/models/ticket_message_test.rb test/services/noti/ test/jobs/noti/ test/parallel_batch_3s_regression_test.rb
```

## 작성·갱신할 테스트

### T3 — 문의 폼·반복 청구 폼 오류 문구(§7 79)
1. `Tickets::CreateService`: ① 제목만 비움 → `errors`가 정확히 `["제목을 입력해 주세요."]`("올바르지 않은 값입니다" 없음) ② 본문만 비움 → `["문의 내용을 입력해 주세요."]` ③ 둘 다 비움 → 두 줄(중복 없음·순서 무관) ④ 비허용 형식 첨부(예: `image/png`이 아닌 content_type의 blob) → `"이미지는 JPG·PNG·WEBP 형식만 첨부할 수 있습니다"` ⑤ 5MB 초과 → `"이미지는 5MB 이하만 첨부할 수 있습니다"`.
2. 컨트롤러(`POST /app/tickets`, 422): 응답 본문의 `role="alert"` 영역에 "제목을 입력해 주세요."가 있고 "올바르지 않은 값입니다"·"내용을 입력해 주세요"(제목 오류 상황)가 없다.
3. 반복 청구 폼(`POST /app/recurring_invoices`, 422): ① 거래처 미선택 → "거래처를 선택해 주세요." ② 발행일 29 → "발행일은 1~28일 중에서 선택해 주세요." ③ 품목명을 비운 품목 행(다른 값은 정상, `reject_if: :all_blank`에 걸리지 않게 수량·단가는 채움) → "올바르지 않은 값입니다"가 없고 품목 오류가 1줄로 보인다(품목명 비움은 `all_blank`로 거부될 수 있으니 그 경우엔 수량 0으로 "수량은 1 이상의 정수로 입력해 주세요."를 확인). 화면 단언은 `assert_select "[role=alert]"`로.
4. (확인) 종료 전 문의에서 본문을 비워 추가 질문(`follow_up`)할 때의 안내 문구가 무엇인지 읽고 기록(`FollowUpService`가 내는 문구 — 기대동작 변경은 없음, 확인만).

### T5 — 주간 수금 요약(Q44) — 기존 실패 4건·오류 1건 갱신 포함
현재 `weekly_digest_test.rb`에서 실패/오류가 나는 테스트: "템플릿 미등록 상태의 발송은 skipped(NO_TEMPLATE)…"(31행 부근), "같은 주 키 재실행은 duplicate로 흡수…"(47), "전화번호가 없는 사용자는 NO_PHONE…"(60), "집계는 직전 7일의 만기·약속·수금을 3지표로…"(73), "잡은 토글 off·정지·전화번호 부재 사용자를 제외하고…"(120). 원인 두 가지 — (a) 대상 사용자 픽스처가 **청구서 0건**이라 새 규칙(청구서가 한 건도 없는 회원은 `:skipped`, 이력 없음)으로 조기 반환 (b) 집계 단위·기간이 바뀜.
1. **집계(Q44)**: 월요일 오전 실행을 `travel_to`로 만들고, **지난주 월~일** 안의 데이터와 바깥 데이터(지난주 일요일 경계 포함·이번 주 월요일 제외)를 배치해 — 만기 도래 건수·금액(미수 청구), 약속 등록 = 약속이 등록된 **청구** 수(같은 청구의 재등록 2건은 1건), 수금 완료 = 입금이 확인된 **청구** 수(같은 청구의 분할 입금 2건은 1건)·금액은 입금액 **합계**(부분입금 포함), 기간 표기가 `"M/D~M/D"`로 지난주 월요일~**일요일**(예: `11/23~11/29`), 타 사용자 청구 배제.
2. **기간 경계**: 지난주 일요일 데이터는 포함, 이번 주 월요일(오늘) 데이터는 제외 (기존 "기간 경계" 테스트 보강).
3. **발행한 청구서가 없는 회원**(Q44 — 발행 이력 `issued_at` 기준. 가입만 한 계정뿐 아니라 **초안만 있고 한 번도 발행한 적 없는 계정도 제외**되고, 무효 처리된 청구는 발행 이력이 있으니 포함된다): 발송 호출 0건·이력 0건·`:skipped` (NO_PHONE·NO_TEMPLATE·duplicate 테스트는 발행 이력이 있는 사용자로 교체해 의미를 유지).
4. **멱등·재시도**: ① 같은 주 `sent`·`skipped` 이력이 있으면 `:duplicate` ② `failed` 이력이 있으면 재시도 — 같은 행을 재사용해 `sent`로 바뀌고 `error_code`·`error_message`가 nil ③ RateLimit(`raise_on`에 `rate_limited?` true인 `Solapi::ApiError` — `app/services/solapi/api_error.rb`의 조건과 기존 reminders 테스트의 만드는 방식 참고) → `failed` 기록 뒤 `Solapi::ApiError::RateLimit` 재상승 ④ 그 밖의 확정 실패 → `:failed`(재상승 없음).
5. **잡**(`test/jobs/noti/weekly_digest_job_test.rb`): ① 청구서 없는 회원은 처리 대상에서 조기 스킵(이력 없음) ② 사용자 1명이 RateLimit을 던져도 나머지 사용자를 모두 처리하고 루프가 끝난 뒤 `Solapi::ApiError::RateLimit`이 1회 재상승 ③ `retry_on Solapi::ApiError::RateLimit, wait: 70.seconds, attempts: 4` 선언 확인 ④ 재실행에서 이미 보낸 사용자는 `:duplicate`로 호출 없음.
6. **스케줄 회귀**(`test/parallel_batch_3s_regression_test.rb` "recurring.yml에 주간 다이제스트 항목이…"): 기존 정규식 `/0 9 \* \* 1/`이 `"30 9 * * 1 Asia/Seoul"`의 부분 문자열이라 **그냥 통과한다** — `assert_equal "30 9 * * 1 Asia/Seoul", entry["schedule"]`(또는 `^…$` 앵커 정규식)으로 조여 Q44 발송 시각(월요일 09:30 KST)을 확정한다(production·development 양쪽).

## 반환
압축 보고(같은 내용을 `_workspace/parallel/T3/07_test_report.md`·`_workspace/parallel/T5/07_test_report.md`에 기록):
- 작성·갱신 테스트 이름 목록 / 실행 결과(통과·실패 건수 — 실패 시 이름·핵심 스택 30줄 이내) / `BUG` 보고 / 테스트로 확정하지 못한 것(4번 확인 결과 포함)
