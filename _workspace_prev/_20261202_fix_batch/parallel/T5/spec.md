# T5 — 프로필·대시보드·거래처·반복 청구 (절약 Developer 지시서)

배치: 런칭 테스트 결함 일괄 수정(병렬·절약). 계획 `_workspace/01_plan.md`. 관련 Rule: AUTH-1.3(프로필)·NOTI-2·DASH-2·CLIENT-1(삭제 가드)·INV-7(반복 청구).
목적: 회원 화면의 UX 결함 — 프로필 설정의 주석 노출·선택란 스타일, 삭제 확인창 뒤 차단, 반복 청구 표기, 카드 금액, 빈 상태 문구, 터치 영역 — 을 고친다.

## 소유권 화이트리스트(이것만 수정)
`app/views/app/profiles/edit.html.erb`, `app/views/app/shared/_noti_digest_setting.html.erb`, `app/views/app/clients/*`, `app/controllers/app/clients_controller.rb`(destroy 안내만), `app/views/app/recurring_invoices/*`, `app/controllers/app/recurring_invoices_controller.rb`(원천징수 기본값만), `app/views/app/dashboards/*`, `app/services/dashboards/reminder_actions_service.rb`, `app/helpers/app/*`(T2가 쓰는 `promises_helper`·`invoices_helper` 제외), 관련 테스트(`test/controllers/app/profiles_*`, `clients_*`, `recurring_*`, `dashboards_*`, `test/services/dashboards/*`).
**건드리면 안 되는 것**: `app/queries/dashboards/unviewed_idle_query.rb`(T2), `app/views/app/invoices/*`(T2·T4), 문서 3종, routes/db.

## 현황(읽고 시작할 파일)
- `profiles/edit.html.erb`: "프로필 저장" 버튼 아래에 **ERB 주석 안의 `<% end %>`가 주석을 닫아** 개발용 주석이 그대로 출력된다(`render "app/shared/noti_digest_setting"` 한 줄 — 141행 부근). 141·149행 `form.select`에 옵션 해시 `{}` 없이 `class:`를 넘겨 클래스가 HTML에 붙지 않아 브라우저 기본 모양.
- `clients/show.html.erb` 145행: 삭제 버튼 → 확인창 → 수락 뒤에야 "발행 이력이 있는 거래처는 삭제할 수 없습니다". `clients_controller#destroy`는 오류를 alert으로 목록에 돌린다.
- `recurring_invoices/show.html.erb`: 해지(cancelled) 일정에도 "다음 발행일" 표시(43행), 금액 `number_to_currency(…, unit: "₩")`(79·80행), 원천징수 기본이 꺼져 있다(청구서 폼은 프리랜서 기본 켬).
- 「오늘 발송 예정」 카드 금액이 청구 총액(`SendRow`/뷰) — 부분입금 뒤 잔액과 다르다(§7 63). Free 계정 대시보드 빈 상태 문구가 "첫 청구서를 발행하면 오늘 발송 예정·약속일 도래 같은 … 카드로 표시됩니다"(Free는 자동 안내가 없어 카드가 생기지 않는다 — §7 46), 17건 있는 계정에도 같은 문구(§7 19).
- `_noti_digest_setting.html.erb` "저장" 버튼이 21×16px(§7 30).

## 변경 항목
1. **§7 28** — 주석 안 `<% end %>`를 제거(또는 주석을 두 줄로 나눠 `<%# %>`가 중간에 닫히지 않게). 출력에 주석 조각이 없는지 렌더 테스트(`assert_select "main", text: …`로 해당 문자열 부재 단언).
2. **§7 29** — `form.select :remind_start_hour, options, {}, class: …` 형태로 옵션 해시 추가(141·149행과 같은 폼의 다른 select도 확인).
3. **§7 15** — 발행 이력이 있는 거래처(`@client.invoices.exists?` 등 — 뷰에서 쿼리 금지이므로 컨트롤러나 모델 메서드로 판정해 인스턴스 변수로)는 삭제 버튼 옆에 미리 "발행 이력이 있어 삭제할 수 없는 거래처입니다" 안내를 보이고 버튼을 비활성화(또는 확인창 없이 안내만).
4. **§7 20** — 해지(cancelled) 일정은 "다음 발행일" 대신 "해지됨 — yyyy-mm-dd" 표시, 금액은 "원" 표기(다른 화면과 동일 — `number_to_currency(unit: "원", format: "%n원")` 관례 준용), 원천징수 기본값은 청구서 폼과 같게(프리랜서 사업자 유형이면 기본 켬 — 컨트롤러 new에서 설정).
5. **§7 63** — `ReminderActionsService::SendRow`(또는 뷰 헬퍼)의 금액을 잔액(총액 − 입금 누계)으로. 쿼리는 서비스/모델에서만.
6. **§7 19·46** — 오늘의 액션 빈 상태 문구: 자동 안내 자격이 없는 회원(Free·수금 패스 없음)은 "Plus 또는 수금 패스를 이용하면 받을돈이 거래처에 단계별 안내를 대신 보냅니다"로, 자격 있는 회원은 "발행한 지 3일째에 열람이 없거나 만기·약속일이 다가오면 여기에 표시됩니다"처럼 실제로 생기는 조건을 말하도록. 청구가 이미 있는 회원에게 "첫 청구서를 발행하면"이 나오지 않게.
7. **§7 30** — 주간 수금 요약 "저장" 버튼 여백(`min-h-[44px] px-4 py-2` 등)으로 터치 영역 확보.

## 테스트(실행: 해당 파일만)
프로필 렌더(주석 부재·select class), 거래처 상태별 삭제 안내 마크업, 반복 청구 해지 표기·원천징수 기본값, 카드 잔액(부분입금 후), 빈 상태 문구 분기(Free/Plus), 다이제스트 버튼 마크업.

## 검증·산출물
- `bin/rubocop`(변경 파일) 0 에러, `bin/rails test <소유 테스트 파일들>`.
- `_workspace/parallel/T5/03_implementation.md`: 변경 파일·항목별 요약·테스트 결과·확인 필요 사항.

## 공통 제약
- git 명령으로 워크트리 파일을 쓰거나 되돌리지 않는다(`git show HEAD:`·`git checkout`·`git restore`·`git stash` 금지). 수정은 Edit/Write 도구만.
- 화이트리스트 밖 수정 금지. 전체 테스트·서버 부트 금지. 외부 API 실호출 금지. 픽스처 수정 금지·고정 미래 날짜 금지.
- 들여쓰기 2칸·RuboCop 0 에러·뷰에서 쿼리 금지·표현 로직 3줄+ 는 헬퍼. 커밋·푸시 금지.
