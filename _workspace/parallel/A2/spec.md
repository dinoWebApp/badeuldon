# A2 — 발송 엔진(§7 50) + 알림톡 코드분(§7 39·26 표기) · developer-lite 지시서 · W1

## Pipeline: **Parallel**(병렬 배치) · 테스트 파일 작성·수정 **금지**
소유권 화이트리스트(이 목록만 수정): `app/services/reminders/dispatch_service.rb`, `app/services/reminders/send_service.rb`,
`app/controllers/concerns/reminders_context.rb`, `app/controllers/app/invoices_controller.rb`,
`app/views/app/invoices/show.html.erb` — **309~347행의 안내 버튼 행 구간만** (451행 부근 품목 표는 뒤 태스크가 수정하므로 건드리지 않는다)

## 공통 제약
- 화이트리스트 밖 파일이 필요하면 멈추고 보고한다(BLOCKED). git 명령으로 워크트리 파일을 쓰거나 되돌리지 않는다(읽기는 `git diff`만, 수정은 Edit/Write만).
- 문서·`.zcode/progress.json`·`config/credentials.yml.enc` 수정 금지. PRD는 아래 행만 읽는다.
- 자기 파일·경로 범위만 검증(전체 `bin/rails test` 금지). 로그는 건수와 실패 스택 30~50줄만. 솔라피 실호출 금지(stub 테스트만 실행, 임시 테스트 금지).
- 기존 테스트가 기대와 다르게 실패하면 고치지 말고 `03_implementation.md`의 "예상 실패"에 적는다. 같은 오류 2회 연속 실패 시 `BLOCKED`.
- 완료 보고: `_workspace/parallel/A2/03_implementation.md`(불릿 위주 40줄 이내).
- **선행(T0) 산출물을 쓴다**(이미 반영돼 있다): `MessageLog.template_label(key)`(app/models/message_log.rb), `Reminders::SendSchedule.hour_label(time)`(app/services/reminders/send_schedule.rb).

## 작업
### 1. §7 50 — 마지막 단계는 1회, 발송 시 종결, 이후 수동 버튼 제외 (Q46·REM-8·REM-12·REM-13)
`app/services/reminders/dispatch_service.rb`:
- 공개 메서드 추가:
```ruby
# §7 50(Q46) — 트랙의 마지막 단계가 이미 발송됐는가. 기본 트랙은 final_d14, 약속 트랙은 최신 약속 이후의
# promise_overdue(§7 58 — 이전 약속에서 보낸 이력은 새 약속에 대해 "보냄"이 아니다).
def last_step_sent?(invoice, promise = latest_promise(invoice))
  if promise&.promised_on
    step_sent?(invoice, "promise_overdue", since: promise.created_at)
  else
    step_sent?(invoice, "final_d14")
  end
end
```
- `manual_step_key`: 첫 줄 `promise = latest_promise(invoice)` 바로 뒤에 `return nil if last_step_sent?(invoice, promise)`. 주석 보강(마지막 단계를 보낸 청구는 수동으로 보낼 단계가 없다).
- `dispatch(invoice, phone_counts)`: `promise = latest_promise(invoice)` 뒤에 종결 정합 —
```ruby
# §7 50(Q46) — 마지막 단계를 이미 보낸 미종결 청구는 종결로 맞춘다(수동 발송 등 훅 밖에서 보낸 과거 이력).
return invoice.finish_sequence! if !invoice.sequence_finished? && last_step_sent?(invoice, promise)
```
  그 청구는 더 처리하지 않는다. 헤더 주석의 기본·약속 트랙 설명에 "수동 발송도 종결"을 반영.

`app/services/reminders/send_service.rb#after_send_hook`:
```ruby
# 발송 성공 후속 — 채무자 향 발송. 시퀀스 종결(REM-12·13)은 발송 경로(자동·수동)와 무관하게 마지막 단계의
# 발송 성공 시점에 확정한다(§7 50 — Q46). 약속 도과 U1 통보(NOTI-1)는 자동 발송에서만 보낸다
# (수동 발송은 회원이 직접 누른 경우라 알림이 중복된다).
def after_send_hook
  return unless debtor?

  case @template_key
  when "final_d14"
    @invoice.finish_sequence!
  when "promise_overdue"
    @invoice.finish_sequence!
    return unless @origin == "auto"

    Reminders::NotifyUserService.new(invoice: @invoice,
                                     template_key: "noti_promise_unkept",
                                     wait: follow_up_wait).call
  end
end
```
(`call`에서 `after_send_hook if result == :sent`은 그대로.)

`app/controllers/concerns/reminders_context.rb#set_reminder_context`에 한 줄:
```ruby
@last_step_sent = Reminders::DispatchService.new.last_step_sent?(@invoice)  # §7 50(Q46) — 직접 발송 버튼 숨김 판정
```
`app/controllers/app/invoices_controller.rb#remind`: `return redirect_no_template if manual_template_key.nil?`를 분기로:
```ruby
if manual_template_key.nil?
  return redirect_last_step_sent if Reminders::DispatchService.new.last_step_sent?(@invoice)
  return redirect_no_template
end
```
private에:
```ruby
# §7 50(Q46) — 마지막 단계를 이미 보낸 청구(버튼은 숨겨져 있지만 직접 요청 가능).
def redirect_last_step_sent
  redirect_to app_invoice_path(@invoice), status: :see_other,
              notice: "마지막 단계 안내까지 이미 보냈습니다. 이 청구서는 보낼 정기 단계가 더 없습니다."
end
```
`app/views/app/invoices/show.html.erb` 315행 부근 `if @manual_cap_reached … else` 사이에 분기 추가:
```erb
<% elsif @last_step_sent %>
  <%# §7 50(Q46) — 마지막 단계를 이미 보냈다: 보낼 정기 단계가 없어 직접 발송 버튼을 숨긴다. %>
  <p class="text-xs text-stone-400">
    마지막 단계 안내까지 보냈습니다 — 보낼 정기 단계가 더 없습니다.
  </p>
```

### 2. §7 39 — 사전 통보에 발송 시각·안내 종류 (Q49·NOTI-1·REM-11)
`send_service.rb#build_variables`의 `if @template_key == "noti_prenotice"` 블록에 2줄 추가와 private 메서드:
```ruby
variables["발송시각"] = prenotice_send_time_label   # §7 39(Q49) — v2 템플릿 변수(기존 승인본에는 없어 무시됨)
variables["안내종류"] = prenotice_step_label
```
```ruby
# 사전통보 대상 단계(PrenoticeService#notify_prenotice_targets와 같은 판정 — steps_due_today의 첫 단계).
def prenotice_step_key
  @prenotice_step_key ||= Reminders::DispatchService.new.steps_due_today(@invoice).first
end

def prenotice_step_label
  key = prenotice_step_key
  key ? MessageLog.template_label(key) : ""
end

# 실제 발송 예정 시각 — 대시보드 「오늘 발송 예정」 카드와 같은 산정(Reminders::SendSchedule 단일 출처).
def prenotice_send_time_label
  key = prenotice_step_key
  return "" unless key

  Reminders::SendSchedule.hour_label(
    Reminders::SendSchedule.send_at_for(user: @invoice.user, invoice: @invoice, template_key: key)
  )
end
```

### 3. §7 26 — 약속 알림은 실제 날짜 (Q48·PROMISE-4)
`send_service.rb#promise_label`: "이번 주 내" 치환을 없애고 항상 `format_date(promise.promised_on)`. 주석 갱신(종전 치환 폐기 — Q48).

## Rule ID·PRD 범위(이 행만 읽기)
REM-8(169행)·REM-11(172행)·REM-12·13(173~174행)·NOTI-1(233행)·PROMISE-4(185행)·결정 기록 Q46·Q48·Q49(508~512행).

## 검증(자기 파일 범위만)
- `bin/rubocop app/services/reminders/dispatch_service.rb app/services/reminders/send_service.rb app/controllers/concerns/reminders_context.rb app/controllers/app/invoices_controller.rb` 0건, `bin/rails zeitwerk:check`
- ERB 구문: `ruby -e 'require "erb"; ERB.new(File.read("app/views/app/invoices/show.html.erb"), trim_mode: "-").src; puts "erb ok"'`
- `bin/rails test test/services/reminders/dispatch_service_test.rb test/services/reminders/send_service_test.rb test/services/reminders/prenotice_service_test.rb test/controllers/app/invoices_reminders_test.rb test/system/app_invoice_reminders_test.rb` — 동작이 바뀐 단언(수동 최종 안내 재발송·"이번 주 내" 치환·수동 origin 비종결 등)은 고치지 말고 예상 실패로 기록한다.
