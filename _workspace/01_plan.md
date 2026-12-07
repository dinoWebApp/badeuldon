# 01_plan — 결정 필요 17건 일괄 배치(병렬·절약) — 2026-12-07

- 요청: `.zcode/progress.json` NEXT17(2026-12-07 13:36 "권장안대로" 승인) — Phase 0 조사 뒤 계획 재보고.
- 기준 커밋 `1dba8c5`(코드는 `d4c2cc9`와 동일 — 이후 커밋은 문서·하네스만). 미커밋: `config/credentials.yml.enc`뿐.
- 직전 산출물: `_workspace_prev/_20261207_followups_batch/`(git mv). 직전 `_workspace` 루트의 구산출물은 그대로.
- **`config/credentials.yml.enc`는 어떤 커밋·배포에도 넣지 않는다** — 2026-12-07 15:33 솔라피 API 재조회: `noti_due_soon_group` STILL `INSPECTING`(24종은 APPROVED).
- 규모 `parallel` · 프로필 `badeuldon-developer-lite` / `-reviewer-lite` / `-tester-lite` · 동시성 상한 3 · 마이그레이션 없음.

## 0. 조사로 확정한 사실(체크리스트 기록 정정 포함)

| §7 | 원인(코드) | 비고 |
|:--|:--|:--|
| 62 | `Promises::RegisterService#apply_reminder_state`는 `paid_report`일 때만 `reminders_suspended_at`을 새기고, 그 뒤의 날짜 약속은 보류를 건드리지 않는다. 대시보드 「마감 대기」(`dashboards_controller.rb:36`)는 `paid_report` 이력이 **하나라도** 있는 미수 청구 전부를 담는다 | |
| 50 | `SendService#after_send_hook`이 `origin == "auto"`일 때만 종결 → 수동 최종 안내는 종결 안 됨. `DispatchService#manual_step_key`는 마지막 단계를 이미 보냈는지 보지 않음. **체크리스트의 "다음 날 자동 재시도"는 코드상 성립하지 않음**(자동 스캔은 origin 무관 `sent`로 재발송 안 함) — 남은 결함은 ① 수동 버튼 반복 발송 ② 수동 발송 뒤 미종결. 약속 트랙 마지막 단계 `promise_overdue` 수동 발송도 같은 결함 | REM-12·13은 두 단계 모두 "발송된 청구의 시퀀스는 자동 종료" |
| 10 | `Payments::RecordService#enqueue_reminder_notice`는 `over_amount`와 무관하게 전액 마감이면 `paid_thanks`를 인큐 | |
| 23 | "함께 마감" 문구는 **회원 향 `noti_deposit_reply`**(채무자 템플릿 아님 — NEXT17 메모 정정) | PRD PROMISE-7 "함께 마감 유도"와 구현 격차 |
| 16 | 라우트·화면 없음. PRD SEC-4(263행). 랜딕 `_all_features.html.erb:63` "예정" 배지 | |
| 26 | `Promise#compute_this_week_promised_on`: 월~금 접수 → 이번 주 금요일(**금요일 접수 = 당일** → 전날 안내 없음, 월요일 14:00에 바로 "약속일 지남" 재요청 + 회원 알림). `SendService#promise_label`이 `noti_promise`에만 "이번 주 내"로 치환 | 템플릿 변경 불필요(변수값만) |
| 39 | 승인본 `noti_prenotice` 4~6행 "'#{청구서명}' 안내 메시지를 / 오늘 보낼 예정입니다." — 청구번호(16자)가 들어간 줄이 화면 폭을 넘어 조사만 다음 줄로 넘어감. 시각·안내 종류 변수 없음. 문서(ALIMTALK_TEMPLATES.md 14번)에는 "취소되고," 뒤 빈 줄이 없는데 승인본에는 있음 | 시각은 `Reminders::SendSchedule.send_at_for`(대시보드 카드와 같은 단일 출처) |
| 84 | `noti_due_soon` "내일(#{만기일}) 만기인" 고정 — 금요일 실행은 토·일·월 3일 범위(`PrenoticeService#due_soon_range`) | |
| 80 | `billings_helper.rb:52` "…까지 Plus로 이용할 수 있습니다. 이후 Free로 전환됩니다." — 실제 강등은 다음 날 06:05 `SubscriptionRenewalJob`(주말 포함 매일) | |
| 1 | `_hero.html.erb:53` 보조 CTA가 `disabled` — 주석 "SURF-4 앵커 규칙과 충돌". SURF-4는 **표면 간** 이동 규칙이라 랜딩 내 앵커는 무관. PRD LP-1은 보조 CTA "작동 방식 보기"를 정의 | `landing_controller_test.rb:34`가 비활성을 단언(예상 실패 → Tester) |
| 2 | `ReminderTextLibrary::TEXTS` — `{amount}가`(금액은 "N원"이라 "이"가 맞음), 선택 입력 3종이 비면 문장 붕괴, 오타 "접어봅니다" | |
| 5 | `TaxCalculatorService` `net_amount = supply − withholding`(공급가액 기준). 앱(INV-2)은 **총액 − 원천징수** | A-04-2 기대값 967,000은 공급가액 기준 |
| 32 | 드로어(`z-40`)가 열리면 해시버거(`z-20`)를 덮어 닫을 수 없음. 드로어 안에 닫기 버튼 없음 | |
| 35 | 회원 표 4곳 `min-w-[…]`: 청구 목록 720·청구 상세 품목 560·리포트 640×2 | 영업·관리자 화면은 현행 유지(승인안) |
| 86 | `build_refund_confirm_message`가 차단 대상과 무관하게 "환불을 실행할까요? …"로 시작. 차단 판정은 `Orders::RefundService`(Q35 — `target_pass_for`·`remaining_uses < total_uses`) | 추가 후보 |

**재검수 절차(솔라피 가이드 확인)**: "등록이 완료된 템플릿은 수정이 불가능합니다"(승인 완료 후 내용 수정 제한). → 기존 템플릿을 고치지 않고 **새 이름(`*_v2`)으로 신규 등록 → 승인(APPROVED) 확인 뒤 credentials `solapi.template_ids[키]`의 코드 값만 교체 → 커밋·배포**. 그동안 기존 승인본이 계속 발송돼 공백이 없다(`noti2_weekly_digest` v2 선례). 이번 배치의 커밋에는 **credentials 변경이 없다**.

## 1. 태스크·소유권(병렬 안전 3조건 판정)

### T0 — 공유 결선(직렬 선행, developer-lite 1명)
| 파일 | 내용 |
|:--|:--|
| `config/routes.rb` | `resources :exports, only: :show, param: :kind`(SEC-4 — `/app/exports/invoices.csv` 등) |
| `app/models/message_log.rb` | 한글 라벨 단일 출처: `TEMPLATE_LABELS`(헬퍼 19종 + 누락 6종: noti_ticket_reply·noti2_weekly_digest·noti_recurring_issued·noti_recurring_held·noti_tax_issued·phone_verification)·`SKIP_REASON_LABELS`·`STATUS_LABELS`·`RECIPIENT_ROLE_LABELS`·`ORIGIN_LABELS` + `self.template_label`·`self.skip_reason_label` |
| `app/helpers/app/reminders_helper.rb` | 상수·메서드를 `MessageLog`에 위임(배지 라벨은 `STATUS_LABELS`, 톤 맵은 헬퍼 유지) |
| `app/services/reminders/send_schedule.rb` | `self.hour_label(time)` → "오후 2시"·"오전 9시 30분"(KST, 0분 생략) |
| `app/helpers/app/base_helper.rb` | `dash_action_send_time_label` → `"오늘 #{SendSchedule.hour_label(send_at)}"` |

### W1(동시성 3) — A1 ∥ A2 ∥ B
| 태스크 | §7 | 소유 파일 |
|:--|:--|:--|
| **A1** 약속·입금 동작 | 62·10·26(산정·버튼) | `app/services/promises/register_service.rb`, `app/models/promise.rb`, `app/controllers/app/dashboards_controller.rb`, `app/services/payments/record_service.rb`, `app/controllers/app/payments_controller.rb`, `app/controllers/viewer_controller.rb`, `app/views/viewer/show.html.erb` |
| **A2** 발송 엔진 + 알림톡 코드분 | 50·39·26(표기) | `app/services/reminders/dispatch_service.rb`, `app/services/reminders/send_service.rb`, `app/controllers/concerns/reminders_context.rb`, `app/controllers/app/invoices_controller.rb`, `app/views/app/invoices/show.html.erb`(**309~347 버튼 행 구간만**) |
| **B** CSV 내보내기 | 16 | `app/controllers/app/exports_controller.rb`(신규), `app/services/exports/csv_service.rb`(신규), `app/views/app/profiles/_data_export.html.erb`(신규), `app/views/app/profiles/edit.html.erb`(render 1줄), `app/views/landing/_all_features.html.erb` |

### W2(W1 완료 뒤, 동시성 3) — D1 ∥ D2 ∥ D3
| 태스크 | §7 | 소유 파일 |
|:--|:--|:--|
| **D1** 무료 도구 | 2·5 | `app/services/tools/reminder_text_library.rb`, `app/services/tools/tax_calculator_service.rb`, `app/views/tools/tax_calculator.html.erb`, `app/views/tools/reminder_generator.html.erb` |
| **D2** 요금제·랜딩·관리자 문구 | 80·1·(86) | `app/helpers/app/billings_helper.rb`, `app/views/app/billings/show.html.erb`, `app/controllers/app/subscriptions_controller.rb`, `app/views/landing/_hero.html.erb`, `app/views/landing/_how_it_works.html.erb`, [`app/controllers/admin/orders_controller.rb`, `app/views/admin/orders/show.html.erb`] |
| **D3** 모바일 메뉴·표 | 32·35 | `app/views/layouts/app.html.erb`, `app/javascript/controllers/sidebar_controller.js`, `app/views/app/invoices/_table.html.erb`, `app/views/app/invoices/show.html.erb`(**품목 표 구간만** — A2와 같은 파일이라 W2에서 실행), `app/views/app/reports/show.html.erb` |

- 판정: W1·W2 각각 파일 소유권 분리 ✓ / 태스크 간 의존 없음 ✓(A2·B는 T0 산출물만 사용) / 공유 파일(routes·PRD·AGENTS·progress) 태스크에서 수정 안 함 ✓.
- **Developer는 테스트 파일 작성 금지**(7-P Tester 전담). 기존 단언 중 동작이 바뀌는 것은 "예상 실패"로 Tester에 넘긴다.

## 2. 구현 확정안(지시서 기준)

### §7 62(PROMISE-7·REM-7) — A1
- 날짜 약속(`this_week`·`date_selected`) 접수 시 **직전 최신 응답이 `paid_report`이고, 그 회신으로 생긴 보류**(`reminders_suspended_at`이 회신 `created_at`의 ±5초 이내 — 같은 트랜잭션에서 새긴 값)이 남아 있으면 `reminders_suspended_at`을 지운다. U1이 직접 걸은 보류(REM-7)는 건드리지 않는다.
- 대시보드 「마감 대기」는 **최신 응답이 `paid_report`인** 미수 청구만 담는다(새 약속 뒤 카드에서 빠진다).
- 회원 알림은 기존 `noti_promise` 1통으로 충족(새 템플릿 없음). 청구 상태는 기존 규칙(`mark_promised!`) 그대로.

### §7 50(REM-8·12·13) — A2
- `after_send_hook`: `final_d14`·`promise_overdue`는 **origin 무관** `finish_sequence!`. 회원 알림(`noti_promise_unkept`)은 자동 발송일 때만(현행).
- `manual_step_key`: 마지막 단계(기본 트랙 `final_d14` / 약속 트랙 `promise_overdue`, 약속은 최신 약속 이후 이력만 — §7 58)가 이미 발송됐으면 `nil`.
- 스캔(`DispatchService#dispatch`): 미종결·약속 없는 청구의 `final_d14`가 이미 발송됐거나, 최신 약속의 `promise_overdue`가 이미 발송됐으면 `finish_sequence!`로 정합(수동 발송 과거 이력 포함) 뒤 그 청구는 건너뛴다.
- 상세 화면: 마지막 단계를 이미 보낸 활성 청구는 「지금 1통 보내기」·「다음 안내」를 숨기고 "마지막 단계 안내까지 보냈습니다 — 보낼 정기 단계가 더 없습니다." 한 줄. `remind` 직접 요청은 같은 안내로 수렴.

### §7 10(PAY-2·PAY-4·Q22) — A1
- 과다입금(`over_amount > 0`)으로 마감됐으면 `paid_thanks`를 보내지 않는다. 플래시 초과분 안내에 "초과분이 있어 감사 안내는 보내지 않았습니다"를 덧붙인다.

### §7 26(PROMISE-1·4) — A1(산정·버튼) + A2(표기)
- **산정(권장)**: 월~목 접수 → 이번 주 금요일(현행) / **금·토·일 접수 → 다음 주 금요일**. 단일 출처 `Promise.this_week_target_date(base: Date.current)`.
- 뷰어 버튼: 월~목 "이번 주 내에 입금할게요" + 기준일 안내 "금요일(M월 D일)까지 입금하기로 약속됩니다" / 금·토·일 "다음 주까지 입금할게요" + "다음 주 금요일(M월 D일)까지 …".
- `noti_promise`의 `#{약속일}`은 항상 실제 날짜("12월 11일(금)") — "이번 주 내" 치환 폐기.

### §7 39(NOTI-1·REM-11) — A2
- `noti_prenotice` 변수 추가: `발송시각`(`SendSchedule.send_at_for` → `hour_label`), `안내종류`(`steps_due_today`의 첫 단계 → `MessageLog.template_label`).
- 기존 승인본으로도 무해(템플릿에 없는 변수는 무시됨 — 9종 공통 변수를 이미 전 템플릿에 보내는 운영 실측).

### §7 16(SEC-4) — B
- `GET /app/exports/invoices.csv`·`payments.csv`·`message_logs.csv` — `App::ExportsController#show` → `Exports::CsvService.call(user: Current.user, kind:)` → `send_data`(UTF-8 BOM·`text/csv; charset=utf-8`·파일명 `badeuldon-<kind>-YYYYMMDD.csv`). 화면 링크는 경로 헬퍼.
- 열(회원 소유만 — `user_id` 스코프, 다른 회원 데이터 0건):
  - 청구: 청구번호·상태·거래처명·발행일·만기일·마감일·공급가액·부가세·원천징수액·총액·입금 합계·잔액
  - 입금: 입금일·청구번호·거래처명·금액·비고·기록일
  - 발송: 예정(발송) 일시·청구 번호·거래처명·안내 종류·수신 대상·경로·결과·사유 — **전화번호·변수·접수 번호는 내보내지 않는다**(SEC-3 최소화)
- 알 수 없는 kind → 404. 진입점: 프로필 설정 하단 「데이터 내보내기」(회원 탈퇴 위). 랜딕 카드 "예정" 배지 제거·"준비 중인 기능입니다" 문구 정정.

### §7 2(LP-11) — D1
- 토큰을 구절 단위로: `{client}`("OOO 담당자님"/"담당자님"), `{amount}`("N원"/"금액"), `{amount_j}`("N원 청구 건"/"청구 건"), `{due}`("M월 D일 안내드린"/"앞서 안내드린"), `{due_m}`("M월 D일 만기의"/"이번"), `{due_pass}`("만기(M월 D일)를 지나"/"만기를 지나"), `{due_paren}`("(M월 D일 만기)"/""), `{due_after}`("M월 D일 이후"/"여전히"). 조사는 토큰 뒤 고정("이"·"을"·"의")이 어느 치환값에나 맞도록 12종 재작성. 오타 "접어봅니다" → "여쭤봅니다".

### §7 5(LP-11·INV-2) — D1
- 결과 행: 공급가액·부가세·**청구 총액**·원천징수·**실수령액 = 청구 총액 − 원천징수**(앱과 같은 입금 기준) + 보조 줄 "부가세 제외 공급가액 기준: N원". 복사 문구 동일. 클라이언트 즉시 계산 JS 같은 산식(인라인 JS — importmap 규칙 무관).

### §7 80(PLAN-5) — D2
- 해지 안내: "…까지 Plus로 이용할 수 있습니다. Free 전환은 그 다음 날 오전(매일 오전 6시 5분 정기 점검)에 자동으로 처리됩니다." 체험 종료 안내도 같은 형식으로 통일. 강등 잡 설계(일일 배치)는 유지.

### §7 1(LP-1) — D2
- 보조 CTA를 `<a href="#how-it-works">`로, 작동 방식 섹션에 `id="how-it-works"` + `scroll-mt-20`(고정 헤더 여백). SURF-4는 표면 간 규칙이라 무관(주석 정정).

### §7 86(PLAN-9·ADMIN-11) — D2(사용자 확인)
- 차단 대상(대상 패스 `remaining_uses < total_uses`)은 확인창 첫 문장을 "이 주문은 이미 사용한 수금 패스가 있어 환불할 수 없습니다(잔여 N건)."로 바꾸고 실행 버튼은 `disabled`. 판정은 `Orders::RefundService.target_pass_for` 단일 출처.

### §7 32(DESIGN-6) — D3
- 드로어 머리글에 「메뉴 닫기」 버튼(44px, `lg:hidden`), `Escape` 키로 닫기.

### §7 35(DESIGN-7) — D3
- 회원 청구 목록·청구 상세 품목·리포트 2곳: 좁은 화면(`md` 미만)에서는 카드형 목록, 넓은 화면은 표(현행). 영업·관리자 표는 현행 유지.

## 3. 알림톡 재검수 초안(신규 등록 `*_v2`)

| # | 키 | 변경 | 초안 |
|:--|:--|:--|:--|
| 1 | `paid_thanks` | 중복 표현 제거(§7 21) | `'#{청구서명}'에 대한 / 입금이 확인되었습니다. / 확인해 주셔서 감사합니다.` |
| 2 | `partial_paid` | 날짜 중립(§7 22) | `남은 잔액은 #{잔액}원이며, / 입금 기한은 #{만기일}입니다.` |
| 3 | `noti_deposit_reply` | 함께 마감 3줄 삭제(§7 23) | `…확인 후 마감해 주세요.`(끝) |
| 4 | `noti_prenotice` | 줄 단축 + 시각·종류(§7 39) | `#{거래처명}님께 / '#{청구서명}' 청구 건의 / #{안내종류}를 / 오늘 #{발송시각}에 보냅니다.`(이하·버튼 2개 동일) |
| 5 | `noti_due_soon` | "내일" 제거·청구 번호(§7 84·59) | `#{만기일} 만기인 / 청구서를 안내드립니다.` + `▸ 청구 번호: #{청구서명}` |
| 6 | `noti_recurring_issued` | 용어(§7 59) | `▸ 청구 번호: #{청구서명} / ▸ 청구 금액: #{금액}원 / ▸ 입금 기한: #{만기일}` |
| 7 | `issue_notice` | 동일(채무자 발행 안내) | 6과 같은 3줄 |
| 8 | `invoice_notice` | 동일(채무자 D-1) — 변수는 `#{발행인}` 그대로(래퍼 키 변환 대상) | 6과 같은 3줄 + `(내일)` 유지 |

2군(선택 — 채무자 시퀀스 서술형 "결제 예정일" → "입금 기한", 변수 변경 없음): `confirm_d1` "어제가 입금 기한이었던" / `confirm_d1_opened` "입금 기한이 지나" / `requeue_d7` "입금 기한으로부터 일주일" / `final_d14` "입금 기한으로부터 2주가 경과하였습니다".

- `noti_promise`은 **재검수 불필요**(변수값만 실제 날짜로).
- 이번 배치 커밋 범위: 코드(변수·치환)·문서(ALIMTALK_TEMPLATES.md 초안)만. **사용자 할 일**: 솔라피 콘솔에 v2 신규 등록 → 승인 뒤 별도 세션에서 credentials 값 교체 커밋·배포(`noti_due_soon_group` 승인 분과 함께).

## 4. Phase 2 문서 현행화(승인 뒤, 오케스트레이터)
- PRD v0.56: 결정 기록 Q45(§7 62)·Q46(§7 50)·Q47(§7 10)·Q48(§7 26)·Q49(알림톡 재검수 방식·범위) + SEC-4·LP-1·LP-11·PLAN-5·ADMIN-11 구현 확정 보강.
- ALIMTALK_TEMPLATES.md: B-10 v2 초란·12번 주석·14번 문서 정정·키 매핑 표. AGENTS.md 하이라이트 1행.

## 5. 예상 실패(기존 단언 — 7-P Tester가 갱신)
`landing_controller_test.rb:34`(비활성 버튼)·`:409~418`(예정 배지 1종) / `tax_calculator_service_test.rb`(net_amount) / `reminder_text_library_test.rb`(문구) / `promise_test.rb`(금요일 산정) / `send_service_test.rb`("이번 주 내") / `viewer_promise_test.rb`(버튼 라벨) / `invoices_reminders_test.rb`·`app_invoice_reminders_test.rb`(수동 최종 안내) / `register_service_test.rb`(보류 유지) / `billings_helper` 계열 / admin orders 환불 확인창 / `reminder_actions` 시각 라벨.

## 6. 리스크·모호점
- A2는 발송 엔진 코어(`DispatchService`·`SendService`) — 리뷰어 1-hop 필수, 종결 정합이 역약속(§7 58)·재개(REM-12/13)와 충돌하지 않는지 테스트로 확인.
- 과다입금 감사 안내 생략은 이벤트성(재발송 경로 없음) — 기존 `over_amount` 마감 건에 소급하지 않는다.
- 금요일 산정 변경은 기존 this_week 이력(이미 저장된 약속일)에 소급되지 않는다(새 접수부터).
- 배포 뒤 운영 실측 대상: §7 1(랜딩 보조 버튼)·32(모바일 메뉴)·35(카드형 — 아이폰 확인 필요)·16(CSV 엑셀 한글)·86(관리자 확인창).
