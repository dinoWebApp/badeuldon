# T4 — 청구서 폼·티켓·주문 콜백·내용증명 안내 (절약 Developer 지시서)

배치: 런칭 테스트 결함 일괄 수정(병렬·절약). 계획 `_workspace/01_plan.md`. 관련 Rule: INV-1(품목)·ADMIN-8(티켓)·PLAN-4/5(결제 안내)·LEGAL-1.
목적: 청구서 작성 폼의 비동기 결함 2건, 티켓 오류 안내 3건(추가 질문 400 포함), 결제 취소·대기 주문 재사용 안내, 내용증명 기준 문구를 고친다.

## 소유권 화이트리스트(이것만 수정)
`app/javascript/controllers/invoice_form_controller.js`, `app/views/app/invoices/_form.html.erb`, `app/views/app/invoices/_item_fields.html.erb`, `app/views/app/items/*`, `app/controllers/app/tickets_controller.rb`, `app/views/app/tickets/*`, `app/controllers/app/orders_controller.rb`, `app/views/app/orders/*`, `app/controllers/app/legal_documents_controller.rb`, `app/views/app/legal_documents/*`, 관련 테스트(`test/controllers/app/invoices_controller_test.rb` 중 폼 관련만 신규 파일로, `test/controllers/app/tickets_controller_test.rb`, `test/controllers/app/orders_controller_test.rb`, `test/controllers/app/legal_documents_controller_test.rb`, `test/integration/javascript_importmap_test.rb`는 수정 금지).
**건드리면 안 되는 것**: `app/views/app/invoices/show.html.erb`·그 밖의 invoices 뷰와 `app/controllers/app/invoices_controller.rb`(T2), `app/services/reminders/*`(T1), 문서 3종, routes/db.

## 현황(읽고 시작할 파일)
- `_form.html.erb` 164행: 요약 `<dl>`에만 `data-action="input->invoice-form#recalculate change->invoice-form#recalculate"`가 붙어 있다 — 입력란의 input 이벤트가 요약 영역까지 버블링하지 않아 0원 그대로. 74행 `<template data-invoice-form-target="rowTemplate">`.
- `_item_fields.html.erb` 7~8행: 품목 라이브러리 select에 `data-action="invoice-form#prefillFromLibrary"` — JS가 `row.querySelector('[data-role="description"]')`을 찾는데 표식이 없어 `TypeError: Cannot set properties of null`.
- `tickets_controller.rb`: `rate_limit to: 5, within: 1.hour, by: -> { Current.user.id }, only: :create`; `create`는 422로 `render :new`인데 `new.html.erb`에 오류 표시가 없음; `follow_up` 73행 `params.expect(ticket: [ :body ])` — 뷰 폼이 `form_with url:, method: :post`(모델 없음)라 최상위 `body`로 전송돼 **400**.
- `orders_controller#callback`: 실패 시 `alert: params[:message].presence || "결제가 승인되지 않았습니다…"`, `post_payment_redirect_path(…, failed: true)`로 넘어간 페이지들이 "결제가 승인되지 않았습니다. 다시 시도해 주세요."를 고정 표시. `legal_documents#create`은 대기 주문을 재사용할 때도 "주문이 생성되었습니다. 결제를 진행해 주세요."
- 내용증명 문구 "만기일이 30일 이상 지난 미수금"(`legal_documents/new.html.erb` 25·40행, `index.html.erb` 23행, `content_proof_pdf_service.rb` 41행) — 실제로는 만기 **31일째부터**(D+30 초과) 대상.

## 변경 항목
1. **§7 7** — 요약 실시간 갱신: 폼 최상위 `<form>`(또는 `rows` 컨테이너)에 recalculate 액션을 붙이거나 컨트롤러 `connect()`에서 입력란에 리스너를 달해 수량·단가·세금·원천징수 입력 즉시 반영. 템플릿으로 추가한 행도 반영.
2. **§7 8** — 품목 설명 입력란에 `data-role="description"` 표식(필요하면 단가·수량도 `data-role`)을 넣어 라이브러리 선택이 동작하게. 콘솔 오류 없음.
3. **§7 54 (결함)** — `follow_up`: 폼에 `scope: :ticket`를 넣어 `ticket[body]`로 전송되게 하거나 컨트롤러를 `params.expect(:body)`로 바꾼다(둘 중 하나, 뷰·컨트롤러 일치). 추가 질문이 정상 등록되는 컨트롤러 테스트 추가.
4. **§7 17·18** — `tickets/new.html.erb`에 오류 문구 영역(`@ticket.errors`), 429일 때 안내("1시간에 5건까지 문의를 올릴 수 있습니다. 잠시 뒤 다시 시도해 주세요.") — 컨트롤러의 429 응답이 폼과 안내를 함께 렌더하도록 `with:` 옵션 조정. 실패한 제출(422)은 rate_limit 횟수에서 제외되도록 `rate_limit … only: :create`를 **검증 통과 시에만 카운트**하게 바꿀 수 있으면 바꾼다(Rails 8.1 `rate_limit`에 그런 옵션이 없으면 `create`를 "생성 시도"가 아니라 생성 성공 후 수동 카운트로 분리하지 말고 — 옵션이 없으면 그냥 유지하고 산출물에 적는다).
5. **§7 74** — 사용자가 결제 창을 닫은 경우(`code=FAILURE_TYPE_PG`·message "사용자가 결제를 취소하였습니다")와 실제 승인 실패를 구분: `callback`에서 취소면 `redirect_to …, cancelled: true`로 보내고, `post_payment_redirect_path`에 `cancelled:` 키워드를 추가, 돌아가는 페이지들(수금 패스·내용증명·세금계산서 주문 상세)이 취소면 "결제를 취소했습니다. 원할 때 다시 진행할 수 있습니다."를 보이게. `legal_documents#create`의 대기 주문 재사용 안내는 "진행 중인 주문이 있어 이어서 진행합니다."로.
6. **§7 66** — 내용증명 기준 문구를 동작과 맞춘다: "만기일로부터 30일이 지난(31일째부터) 미수금 청구"처럼 31일째부터임이 드러나게 통일(화면 3곳·서비스 오류 메시지). 기준 자체(`legal_target?`)는 바꾸지 않는다.

## 테스트(실행: 해당 파일만)
- follow_up 정상 등록 302 + 본문 저장; 티켓 422에 오류 문구 포함, 429에 안내 문구 포함; orders callback 취소 분기(alert/redirect 매개변수)와 실패 분기; legal_documents 재사용 안내; 내용증명 문구 단언 갱신. 폼 JS는 시스템 테스트 없이 단위 검증이 어려우면 컨트롤러 테스트로 마크업(표식 존재)만 확인하고 산출물에 적는다.

## 검증·산출물
- `bin/rubocop`(변경 파일) 0 에러, `bin/rails test <소유 테스트 파일들>`.
- `_workspace/parallel/T4/03_implementation.md`: 변경 파일·항목별 요약·테스트 결과·확인 필요 사항.

## 공통 제약
- git 명령으로 워크트리 파일을 쓰거나 되돌리지 않는다(`git show HEAD:`·`git checkout`·`git restore`·`git stash` 금지). 수정은 Edit/Write 도구만.
- 화이트리스트 밖 수정 금지. 전체 테스트·서버 부트 금지. 외부 API 실호출 금지(포트원 stub — `with_portone_client`). 픽스처 수정 금지·고정 미래 날짜 금지.
- 들여쓰기 2칸·RuboCop 0 에러·JS import는 importmap 이름만. 커밋·푸시 금지.
