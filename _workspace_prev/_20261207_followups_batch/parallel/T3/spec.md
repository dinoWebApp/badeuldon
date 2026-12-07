# T3 spec — §7 79 문의 폼 서버 오류 문구(속성명 탈락·연관 오류 줄) + 반복 청구 폼 같은 처리

## 공통 제약(필수)
- 파이프라인: **Parallel**. **테스트 파일 작성·수정 금지**(신규·기존 모두 — Tester 전담). 임시 테스트 파일도 금지.
- 소유권 화이트리스트의 파일만 수정한다. 그 밖의 파일(특히 `app/controllers/app/tickets_controller.rb`·`app/views/app/tickets/*`·`app/models/ticket.rb`)·문서(PRD·AGENTS·ALIMTALK_TEMPLATES·docs)·라우트는 손대지 않는다.
- git 명령으로 워크트리 파일을 쓰거나 되돌리지 않는다(`git show HEAD:`·`checkout`·`restore`·`stash` 금지 — 원본 확인은 `git diff` 읽기만, 수정은 Edit/Write만).
- 외부 실호출 금지. 검증은 **아래 지정한 기존 테스트 파일만** 실행한다. 전체 테스트·`bin/ci`·`bin/rails test` 무인자 실행 금지.
- `PRD.md` 전문 읽기 금지(이 태스크는 PRD 행 읽기 불필요 — 화면 문구 결함).
- 같은 실패가 2회 연속이면 `BLOCKED`(에러 핵심·시도 2건·파일 경로)를 반환한다.

## 소유권 화이트리스트
- `config/locales/ko.yml`
- `app/models/ticket_message.rb`
- `app/services/tickets/create_service.rb`
- `app/views/app/recurring_invoices/new.html.erb`

## 결함(운영 실측 2026-12-04)
문의 폼에서 제목을 비워 제출하면 오류 목록이 **"올바르지 않은 값입니다 / 내용을 입력해 주세요"**로 나왔다. 원인 3가지(개발 환경 재현 확인):
1. rails-i18n ko 사전의 `errors.format`이 `%{message}`(속성명 생략)이고 `errors.messages.blank`가 "내용을 입력해 주세요"다. `ko.yml`의 `activerecord.errors.models`에 `ticket`·`ticket_message` 블록이 없어 속성 이름이 문구에 들어가지 않는다.
2. 부모(`Ticket`) 검증 때 연관에 `[:ticket_messages, :invalid]` 오류가 쌓여 "올바르지 않은 값입니다" 줄이 항상 끼고, `Tickets::CreateService`가 이를 그대로 돌려준다.
3. 첨부 오류 문구가 `"는 JPG·PNG·WEBP 형식만 첨부할 수 있습니다"`처럼 조사로 시작한다(속성명 생략 포맷이라 앞이 잘린다).
반복 청구 폼(`recurring_invoice`·`recurring_invoice_item`)도 ko.yml 블록이 없어 같은 상태다.

## 변경 지시

### 1. `config/locales/ko.yml`
`activerecord.errors.models` 블록 **끝**(파일 마지막, `invoice_item` 블록 뒤 — 모델 이름은 8칸 들여쓰기)에 아래를 추가한다. 기존 블록은 건드리지 않는다.
```yaml
        # §7 79 — rails-i18n ko의 errors.format이 %{message}(속성명 생략)이고 blank가 "내용을 입력해 주세요"라,
        # 폼에 보이는 모델은 칸 이름이 들어간 문구를 직접 둔다.
        ticket:
          attributes:
            title:
              blank: "제목을 입력해 주세요."
        ticket_message:
          attributes:
            body:
              blank: "문의 내용을 입력해 주세요."
        recurring_invoice:
          attributes:
            day_of_month:
              blank: "발행일을 선택해 주세요."
              inclusion: "발행일은 1~28일 중에서 선택해 주세요."
        recurring_invoice_item:
          attributes:
            name:
              blank: "품목명을 입력해 주세요."
            quantity:
              blank: "수량을 입력해 주세요."
              not_a_number: "수량은 1 이상의 정수로 입력해 주세요."
              not_an_integer: "수량은 1 이상의 정수로 입력해 주세요."
              greater_than_or_equal_to: "수량은 1 이상의 정수로 입력해 주세요."
              less_than_or_equal_to: "수량은 10,000 이하로 입력해 주세요."
            unit_price:
              blank: "단가를 입력해 주세요."
              not_a_number: "단가는 0원 이상의 정수로 입력해 주세요."
              not_an_integer: "단가는 0원 이상의 정수로 입력해 주세요."
              greater_than_or_equal_to: "단가는 0원 이상의 정수로 입력해 주세요."
              less_than_or_equal_to: "단가는 1,000,000,000원 이하로 입력해 주세요."
```
(수량·단가 상한은 기존 `invoice_item` 블록과 같은 값이다.)

### 2. `app/models/ticket_message.rb`
`image_format_and_size`의 두 오류 문구에 주어를 넣는다.
```ruby
      errors.add(:image, "이미지는 JPG·PNG·WEBP 형식만 첨부할 수 있습니다")
```
```ruby
    errors.add(:image, "이미지는 5MB 이하만 첨부할 수 있습니다")
```

### 3. `app/services/tickets/create_service.rb`
`rescue ActiveRecord::RecordInvalid`의 오류 합치기에서 **연관 자체의 오류(`:ticket_messages`)는 빼고** 품목(자식)의 실제 오류만 보이게 한다. 중복 줄도 제거한다.
```ruby
      # §7 79 — 부모 검증 때 연관(ticket_messages)에 쌓이는 :invalid("올바르지 않은 값입니다")은
      # 자식의 실제 오류로 대체되므로 화면 목록에서 뺀다. 포맷이 %{message}(속성명 생략)라 같은
      # 문구가 겹칠 수 있어 uniq한다.
      header_errors = ticket.errors.reject { |error| error.attribute == :ticket_messages }
                              .map(&:full_message)
      Result.new(success: false, ticket:,
                 errors: (header_errors + message.errors.full_messages).uniq)
```
기존 주석("이미지 검증 실패 시 message에, 헤더 검증 실패 시 ticket에 오류가 적재된다 — 합쳐 반환.")은 유지·보강한다.

### 4. `app/views/app/recurring_invoices/new.html.erb`
오류 목록을 같은 규칙으로 조립한다 — 연관(`items`) 자체의 `:invalid` 줄은 빼고 품목별 실제 오류를 함께 보여 준다. 뷰 안에서 `@schedule`만으로 계산한다(쿼리 없음).
```erb
    <%# §7 79 — 연관(items) 자체의 :invalid 줄("올바르지 않은 값입니다")은 품목별 실제 오류로 대체해
        보여 준다(rails-i18n ko의 errors.format이 %{message}라 속성명이 없다). %>
    <% error_messages = (@schedule.errors.reject { |error| error.attribute == :items }.map(&:full_message) +
                         @schedule.items.flat_map(&:errors).map(&:full_message)).uniq %>
    <% if @schedule.errors.any? %>
      <div class="rounded-xl border border-red-200 bg-red-50 p-4 text-sm text-red-600" role="alert">
        <ul class="list-disc space-y-1 pl-5">
          <% error_messages.each do |message| %>
```
(`<% if @schedule.errors.any? %>`와 `<li>` 줄은 그대로 두고, `@schedule.errors.full_messages.each` 줄만 위처럼 바꾼다. ERB 주석 안에 `<% end %>`를 넣지 않는다 — 주석이 중간에 닫히는 결함 전례(§7 28).)

## 검증(이 명령어만)
```bash
bin/rubocop app/models/ticket_message.rb app/services/tickets/create_service.rb
bin/rails runner 'u = User.first; t = u.tickets.build(category: :etc, title: ""); t.ticket_messages.build(sender: :user, body: ""); t.valid?; puts t.errors.full_messages.inspect'
bin/rails test test/models/ticket_test.rb test/models/ticket_message_test.rb test/services/tickets/ test/controllers/app/tickets_controller_test.rb test/controllers/app/recurring_invoices_controller_test.rb test/models/recurring_invoice_test.rb
```
- runner(저장 없이 검증만) 결과는 `["올바르지 않은 값입니다", "제목을 입력해 주세요."]`여야 한다. 첫 줄(연관 자체의 `:invalid`)은 모델 오류 목록에 남는 것이 정상이고, `Tickets::CreateService`가 이 줄을 걸러 화면에는 "제목을 입력해 주세요."만 보인다. 제목 문구가 "내용을 입력해 주세요"이면 ko.yml 블록이 반영되지 않은 것이다.
- 테스트는 전부 통과해야 한다. 기존 테스트가 옛 문구("내용을 입력해 주세요"·"는 JPG")를 단언해서 실패하면 **고치지 말고 "예상 실패(동작 변화)"로 보고**한다. 그 밖의 실패는 구현 문제이므로 고친다.

## 반환
압축 보고(같은 내용을 `_workspace/parallel/T3/03_implementation.md`에 기록):
- 변경 파일 / runner 출력 원문 / 검증 명령별 결과(통과·실패 건수, 예상 실패 여부) / 우려 사항
