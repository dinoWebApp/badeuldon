# T5 리뷰 — 프로필·대시보드·거래처·반복 청구

**status: APPROVED** (BLOCKER 0 · CRITICAL 0 · WARNING 0 — 비차단 관찰 3)

- 검증일: 2026-12-02 · reviewer-lite · 읽기 전용(파일 수정 없음)
- 근거: `_workspace/parallel/T5/spec.md` · `03_implementation.md` · git diff(HEAD 대비) 전수 대조
- 실행: 소유 테스트 6파일 **126 runs, 844 assertions, 0 failures, 0 errors** · RuboCop(변경 Ruby 10파일) **0 offenses**

## 1. 지시서 7개 항목 정합 판정

| 항목 | 판정 | 근거 |
|:---|:---|:---|
| §7 28 주석 노출 제거 | OK | 주석 내 `%>`(조기 종료 원인) 제거 확인. 렌더 단언 존재 — `main` 텍스트에 `app_profile_path`·`noti_digest_setting`·`%>` 부재 + body에 "app_profile_path 폼" 부재(profiles_controller_test) — ⑤ 렌더 수준 검증 충족 |
| §7 29 select 옵션 해시 | OK | 141·149행 `{}` 추가 — `profile_input_classes`가 HTML 속성으로 부착. 테스트가 `select[...].rounded-xl.border` 단언 |
| §7 15 삭제 사전 안내 | OK | 아래 2절 ② 참조 — 모델 가드와 동일 조건, 서버 가드 불변 |
| §7 20 해지 표기·원 표기·원천징수 기본값 | OK | cancelled 분기 "해지됨 — yyyy-mm-dd", `number_to_currency(unit: "₩")` → 프로젝트 표준 `won()`(지시서의 관례 준용보다 단일 출처 — 우수). `withholding_enabled: Current.user.freelancer?`는 `invoices_controller#new`(INV-2 프리랜서 기본)와 동일 판정 — ⑥ 일치 확인. freelancer/business 분기 테스트 존재 |
| §7 63 카드 잔액 | OK | 아래 2절 ① 참조 |
| §7 19·46 빈 상태 문구 | OK | `Result#reminder_eligible` — `User#reminder_eligible?` 1회 산출(단일 출처 — TodaysSendsQuery·SendService 가드와 동일 판정점). 문구 분기는 헬퍼 `dash_action_empty_message`(표현 로직 헬퍼 분리 준수). Free/패스/Plus/청구 보유 4케이스 테스트 |
| §7 30 저장 버튼 터치 영역 | OK | `min-h-11 px-4 py-2` + 딥 그린 액센트·포커스 링. **빌드된 tailwind.css에 클래스 전부 존재 확인**(`hover\:bg-emerald-100:hover`·`border-emerald-700\/40` 이스케이프 셀렉터 포함 — 리포트가 검증하지 못한 부분까지 직접 확인, 리빌드 불요) |

## 2. 리뷰 초점 정합

① **잔액 계산** — `ReminderActionsService#build_todays_sends`: 입금 누계를 `Payment.where(invoice_id: …).group(:invoice_id).sum(:amount)` **단일 쿼리**로 산출(N+1 없음), 값은 `SendRow.remaining_amount`로 전달해 뷰 쿼리 0건. 음수 방지 `[총액 − 입금, 0].max`는 `Invoice#remaining_amount`(Q22 과다입금 클램프)와 동일 산식. invoice id는 TodaysSendsQuery(user.invoices 스코프) 출처라 소유권 격리 유지.

② **삭제 가드** — 컨트롤러가 `@has_issued_invoices`(show)·`@issued_client_ids`(index, distinct.pluck 단일 쿼리)를 모델 가드(`Client#prevent_destroy_with_issued_invoices` — `where.not(status: :draft)`)와 **동일 조건**으로 산출. 뷰는 ivar만 소비(`_client.html.erb`는 `@issued_client_ids&.include?` — nil 안전). UI는 사전 안내일 뿐 서버 `destroy` 모델 가드가 불변 → 우회 경로 없음(ivar 누락 시에도 서버 가드가 최종 차단). `@client`가 `Current.user.clients` 출발점이라 컨트롤러 조건(user 스코프 추가)과 모델 가드(client 전체)의 모집단도 일치.

③ **해지 `updated_at` 표기** — `cancelled_at` 컬럼 부재·해지가 종결 상태인 점을 리포트에 정직히 기록. 대체 불가능성 확인: `RecurringInvoice.due_or_overdue`가 `active` 한정이라 잡이 cancelled 행을 절대 갱신하지 않고, edit 액션·cancelled resume 경로도 없어 **해지 시점 이후 `updated_at` 불변** — 표기가 실제 해지일과 일치 유지됨(관찰 N-1).

④ **빈 상태 문구 단일 출처** — `reminder_eligible?` 경유 확인(위 표). 컨트롤러 비수정·뷰 쿼리 0건 유지.

⑤ **ERB 주석** — 렌더 단언으로 실제 노출 제거 검증(위 표). T5 소유 뷰 8파일의 나머지 `<%#` 주석에도 조기 종료 유발 `%>` 없음.

⑥ **원천징수 기본값** — `freelancer?`(enum predicate) — 청구서 폼 new와 동일 식. 반복 청구 new 폼의 `form.check_box :withholding_enabled`가 기본값을 반영함을 checked/not 단언으로 검증.

## 3. 스코프·교차 태스크

- 변경 파일 전부 T5 화이트리스트 내. `recurring_invoices_controller.rb`는 지시서 허용 범위(원천징수 기본값만)대로 `new` 1곳만 수정. `unviewed_idle_query.rb`(T2)·`app/views/app/invoices/*`(T2·T4)·routes/db·문서 비접촉 확인.
- **T1/T2 의존 조정 3곳**(dashboards_actions_test:188 count 4 — T2 Q36, reminder_actions_service_test 185/226 — T1 Q37, 311/332 `perform_enqueued_jobs` — T1 Q38)은 T5 화이트리스트 내에서 리포트에 명시된 대로 수행됐고 현재 트리(T1·T2 반영)에서 통과. 3-S 통합 시 T1·T2 변경이 되돌려지면 이 테스트들이 함께 실패하는 **의도된 결합**임을 통합 담당자가 인지할 것.

## 4. 이슈 (비차단 관찰 — 수정 요구 없음)

- **N-1 (관찰)** `recurring_invoices/show.html.erb:45`·`index.html.erb:46` — 해지일을 `updated_at` 우회 표기. 현재는 안전(3절 ③), 단 **향후 cancelled 행에 쓰기를 추가하는 기능**(예: 해지 사유 기록)이 생기면 날짜가 흔들린다. 그 시점에 `cancelled_at` 컬럼 전환이 정답 — 지금 마이그레이션을 요구하지 않음.
- **N-2 (관찰)** `app/views/app/clients/_client.html.erb:41` — `@issued_client_ids&.include?(client.id)`는 부분적 O(n·m)이고, ivar 없는 문맥에서 이 파셜을 재사용하면 nil 폴백으로 활성 삭제 버튼이 나온다(서버 가드가 막으므로 데이터 훼손은 없음). 현재 사용처는 index뿐이라 결함 아님 — 재사용 시 ivar 세팅을 잊지 않을 것(원하면 컨트롤러에서 `Set` 변환).
- **N-3 (관찰)** `build_todays_sends`는 `scheduled_today_keys`가 빈 후보인 청구에도 `remaining`을 먼저 계산(무해한 소량 낭비). 다음 정리 기회에 무시 가능.

## 5. Tester 중점 테스트 제안

1. 발행 이력 보유 거래처: 상세·목록의 disabled 삭제 버튼이 클릭 불가인지 + draft-only 거래처는 삭제가 최종적으로 성공하는지(서버 가드 경로 회귀).
2. 부분입금 후 대시보드 「오늘 발송 예정」 금액 = 잔액(과다입금 건은 0원 표기) — 카드의 「보류하기」가 이 동작을 바꾸지 않는지.
3. 해지 반복 청구 상세·목록: "다음 발행일" 미노출·"해지됨 — 날짜"가 해지 실행 시각과 일치(시스템 테스트로 해지 직후 화면 확인).
4. Free(자격 없음)↔패스 보유↔Plus 회원의 빈 상태 문구 전환 — 자격 판정은 만료 임박 패스 경계에서도 `reminder_eligible?`과 일치하는지.
