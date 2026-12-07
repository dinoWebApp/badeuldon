# T7 spec — §7 85 웹훅이 먼저 확정한 결제의 콜백이 "이미 처리된 결제입니다"를 오류로 보여 준다 (PLAN-5)

## 공통 제약(필수)
- **테스트 파일 작성·수정 금지**(신규·기존 모두 — Tester 전담). 임시 테스트 파일도 금지.
- 소유권 화이트리스트의 파일만 수정한다: `app/controllers/app/orders_controller.rb` **한 파일**. 그 밖의 파일(특히 `app/services/orders/purchase_service.rb`·`app/controllers/webhooks/portone_controller.rb`·뷰·문서·라우트)는 손대지 않는다.
- git 명령으로 워크트리 파일을 쓰거나 되돌리지 않는다(`git show HEAD:`·`checkout`·`restore`·`stash` 금지 — 원본 확인은 `git diff` 읽기만, 수정은 Edit만).
- **외부 실호출 금지**: runner·콘솔에서 포트원·솔라피를 호출하지 않는다(이 Mac의 test 환경은 운영 credentials를 읽는다). 검증은 **아래 지정한 기존 테스트 파일만** 실행한다. 전체 테스트·`bin/ci` 금지.
- `PRD.md` 전문 읽기 금지 — PLAN-5(214행 부근)만 부분 읽기.
- 같은 실패가 2회 연속이면 `BLOCKED`(에러 핵심·시도 2건·파일 경로)를 반환한다.

## 배경(운영 실측 — 2026-12-07 13:10, 운영 `c1b4cac`)
- 포트원은 결제 즉시 웹훅(`POST /webhooks/portone`, `Transaction.Paid`)을 보낸다. 웹훅 컨트롤러가 `pending` 주문을 재조회·검증해 `paid`로 확정(상품 발급)한다.
- 브라우저는 결제 창이 닫히며 `GET /app/orders/callback?paymentId=…`로 돌아온다. 실측: 웹훅 13:10:56.22 확정 → 콜백 13:10:56.59. 콜백의 `Orders::PurchaseService#call`은 `raise PurchaseError, "이미 처리된 결제입니다" unless @order.pending?`라 예외가 되고, 컨트롤러의 `rescue`가 `failed: true` + `alert`로 리다이렉트한다 → **결제는 됐는데 화면에는 빨간 "이미 처리된 결제입니다"**.
- 2026-12-02에 라이브 스토어에 웹훅이 등록된 뒤 첫 실결제에서 드러났다. 웹훅이 콜백보다 먼저 오는 것이 보통이라 **모든 실결제(수금 패스·내용증명·세금계산서 — 같은 콜백)에서 나타난다.**
- 원칙: `paid`는 검증(금액·채널·통화)을 거친 확정 상태다. 이미 `paid`인 주문의 콜백은 실패가 아니라 **멱등한 성공**으로 합류해야 한다.

## 변경 지시 — `App::OrdersController#callback`
아래 형태로 두 지점(입구·rescue)에 가드를 넣고 private 메서드를 하나 추가한다. 나머지 분기(취소·실패·정상)는 그대로 둔다.

```ruby
  def callback
    # §7 85 — 포트원은 결제 즉시 웹훅을 보내므로 웹훅이 이 콜백보다 먼저 주문을 확정하는 일이 흔하다
    # (2026-12-07 실측 — 웹훅 13:10:56.22 확정, 콜백 13:10:56.59). 이미 결제 완료(paid)인 주문의 콜백은
    # 응답 코드와 무관하게 정상 완료 안내로 합류한다(멱등 — paid는 검증을 거친 확정 상태다).
    return redirect_paid_order if current_user_order.paid?

    if payment_cancelled?
      …(기존 그대로)…
    elsif payment_failed?
      …(기존 그대로)…
    else
      …(기존 그대로)…
    end
  rescue Orders::PurchaseService::PurchaseError => e
    # 입구 검사 뒤에 웹훅이 확정한 경합 — 같은 완료 안내로 합류한다.
    return redirect_paid_order if current_user_order.paid?

    redirect_to post_payment_redirect_path(order: current_user_order, failed: true),
                status: :see_other, alert: e.message
  end
```

private 메서드(`current_user_order` 위 또는 아래):
```ruby
  # §7 85 — 이미 결제 완료된 주문의 콜백 착지(품목별 완료 안내·착지 화면은 정상 경로와 같다).
  def redirect_paid_order
    order = current_user_order
    redirect_to post_payment_redirect_path(order: order), status: :see_other, notice: payment_notice(order)
  end
```

- `current_user_order`는 메모이즈되지 않았다(`Current.user.orders.find_by!(pg_order_id: params[:paymentId])`) — 호출 시점의 DB 상태를 읽으므로 `reload`는 필요 없다. 타인 주문은 기존대로 404(`find_by!`)를 유지한다.
- `rescue` 절 안에서 `current_user_order`가 `RecordNotFound`를 던지면 기존과 같이 404로 나간다(바꾸지 않는다).
- 실패 확정(`mark_verification_failed!`·`record_failure!`)·취소·환불(`cancelled`) 주문은 `paid?`가 아니므로 기존 분기 그대로다.
- `Orders::PurchaseService`는 수정하지 않는다(직접 호출자에 대한 비-pending 가드는 그대로 둔다 — 콜백 경로가 입구에서 합류시킨다).

## 검증(이 명령어만)
```bash
bin/rubocop app/controllers/app/orders_controller.rb
bin/rails test test/controllers/app/orders_controller_test.rb test/controllers/app/tax_invoice_callback_test.rb test/controllers/app/legal_documents_controller_test.rb
```
- 기존 테스트는 이 결함을 다루지 않아 수정 전후 모두 통과해야 한다(실패·취소·정상 분기 회귀 없음). 결함 자체의 회귀 테스트는 Tester가 작성한다 — 이 단계에서 새 테스트를 만들지 않는다.

## 반환
압축 보고(같은 내용을 `_workspace/parallel/T7/03_implementation.md`에 기록):
- 변경 요지(줄 단위) / 검증 명령별 결과(통과·실패 건수, 실패 스택 30줄 이내) / 우려 사항
