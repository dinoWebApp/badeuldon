# 08_run_report.md — 실행 검증 (Phase 8)

- 작업: 카드 등록 콜백이 포트원 SDK의 `billingKey` 응답을 처리하도록 수정 (PLAN-5·체크리스트 §7 52) · 절약 모드 · Full
- 일시: 2026-12-01 16:29~16:35 (오케스트레이터가 직접 실행)

## bin/ci

| 회차 | 결과 | 비고 |
|:--|:--|:--|
| 1회차(16:29) | **CI_EXIT=1** | 정적 검사는 전부 통과(rubocop 466파일 0 offenses·젬 취약점 0·importmap 취약점 0·Brakeman 경고 0·시드 통과). 전체 테스트 1,962 runs 1 failures — `RecurringInvoiceTest` "advance! — …(월 경계)"(`test/models/recurring_invoice_test.rb:78`). 이번 변경과 무관한 **날짜 폭탄**: 스케줄을 `travel_to` 바깥(실제 오늘)에서 `save!`해 `next_issue_on`이 오늘(12-01) 기준 12-28로 초기화되고, travel 11-28에서 `advance!` 뒤 2027-01-28(기대 12-28). 11-29부터 실패해 온 것으로 보임. 모델 동작은 정상(코드 버그 아님) |
| 수정 | tester-lite | travel 안에서 `schedule.update!(next_issue_on: Date.current)` 1줄(형제 테스트 `hold!`·`due_or_overdue`와 같은 관례). 같은 패턴 점검 — `test/services/recurring_invoices/issue_service_test.rb`(헬퍼가 커서를 고정)·`test/controllers/app/recurring_invoices_controller_test.rb`·`test/jobs/sales_recurring_test.rb`·시스템 테스트: 발견 없음 |
| **2회차(16:31)** | **CI_EXIT=0 (36.7초)** | rubocop 466파일 0 offenses · bundler-audit 취약점 0 · importmap 취약점 0 · Brakeman Security Warnings 0 · **전체 테스트 1,962 runs 12,393 assertions 0 failures 0 errors**(이번 런 전 1,929 → **+33**) · 시드 통과 |

## 시스템 테스트 전체 (로컬 bin/ci는 시스템 테스트를 돌리지 않음 — 별도 실행)

- `bin/rails test:system` → **24 runs, 191 assertions, 0 failures, 0 errors** (변경 전과 같은 24건 — 이번 런에서 시스템 테스트 추가 없음, `javascript_controllers_load_test`가 변경된 JS 모듈 `controllers/portone_billing`도 브라우저에서 import한다)

## 개발 서버 부트·경로 응답 (development, 포트 3020)

- `bin/rails db:prepare` → `bin/rails server -p 3020`: **부트 정상**("Listening on http://127.0.0.1:3020"), 기동 로그에 오류·FATAL 없음.
- 비로그인 GET 응답:

| 경로 | 응답 |
|:--|:--|
| `/` | 200 |
| `/session/new` | 200 |
| `/app/billing` | 302 → `/session/new` |
| `/app/subscription/card_callback` | 302 → `/session/new` (인증 필요 — 기존 그대로) |
| `/app/subscription/card_callback?billingKey=…&transactionType=ISSUE_BILLING_KEY` | 302 → `/session/new` |
| `/app/subscription/card_callback?code=X&message=Y` | 302 → `/session/new` |
| `/b/not-a-real-token` | 404 |

- 요청 뒤 로그: 오류 0건(Completed 5xx·FATAL 없음). 외부 API(포트원·솔라피·바로빌) 호출은 없다 — 로그인 없는 GET만 보냈고 결제·발송 경로는 건드리지 않았다. 서버는 확인 뒤 종료.

## 로그인 상태 동작 확인

- 개발 서버에서 로그인해 콜백을 직접 치는 확인은 하지 않았다 — 개발 DB 회원의 비밀번호를 쓰지 않고, 포트원 조회가 실제 API를 부르는 경로라서다. 콜백의 분기(키·토큰·실패 안내·재등록 거부)는 컨트롤러·서비스 테스트(FakePortOneClient·실측 응답 형태)로 확인했다. **운영 실측은 배포 뒤 사용자의 휴대폰 카드 재등록(J-04-1~3)으로 한다.**

## 남은 리스크 (운영 실측 대상)

- 테스트 채널(로컬·CI)의 `channels[].type`이 `"TEST"`라는 가정은 미실측(운영은 `"LIVE"` 실측). 운영 등록에는 영향이 없고, 테스트 채널로 실제 발급을 해 보는 일이 없어 그대로 둔다.
- 15:44에 발급된 미사용 빌링키 1건이 포트원에 남아 있다(우리 DB에는 없음·자동결제 영향 없음). 삭제 여부는 사용자 결정.
- PC에서는 여전히 공동인증서 본인인증이 필요하다(체크리스트 §7 51 — 대안 결정 대기, PRD PLAN-5 알려진 제약으로 기록).
