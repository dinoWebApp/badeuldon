# 01_plan.md — 런칭 테스트 결함 일괄 수정(병렬 배치 · 절약 모드)

- 요청: "우선 병렬로 진행할 수 있는 모든 것을 묶어서 한 번에 진행" — `LAUNCH_TEST_CHECKLIST.md` §7(77건) 중 **코드 수정 필요·정책 결정 완료** 건.
- 기준: HEAD `9b4578a`, 작업 트리 미커밋 = 문서 2개(`LAUNCH_TEST_CHECKLIST.md`·`AGENTS.md` — 서브에이전트 수정 금지). 백업 `tmp/backups/worktree_before_fix_batch_20261202.tgz`.
- 파이프라인: `parallel` — 0 → 1-P → ✋(multiSelect 태스크 선택 1회) → 2(문서 현행화 직렬) → **T0 공유 결선(직렬 1개)** → 3-P(동시성 상한 3, 3웨이브) → 3-S 통합 → 4 → 5(태스크별 reviewer-lite) → 6? → 7-P(태스크별 tester-lite) → 7-S(`bin/ci` 전체 1회) → 8 → 9.
- 호출 프로필(절약): `badeuldon-developer-lite`·`badeuldon-reviewer-lite`·`badeuldon-tester-lite`.

## 묶음(승인 질의 선택 단위)

| 묶음 | 태스크 | 성격 |
|:---|:---|:---|
| **A. 핵심 결함** | T1 알림 엔진 · T2 뷰어·열람 · T3 가입·계정 (+T0 공유 결선) | 런칭 전 필수 — 발송·열람·가입 |
| **B. 회원 화면·공개 표면** | T4 청구서 폼·티켓·주문 콜백 · T5 프로필·대시보드·거래처·반복 청구 · T6 블로그·오류 화면 | UX 결함·SEO |
| **C. 관리자 콘솔** | T7 공지·영업 직원·감사·계정 생성 폼·폰 폭 | 개선 |
| **D. 정책 구현·카드 등록** | T8 구독 선불·패스 환불 차단·소요 기간 안내 · T9 PC용 카드 등록 전용 페이지 | 결정 완료 건 구현 — 결제 도메인(리스크 높음) |

## 태스크 분해 · 파일 소유권 표

| ID | 이름 | §7 | 소유권(화이트리스트) | 주요 수정 방향 |
|:---|:---|:---|:---|:---|
| **T0** | 공유 결선(선행·직렬) | — | `db/migrate/*`(신규 2), `db/schema.rb`, `config/routes.rb`, `app/javascript/controllers/index.js`, 스텁 JS 2개, 모델 1개 | ① `payment_passes.order_id` 컬럼(integer·null 허용·인덱스) ② `card_registration_tokens` 테이블(user_id·token_digest·expires_at·used_at) ③ 라우트 `POST /b/:token/view`(뷰어 열람 비콘)·`GET /card_registrations/:token`(비로그인 전용 페이지, noindex) ④ Stimulus 스텁 `viewer_beacon`·`card_registration_poll` 등록 — `bin/rails db:migrate` 1회 |
| **T1** | 알림 엔진 | 38·12, 77·9, 64, 58, 65 | `app/services/reminders/*`, `app/jobs/reminders/*`, `app/services/solapi/client_service.rb`, `app/models/message_log.rb`, `test/services/reminders/*`, `test/jobs/reminders*` | ① 같은 번호 발송 간격 띄우기(청구별 동시 → 번호별 20초 간격) + 동일 번호 거부(HTTP_400) 시 70초 뒤 자동 재시도(최대 3회, 멱등 SEC-5) ② D-1·D+1 전날/어제 문구 템플릿(invoice_notice·promise_d1·confirm_d1)은 기준일 당일에만 발송, 하루 늦으면 보내지 않고 사유 기록 ③ PrenoticeService 대상별 오류 격리 + `PrenoticeJob` `retry_on Solapi::ApiError` ④ 재약속 뒤 재개: 약속 단계 발송 여부를 최신 약속 이후 이력만으로 판정, 재약속이 있으면 종결 무효 ⑤ 발송 성공 시 `error_code`·`error_message` 비우기 |
| **T2** | 뷰어·열람·청구 상세 | 75, 24, 36, 67, 33, 34, 68, 27, 25, 44, 45, 30(뷰어) | `app/models/view_event.rb`, `app/services/view_events/*`, `app/controllers/viewer_controller.rb`, `app/views/viewer/*`, `app/views/layouts/viewer.html.erb`, `app/javascript/controllers/viewer_beacon_controller.js`, `app/models/invoice.rb`, `app/controllers/app/invoices_controller.rb`, `app/views/app/invoices/show.html.erb`와 상세 파셜, `app/helpers/app/promises_helper.rb`·`invoices_helper.rb`, `app/queries/dashboards/unviewed_idle_query.rb`, 관련 테스트 | ① `BOT_UA_PATTERN`에 스캐너·미리보기 UA 추가 + 열람 기록을 **JS 비콘**(T0 라우트)으로 — 봇은 JS가 없어 기록 안 됨 ② 첫 열람 판정을 열람 이력 기준으로(부분입금·연체 청구도 알림) ③ 미열람 카드에 연체 청구 포함 ④ `promise_kind_label`에 refusal ⑤ iOS 날짜 입력란 돌출·뷰어 표 금액 열(폰에서 열 축소) ⑥ 거부 뒤 뷰어에 "이미 접수된 거부" 안내 ⑦ 회원 발송 이력 — 한도 실패 문구를 쉬운 말로 + 「다시 보내기」 ⑧ 자동 안내 현황에 약속 트랙 일정 표시 ⑨ 무효 청구 배너 문구 분기 ⑩ 한도로 발행 실패 시 초안 화면 정상 렌더 + 요금제 링크 |
| **T3** | 가입·계정 | 47, 43, 41, 40, 42 | `app/controllers/registrations_controller.rb`, `app/models/user.rb`(비밀번호 검증·`complete_signup!` 가드), `app/views/registration/*`, `app/javascript/controllers/phone_verification_controller.js`, `app/services/phone_verifications/*`, 관련 테스트 | ① 추천 코드 없으면 `attach_referral!` 즉시 반환(실패 감사 로그 없이) ② `rate_limit` 두 개에 `name:` 지정 ③ 가입 실패 재렌더 때 휴대폰 인증 완료 상태 유지 ④ 비밀번호 최소 8자 검증 + 화면 안내(AUTH-1 보강 — 기존 계정은 로그인 불가로 만들지 않고 다음 변경 때 적용) ⑤ "이미 가입된 휴대폰 번호입니다" 문구 |
| **T4** | 청구서 폼·티켓·주문 콜백 | 7, 8, **54**, 17, 18, 74, 66 | `app/javascript/controllers/invoice_form_controller.js`, `app/views/app/invoices/_form*.erb`·`_item_fields*.erb`, `app/views/app/items/*`, `app/controllers/app/tickets_controller.rb`, `app/views/app/tickets/*`, `app/controllers/app/orders_controller.rb`, `app/views/app/orders/*`, `app/controllers/app/legal_documents_controller.rb`, `app/views/app/legal_documents/*`, 관련 테스트 | ① 폼 금액 요약 실시간 갱신 ② 품목 라이브러리 선택 동작(`data-role` 추가) ③ 티켓 422 오류 문구·429 안내(실패 제출은 횟수에서 제외 검토) ④ 결제 창 사용자 취소 문구("결제를 취소했습니다…")·대기 주문 재사용 안내 ⑤ 내용증명 "30일 이상" 문구를 동작(31일째부터)과 정합 |
| **T5** | 프로필·대시보드·거래처·반복 청구 | 28, 29, 15, 20, 63, 19, 46, 30(회원) | `app/views/app/profiles/edit.html.erb`, `app/views/app/shared/_noti_digest_setting.html.erb`, `app/views/app/clients/*`, `app/views/app/recurring_invoices/*`, `app/views/app/dashboards/*`, `app/services/dashboards/reminder_actions_service.rb`, 관련 테스트 | ① 프로필 설정의 개발용 주석 노출 제거 + 시각 선택란 스타일 ② 발행 이력 있는 거래처 삭제 버튼에 사전 안내 ③ 해지한 반복 청구에 다음 발행일 숨김·"₩"→"원"·원천징수 기본값 일치 ④ 「오늘 발송 예정」 카드 금액을 잔액으로 ⑤ Free 계정 빈 상태 문구 ⑥ 터치 영역(주간 요약 저장 버튼 등) |
| **T6** | 블로그·도구·오류 화면 | 72, 73, 3, 4, 6, 14, 31 | `app/views/layouts/blog.html.erb`, `tools.html.erb`, `app/views/blog/*`, `app/views/tools/*`, `app/helpers/blog_helper.rb`, `app/controllers/blog_controller.rb`, `app/services/blog_posts/render_service.rb`, `public/400.html`·`404.html`·`422.html`·`500.html`, 관련 테스트 | ① 블로그·도구 레이아웃의 중복 `yield :head` 제거 + `assert_select … count: 1` 가드 ② 카테고리 페이지 제목·설명·canonical ③ 도구·블로그 페이지 `<title>` 지정 ④ "실전 문해" 오탈자 ⑤ 공개·회원 표면의 영어 기본 404·400·422·500 화면을 한국어 안내로(정적 페이지) |
| **T7** | 관리자 콘솔 | 48, 49, 57, 70, 71 | `app/controllers/admin/{notices,sales_reps,members,admins}_controller.rb`, `app/views/admin/*`(orders 제외), `app/views/layouts/admin.html.erb`, `app/models/notice.rb`, 관련 테스트 | ① 공지 예약 상태(시작 전) 구분 ② 코드 재생성 "당일 발급분 존재(무변경)" 안내 ③ 거부된 플랜 변경 감사 로그 ④ 계정 생성 폼 `autocomplete` 지정 ⑤ 내비 줄바꿈 + 표 스크롤 컨테이너 |
| **T8** | 구독 선불·환불 정책·주문 화면 | 53, 60, 61, 55 | `app/models/subscription.rb`, `app/models/payment_pass.rb`, `app/services/subscriptions/upgrade_service.rb`, `app/services/orders/{refund_service,fulfill_pass_service}.rb`, `app/controllers/admin/orders_controller.rb`, `app/views/admin/orders/*`, `app/views/pages/*`(환불 정책), `test/controllers/pages_policy_test.rb`, 관련 테스트 | ① **선불**: 체험 중 카드 등록 → 주기 끝 = 체험 종료일(해지하면 거기서 종료), 체험 없이 등록 → 즉시 첫 차감; 갱신 잡은 체험 종료 시점에 첫 차감 ② 수금 패스 1건이라도 사용(잔여 < 총량)하면 PG 취소 **전**에 환불 차단 + 확인창에 잔여 건수·차단 감사(`payment_passes.order_id` 연결, T0 컬럼) ③ 관리자 확인창·결과·공개 환불 정책에 소요 기간 안내(체크카드 2~5·신용카드 2~3 영업일) ④ 주문 상태 한글 라벨·결제일 열·메타데이터 접기 |
| **T9** | PC 카드 등록 전용 페이지 | 51, 56 | `app/controllers/app/card_registrations_controller.rb`(신규), `app/models/card_registration_token.rb`, `app/views/app/card_registrations/*`, `app/controllers/app/subscriptions_controller.rb`, `app/views/app/billings/show.html.erb`, `app/javascript/controllers/portone_billing_controller.js`, `card_registration_poll_controller.js`, 관련 테스트 | ① PC 요금제 화면: 「QR로 카드 등록」 → 24시간·1회용 토큰 발급 → QR + URL 표시 ② 토큰 페이지(비로그인, noindex): 「카드 등록하기」 → 포트원 SDK → 콜백 → `register_card`(기존 검증·재등록 가드 재사용) → "카드 등록이 완료되었습니다" → 토큰 무효화 ③ PC 요금제 화면은 완료 감지(Turbo 폴링) → "카드 등록이 완료되었습니다" + 등록란 사라짐 ④ 상태별 요금제 문구(해지 뒤 "자동 결제 정지" 등) |

### 웨이브(동시성 상한 3)
- W0: T0 (직렬) → W1: T1 ∥ T2 ∥ T3 → W2: T4 ∥ T5 ∥ T6 → W3: T7 ∥ T8 ∥ T9 → 3-S 통합.

### 공유 파일 규칙(3-S에서만 반영)
- `config/routes.rb`·`db/migrate`·`db/schema.rb`·`app/javascript/controllers/index.js`·PRD/AGENTS·`progress.json`: **T0과 오케스트레이터만**. 병렬 Developer는 자기 화이트리스트 파일만 수정(Edit/Write만, git 되돌림 금지), 자기 경로 스코프 테스트만 실행.
- `test/fixtures/*` 공유 파일은 수정하지 않는다(필요한 레코드는 테스트 안에서 생성).

## 제외(사용자 결정 필요 — 이번 배치 범위 밖)
§7 62(이미 입금했어요 뒤 약속 보류) · 50(수동 최종 안내 반복·종결 기준) · 10(과다입금 감사 안내) · 16(CSV 내보내기 구현 여부) · 1(랜딩 보조 CTA) · 2(독촉 문구 생성기) · 5(3.3% 계산기 기준) · 23(함께 마감 문구) · 26·37·39(알림 문구 — 솔라피 재검수) · 21·22·59(알림톡 표기 — 재검수) · 32·35(모바일 메뉴·표 카드형).

## 리스크
1. **T8 결제 도메인**은 실결제 경로 — 운영 배포 뒤 첫 실결제·갱신으로 재실측 필요(자동 테스트는 대역). T8과 T9는 같은 도메인이지만 파일을 분리했고 `upgrade_service#register_card`는 T9가 수정하지 않는다(T8만).
2. **T1 ②(하루 늦은 D-1·D+1 미발송)**는 "늦게라도 보낸다"에서 "안 보낸다"로 바뀌는 동작 변경 — D+7 재안내는 그대로 나간다. 솔라피 재검수 없이 할 수 있는 선택지다(날짜 독립 문구 추가는 별도).
3. **T2 열람 비콘**은 JS가 없는 환경(일부 인앱·접근성 도구)에서 열람이 기록되지 않음 — 서버 쪽 UA 제외는 그대로 두고 이중 방어. VIEW-1 인앱 QA는 배포 후 실기 확인.
4. **T3 ④ 비밀번호 8자**는 기존 짧은 비밀번호 계정을 막지 않는다(가입·변경 시만) — PRD AUTH-1 보강.
5. 절약 모드(Flash/low) 개발자 9개 병렬 — 리뷰·전체 테스트 게이트로 보정, 3-S에서 `bin/ci` 통과 전까지 커밋·배포 없음.
6. 운영 배포는 이 배치 완료·`bin/ci` 통과 뒤 사용자 요청 시.

## 3-S 통합 대기 목록 (웨이브 진행 중 수집)
- T1: `test/controllers/app/invoices_reminders_test.rb`(299·326행)·`test/services/dashboards/reminder_actions_service_test.rb`(311·332행) — DispatchService가 비동기 enqueue로 바뀌어 `perform_enqueued_jobs` 감싸기 필요. `app/helpers/app/reminders_helper.rb` SKIP_REASON_LABELS에 `DATE_BOUND_PASSED` 문구 추가(담당: T2가 reminders_helper 소유).
- T3: 비밀번호 재설정 화면 `minlength: 8` 보강 후보(`app/views/passwords/edit.html.erb` — 소유 미정이면 3-S에서 오케스트레이터 판정)·`ko.yml` 이관 검토.
- T2: 시스템 `test/system/viewer_refusal_test.rb:42` 갱신 필요(거부 안내 문구·버튼 미노출 단언) · `test/controllers/app/dashboards_actions_test.rb:188` 미열람 카드 건수 3→4(overdue 포함) · Tailwind 리빌드(`sm:table-cell`) · DATE_BOUND_PASSED 문구가 reminders_helper에 반영됐는지 3-S에서 확인.
- T6: 기존 블로그 글의 표 정렬은 `BlogPost.find_each(&:save!)`로 재렌더 필요(운영 배포 뒤 1회 — 운영 글 0건이라 현재는 불필요).
- T5: T1·T2 파생 테스트 조정을 T5가 완료(invoices_reminders_test는 T5 소유 밖이라 확인 필요 — 3-S에서 `bin/rails test test/controllers/app/invoices_reminders_test.rb`로 검증) · 해지 반복 청구 해지일은 updated_at 표시(cancelled_at 컬럼 없음) · 주간 요약 버튼은 기존 빌드 클래스라 Tailwind 리빌드 불필요(T2의 sm:table-cell만 리빌드 대상).
- T9: Tailwind 리빌드 대상 추가(`md:block`·`md:hidden` — T2의 `sm:table-cell`과 함께) · 3-S 권장: `ApplicationHelper::NOINDEX_PATH_PREFIXES`·`public/robots.txt`에 `/card_registrations/` 추가(오케스트레이터 판정 — 헤더·메타가 이미 있어 이중 방어로 추가) · 운영 실측: PC QR → 휴대폰 등록 → PC 폴링 완료.
- T7: 코드 재생성 안내는 기존 구현 확인(무변경 — 테스트 단언만 추가) · 관리자 결제 목록 표(`admin/orders/index.html.erb`) 스크롤 컨테이너는 T8 소유 — 3-S에서 T8 결과 확인.
- T8: T7이 넘긴 관리자 결제 목록 표 스크롤은 T8이 상세·목록 재작성 시 처리했는지 3-S에서 확인 · 운영 배포 뒤 실측: 체험 없는 회원 즉시 첫 차감·체험 중 등록→해지(체험 종료 만료)·갱신 잡 첫 차감·패스 order_id 저장·사용 패스 환불 차단·미사용 전액 환불 재조회.

## 7-P 위임 시 Tester 필수 처리 목록(오케스트레이터가 Phase 6에서 반영한 것 + 미해결)
- [완료] T1-C1·C2: SendService에 DATE_BOUND 실행 계층 가드(창 안 판정·DATE_BOUND_PASSED skip)·DispatchService#nominal_on_for(public)·PrenoticeService today_at_9 sec/usec 절단(W-3).
- [진행 중] send_service_test.rb의 Q37 파생 정합 — 오케스트레이터가 5곳 갱신 후 **3 failures·2 errors 남음**(627·797·720·761행 부근: 창 밖 재예약→다음 날 실행 시나리오가 Q37 하에서 차단되는 것을 단언하도록 재작성 필요. 720행은 :rescheduled 예상인데 가드 순서(창 안이면 즉시 발송) 때문에 :sent가 나옴 — 시나리오 재구성 필요). Tester가 마무리한다.
- T2-C1: TrackService에 unsettled? 가드(first_viewed = first && @invoice.unsettled?) + paid 첫 열람 noti_opened 미인큐 회귀 테스트 — Tester 또는 T2 재위임으로 반영(아직 미반영).
- T2-W1: 약속 트랙 일정 문구의 자격 분기(@reminder_eligible) — 미반영.
- T2-W2: invoices_helper의 HTTP_400 판정을 Solapi::ApiError::RATE_LIMIT_MESSAGE_PATTERN 재사용으로 단일화 — 미반영.
- 리뷰 반영 완료: T9-C1(쿠폰 스냅샷 감사)·T9-C2(즉시 과금 고지)·T6-W1(data-class 정규식)·T7-W(주석).

## Phase 6 완료 기록(오케스트레이터 직접 반영 — 2026-12-02 저녁)
- T1-C1·C2: SendService에 auto 경로 한정 DATE_BOUND 실행 가드(창 안 판정·DATE_BOUND_PASSED skip)·DispatchService#nominal_on_for(public)·PrenoticeService today_at_9 sec/usec 절단(W-3). W-1(죽은 코드)·W-2(수동 경로 정합)는 후속 과제로 기록.
- T2-C1: TrackService `first_viewed = first && @invoice.unsettled?` + paid 첫 열람 미인큐 회귀 테스트. W-1(약속 트랙 문구 자격 분기)·W-2(RATE_LIMIT_MESSAGE_PATTERN 재사용)·W-3(재발송 버튼 숨김)는 후속 과제로 기록.
- 파생 테스트 정합: send_service_test 5곳 재작성(Q37 차단 단언·requeue_d7 전환·PROMISE-4 재구성) — 53 runs 0F·reminders 전체 176 runs 0F.

## 시스템 테스트(커밋 전 실행 — 2026-12-02 저녁)
- 24 runs — T8 관리자 주문 화면 재작성으로 2건 단언 갱신("만료가 임박한…"→"10건 차감됩니다"·"4,000₩"→"4,000원") → **24 runs 0 failures**(viewer_refusal_test 갱신분 포함).
- 시스템 테스트 최종: **24 runs 0 failures**(T8 주문 화면 단언 2건 갱신 포함 — 확인창 금액 표기가 "4,000원"으로 바뀐 것).
