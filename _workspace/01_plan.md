# 병렬 배치 플랜 — 런칭 테스트 §7 78·81(중요) · 79·82·37(개선·정책) 수정 + §7 60 운영 실측

- 2026-12-07 · `/badeuldon_orchestrator_parallel_lite` · `pipelineType: parallel` · 프로필 `*-lite`
- 요청: §7 78·81(중요), §7 79·82·37(개선·정책) 수정, §7 60 진행(운영 실측 대기분)
- 기준 커밋 `ae8e85b` · 미커밋 = 문서 2개(`.zcode/progress.json`·`LAUNCH_TEST_CHECKLIST.md` — 서브에이전트 수정 금지)
- 직전 산출물은 `_workspace_prev/_20261202_fix_batch/`로 보존

## 원인 요약(코드 확인)

- **§7 78** `Reminders::SendService#deliver!`의 `rescue Solapi::ApiError`가 `after_send_hook`(회원 알림 동기 호출)까지 감싼다 → 뒤따르는 회원 알림이 같은 번호 한도로 거부되면 **보낸 채무자 이력이 failed로 덮이고**, 재시도에서 종결 skip으로 바뀜. `skip!`는 `error_message`를 비우지 않는다. 간격 산정(`DispatchService#next_delay_for`)은 거래처 번호만 센다.
- **§7 81** `RecurringInvoices::IssueService#enqueue_notifications`가 보류(`:held`) 통보를 `schedule.last_invoice_id`가 있을 때만 인큐한다(알림 잡이 청구서 id를 받는 구조). `MessageLog` 검증(`single_subject`)이 청구서·티켓 중 정확히 하나를 요구해 청구서 없는 발송 이력을 남길 수 없다(주간 요약만 예외).
- **§7 79** rails-i18n ko의 `errors.format`이 `%{message}`(속성명 생략)·`blank`가 "내용을 입력해 주세요"인데 `ko.yml`에 ticket·ticket_message 블록이 없다. 부모 검증 때 `[:ticket_messages, :invalid]`가 쌓인다(개발 환경 재현: 제목 비움 → `["올바르지 않은 값입니다", "내용을 입력해 주세요"]`). 반복 청구 폼(`recurring_invoice`·`recurring_invoice_item`)도 같은 상태.
- **§7 82** `noti_due_soon`은 청구서별 1통(템플릿이 "▸ 청구 내용/금액/거래처"를 청구서 단위로 받음). Q38(20초 간격·70초 재시도)으로 유실은 없다.
- **§7 37** 주간 요약 집계가 입금 기록 수·약속 기록 수(재등록 포함)이고 기간이 "지난주 월~오늘(월)"이다. 잡이 **월요일 09:00 사전통보와 같은 분**에 간격 산정 밖에서 직접 발송되고 재시도가 없어(실패 이력이 있으면 재실행도 `:duplicate`) 그 주 요약이 빠질 수 있다(12-07 09:00 충돌 실측).

## 태스크·파일 소유권

| id | 대상 | 내용 | 소유 파일(화이트리스트) | 병렬 안전 |
|:--|:--|:--|:--|:--|
| **T0**(직렬) | §7 81 전제 | 마이그레이션 `message_logs.recurring_invoice_id`(null 허용·인덱스 — `ticket_id` 선례) + dev/test DB migrate | `db/migrate/<새 파일>`·`db/schema.rb` | fan-out 전 단독 실행 |
| **T1** | §7 78 | ① `after_send_hook`을 `deliver!`의 rescue 밖(`call`)으로 이동 ② 회원 알림을 `NotifyUserService(wait:)`로 별도 잡 enqueue(자기 잡의 70초 재시도) ③ `promise_overdue` 스캔 때 회원 번호 슬롯 예약 → 잡 인자 `follow_up_at`으로 전달 ④ `skip!`가 `error_message` 비우기 | `app/services/reminders/send_service.rb`·`dispatch_service.rb`·`app/jobs/reminders/deliver_job.rb` | ✓ |
| **T2** | §7 81 | 직전 청구 없는 보류: `hold!` 트랜잭션 안에서 발송 이력(pending)을 만들고 커밋 뒤 전용 잡 `HeldNotifyJob`(RateLimit 70초 재시도)으로 스케줄 기준 발송(거래처명·보류사유·url=스케줄 상세). 기존(직전 청구 있는) 경로 불변 | `app/services/recurring_invoices/issue_service.rb`·새 `held_notify_service.rb`·새 `app/jobs/recurring_invoices/held_notify_job.rb`·`app/models/message_log.rb` | ✓ (T0 뒤) |
| **T3** | §7 79 | `ko.yml`에 ticket·ticket_message·recurring_invoice(_item) 속성 문구, 첨부 오류에 주어("이미지는 …"), `Tickets::CreateService`가 연관 `:invalid` 줄 제외, 반복 청구 폼도 같은 처리 | `config/locales/ko.yml`·`app/models/ticket_message.rb`·`app/services/tickets/create_service.rb`·`app/controllers/app/recurring_invoices_controller.rb`·`app/views/app/recurring_invoices/new.html.erb` | ✓ |
| **T4** | §7 82 (정책: 묶기 선택 시) | 같은 회원·같은 만기일 2건 이상 → 묶음 템플릿 `noti_due_soon_group` 1통(건수·거래처 수·총액). **등록 전에는 청구별 발송 유지**, 등록 즉시 자동 전환 | `app/services/reminders/prenotice_service.rb`·새 `due_soon_group_service.rb`·`app/helpers/app/reminders_helper.rb` | ✓ (T1 파일 미수정) |
| **T5** | §7 37 (정책 선택 따름) | 집계 단위·기간 정합 + 발송 시각을 09:00 밖(09:30)으로 + RateLimit 70초 재시도(실패 행 재사용) + (권장안) 청구서 없는 회원 제외 | `app/services/noti/weekly_digest_service.rb`·`app/jobs/noti/weekly_digest_job.rb`·`config/recurring.yml` | ✓ |

웨이브: T0(직렬) → W1 `T1 ∥ T2 ∥ T3` → W2 `T4 ∥ T5` (동시성 상한 3)

## 파이프라인

0 → 1-P → ✋승인(multiSelect + 정책 질의) → 2(PRD Q41~ 기록·템플릿 초안 — 오케스트레이터) → T0 → 3-P(W1·W2) → 3-S(소유권 대조·`db:migrate`·zeitwerk) → 5(태스크별 reviewer-lite) → 6 → 7-P(tester-lite: 신규 테스트 + 동작 변화로 바뀐 기존 테스트) → 7-S(`bin/ci` 1회) → 8·9. 커밋·배포는 `bin/ci` 통과 뒤 사용자 요청 시.

## 동작 변화로 바뀔 기존 테스트(7-P Tester 몫)

- T1: `dispatch_service_test` "약속 도과 재요청 발송 성공 시 종결과 U1 통보가 동반된다"·`send_service_test` "auto promise_overdue 성공은 종결과 약속 미이행 U1 통보를 동반한다" — 회원 알림이 동기 발송에서 잡 enqueue로 바뀌어 `recipient_role: :user` 이력이 즉시 생기지 않는다.
- T5: `weekly_digest_test` 집계 2건(기간·단위) — 정책 선택 따름. `parallel_batch_3s_regression_test`의 스케줄 정규식(`0 9 \* \* 1`) — 시각 이동 시 갱신.

## §7 60 운영 실측(코드 배치와 무관·이미 배포된 Q35)

U1-C(Free·12월 3건 발행으로 한도 소진) → ① 수금 패스 구매(**4,000원 실결제 — 차단되면 돌아오지 않음**, 사용자 카드 입력) → ② 4번째 청구 발행으로 패스 1건 사용(잔여 9건) → ③ 관리자(owner·2FA 사용자 참여) 환불 시도: 확인창 잔여 건수 → PG 호출 전 차단 안내 → ④ 운영 runner로 주문 `paid` 유지·패스 잔여 9·감사 `order_refund_blocked`·포트원 취소 없음 확인. 정리 메모: 새 청구(무효 처리 대상)·패스 잔여 9건.

## 리스크·모호점

- T4는 솔라피 신규 템플릿 검수·등록(사용자 몫) 전까지 운영에서 변화가 없다 → 실측은 등록 뒤.
- T1 ② 뒤 회원 알림은 비동기라 테스트가 `perform_enqueued_jobs(at:)`를 써야 한다.
- 관찰(수정 범위 밖 — §7 신규 기록 예정): 금요일 09:00 만기 임박 알림은 토·일·월 만기분에 "내일(만기일)" 문구가 그대로 나간다(`due_soon_range` 3일 커버).
