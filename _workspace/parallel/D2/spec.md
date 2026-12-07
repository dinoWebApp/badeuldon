# D2 — 요금제 안내·랜딩 CTA·관리자 환불 확인창(§7 80·1·86) · developer-lite 지시서 · W2

## Pipeline: **Parallel**(병렬 배치) · 테스트 파일 작성·수정 **금지**
소유권 화이트리스트(이 목록만 수정): `app/helpers/app/billings_helper.rb`, `app/controllers/app/subscriptions_controller.rb`,
`app/views/app/billings/show.html.erb`(필요할 때만), `app/views/landing/_hero.html.erb`, `app/views/landing/_how_it_works.html.erb`,
`app/services/orders/refund_service.rb`, `app/controllers/admin/orders_controller.rb`, `app/views/admin/orders/show.html.erb`

## 공통 제약
- 화이트리스트 밖 파일이 필요하면 멈추고 보고한다(BLOCKED). git 명령으로 워크트리 파일을 쓰거나 되돌리지 않는다(읽기는 `git diff`만, 수정은 Edit/Write만).
- 문서·`.zcode/progress.json`·`config/credentials.yml.enc` 수정 금지. PRD는 아래 행만 읽는다.
- 자기 파일·경로 범위만 검증(전체 `bin/rails test` 금지). 로그는 건수와 실패 스택 30~50줄만. **포트원·솔라피 실호출 금지**(기존 stub 테스트만 실행, 임시 테스트 금지 — 특히 환불 경로).
- 기존 테스트가 기대와 다르게 실패하면 고치지 말고 `03_implementation.md`의 "예상 실패"에 적는다(랜딩 보조 버튼 비활성 단언·요금제 안내 문구·환불 확인창 문구는 예상 실패). 같은 오류 2회 연속 실패 시 `BLOCKED`.
- 완료 보고: `_workspace/parallel/D2/03_implementation.md`(불릿 위주 40줄 이내).

## 작업
### 1. §7 80 — 해지 안내를 실제 강등 시점과 맞춘다 (PLAN-5)
강등은 매일 06:05(KST, 주말 포함) 갱신 잡에서 일어나므로(기간 종료 다음 날 오전) 문구를 그에 맞춘다. 시각을 문구에 박지 않는다(설정값이 바뀌어도 문구가 참이게).
- `app/helpers/app/billings_helper.rb#plan_status_description`의 `:cancelled` 분기:
  `"#{display_datetime(subscription.current_period_end)}까지 Plus로 이용할 수 있습니다. Free 전환은 그 다음 날 오전에 자동으로 처리됩니다."`
- `app/controllers/app/subscriptions_controller.rb` 해지 성공 플래시(122행 부근): "Plus 구독이 해지되었습니다. 결제 기간 종료 다음 날 오전에 Free로 전환됩니다."
- `app/views/app/billings/show.html.erb`의 해지 관련 안내(80행 부근 "해지 시 현재 결제 기간 말까지 이용할 수 있습니다.")에 "종료 다음 날 오전에 Free로 전환됩니다."를 덧붙인다. 카드 등록 상태 문구(`card_registration_status_text`)의 날짜 표기는 그대로 둔다.

### 2. §7 1 — 랜딩 보조 CTA 작동 (LP-1·SURF-4)
SURF-4는 **표면 간** 이동 규칙이라 같은 페이지 안의 앵커 이동과 무관하다(종전 "충돌" 판단은 오기).
- `app/views/landing/_hero.html.erb` 52~57행: `disabled` 버튼을 같은 페이지 앵커 링크로 교체 —
```erb
<%# LP-1 보조 CTA — 같은 페이지의 작동 방식 섹션으로 이동한다(SURF-4는 표면 간 이동 규칙이라 랜딩 내 앵커와 무관하다 — 2026-12-07 §7 1). %>
<%= link_to "작동 방식 보기", "#how-it-works",
      class: "mt-8 inline-flex min-h-11 items-center justify-center rounded-xl border border-emerald-800 px-6 py-3 text-base font-semibold text-emerald-800 transition duration-150 hover:bg-emerald-50 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-emerald-700" %>
```
- `app/views/landing/_how_it_works.html.erb` 2행: `<section id="how-it-works" class="scroll-mt-20 bg-cream">`.

### 3. §7 86 — 차단 대상 주문의 환불 확인창 (PLAN-9·ADMIN-11·Q35)
- `app/services/orders/refund_service.rb`: 클래스 메서드 추가(`target_pass_for` 바로 아래). `verify_pass_unused!` 등 기존 동작은 바꾸지 않는다.
```ruby
# Q35 — 사용한 수금 패스 주문인가(환불 차단 대상 판정의 단일 출처: 사전 가드·관리자 확인창 공용).
def self.pass_in_use?(order)
  pass = target_pass_for(order)
  pass.present? && pass.remaining_uses < pass.total_uses
end
```
- `app/controllers/admin/orders_controller.rb#set_order`: `@refund_blocked = Orders::RefundService.pass_in_use?(@order)` 추가.
- `build_refund_confirm_message`: 차단 대상이면 첫 문장부터 사실을 알린다 —
  `"이 주문은 이미 사용한 수금 패스가 있어 환불할 수 없습니다(잔여 #{@refund_target_pass.remaining_uses}건). PG 취소 요청은 보내지 않습니다."` (차단 대상이 아닐 때는 현행 문구 그대로)
- `app/views/admin/orders/show.html.erb` 실행 폼의 submit에 `disabled: @refund_blocked`(비활성일 때 `disabled:opacity-50 disabled:cursor-not-allowed`), 기존 주황 경고 문구는 그대로 두고 끝에 "환불은 실행할 수 없습니다."를 덧붙인다.

## Rule ID·PRD 범위(이 행만 읽기)
PLAN-5(214행)·PLAN-9(217행)·ADMIN-11(286행)·Q35(498행)·SURF-4(334행)·LP-1(345행).

## 검증(자기 파일 범위만)
- `bin/rubocop` 변경 .rb 5파일 0건, `bin/rails zeitwerk:check`
- ERB 구문 3파일(`ruby -e 'require "erb"; ERB.new(File.read(ARGV[0]), trim_mode: "-").src; puts "erb ok"' <파일>`)
- `bin/rails test test/controllers/landing_controller_test.rb test/helpers/app/billings_helper_test.rb test/controllers/admin/orders_controller_test.rb test/services/orders`(있는 것만) — 옛 단언은 고치지 말고 예상 실패로 기록한다. 환불 서비스 테스트는 stub 계열만 실행한다.
