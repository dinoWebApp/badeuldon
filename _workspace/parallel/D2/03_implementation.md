# D2 — 요금제 안내·랜딩 CTA·관리자 환불 확인창(§7 80·1·86) 구현 기록

## 변경 파일
- `app/helpers/app/billings_helper.rb` — `plan_status_description` `:cancelled` 분기 문구를 "Free 전환은 그 다음 날 오전에 자동으로 처리됩니다"로 변경(PLAN-5, 시각 미표기).
- `app/controllers/app/subscriptions_controller.rb` — cancel 성공 notice를 "결제 기간 종료 다음 날 오전에 Free로 전환됩니다"로 변경(PLAN-5).
- `app/views/app/billings/show.html.erb` — 79~81행 해지 안내에 "종료 다음 날 오전에 Free로 전환됩니다." 덧붙임(카드 등록 문구는 미변경).
- `app/views/landing/_hero.html.erb` — 비활성 button을 `#how-it-works` 앵커 link_to로 교체(지시서 지정 클래스 그대로, SURF-4 주석 포함).
- `app/views/landing/_how_it_works.html.erb` — section에 `id="how-it-works" class="scroll-mt-20"` 추가.
- `app/services/orders/refund_service.rb` — `self.pass_in_use?(order)` 클래스 메서드 추가(`target_pass_for` 아래, Q35). 기존 `verify_pass_unused!` 등 미변경.
- `app/controllers/admin/orders_controller.rb` — `set_order`에 `@refund_blocked = Orders::RefundService.pass_in_use?(@order)` 추가, `build_refund_confirm_message` 차단 분기(첫 문장 "이 주문은 이미 사용한 수금 패스가 있어 환불할 수 없습니다(잔여 N건). PG 취소 요청은 보내지 않습니다.").
- `app/views/admin/orders/show.html.erb` — 주황 경고에 "환불은 실행할 수 없습니다." 덧붙임, submit에 `disabled: @refund_blocked` + `disabled:opacity-50 disabled:cursor-not-allowed`.

## Rule ID 매핑
- PLAN-5: billings_helper·subscriptions_controller·billings/show 문구
- LP-1·SURF-4: landing/_hero 앵커 CTA·landing/_how_it_works 앵커 id
- PLAN-9·ADMIN-11·Q35: refund_service.pass_in_use?·orders_controller @refund_blocked·확인창 문구·submit 비활성

## 검증
- `bin/rubocop` 변경 .rb 4파일 0건, `bin/rails zeitwerk:check` 통과, ERB 구문 4파일 ok.
- `bin/rails test test/controllers/landing_controller_test.rb test/controllers/admin/orders_controller_test.rb test/services/orders`: **125 runs, 4 failures, 0 errors**.
- `test/helpers/app/billings_helper_test.rb`는 존재하지 않음(헬퍼 테스트 미작성 상태 — Tester 참고).

## 예상 실패(고치지 않음 — Tester 판정 대상)
1. `test/controllers/admin/orders_controller_test.rb:418` `주문_상세_확인창에는_수금_패스_잔여_건수와_환불_소요_기간_안내가_포함된다_(Q35·§7_61)` — 차단 대상 주문의 확인창 문구가 첫 문장 방식으로 바뀌어 "4,000원" 미포함(§7 86 의도된 변경).
2. `test/controllers/landing_controller_test.rb:63` `표면_①의_a_요소는_가입_CTA…앵커_허용` — 앵커 a 요소 1→2개(LP-16 앵커 허용 개정 시절 단언, §7 1 의도된 변경).
3. `test/controllers/landing_controller_test.rb:409` `all_features_배지는_예정_1종…` — `app/views/landing/_all_features.html.erb`는 타 태스크 소유·이미 수정됨(본 태스크 무관).
4. `test/controllers/landing_controller_test.rb:27` `LP-1_구성요소_4종이_모두_노출된다_(LP-1)` — 비활성 button 제거로 `button[disabled]` 1→0(§7 1 의도된 변경).

## 메모
- 포트원 실호출 없음(서비스 테스트는 기존 stub 경로만 실행). `verify_pass_unused!` 등 기존 환불 동작 미변경.
- 화이트리스트 밖 파일 미수정. `_all_features.html.erb` 미건드림.
