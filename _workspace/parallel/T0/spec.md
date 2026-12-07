# T0 spec — 마이그레이션 `message_logs.recurring_invoice_id` (§7 81·Q42 전제, 직렬 선행)

## 공통 제약(필수)
- 파이프라인: **Parallel**. **테스트 파일 작성·수정 금지**(신규·기존 모두 — Tester 전담). 임시 테스트 파일도 금지.
- 소유권 화이트리스트의 파일만 수정한다. 그 밖의 파일·문서(PRD·AGENTS·ALIMTALK_TEMPLATES·docs)·라우트·다른 마이그레이션은 손대지 않는다.
- git 명령으로 워크트리 파일을 쓰거나 되돌리지 않는다(`git show HEAD:`·`checkout`·`restore`·`stash` 금지 — 원본 확인은 `git diff` 읽기만, 수정은 Edit/Write만).
- 외부 실호출 금지: runner·콘솔에서 솔라피·포트원·메일을 호출하지 않는다. 아래 지정 명령어만 실행한다(전체 테스트·`bin/ci`·`bin/rails test` 무인자 실행 금지).
- `PRD.md` 전문 읽기 금지 — 필요하면 505행(Q42)만 부분 읽기.
- 같은 실패가 2회 연속이면 `BLOCKED`(에러 핵심·시도 2건·파일 경로)를 반환한다.

## 소유권 화이트리스트
- `db/migrate/20261207030000_add_recurring_invoice_id_to_message_logs.rb` (신규)
- `db/schema.rb` (마이그레이션 결과물만 — 수동 편집 금지)

## 배경
- NOTI-3·Q42: 직전 발행 청구가 없는 반복 청구 보류(첫 발행 보류)도 회원에게 알림톡을 보내야 한다. 이 발송 이력(P4 — 모든 발신은 기록)은 청구서가 없어 `message_logs`에 **반복 청구 스케줄을 가리키는 nullable 컬럼**이 필요하다. 티켓 알림이 `ticket_id`를 추가한 것과 같은 확장이다.
- `invoice_id` 관례(외래 키 제약 없는 정수 + 인덱스)를 따른다 — 스케줄이 삭제돼도 발송 이력은 남고(P4), 대상이 없어진 이력은 이후 태스크(T2)의 서비스가 처리한다.

## 할 일
1. 아래 내용으로 마이그레이션 파일을 **새로 작성**한다(파일명의 접두는 UTC 기준).

```ruby
# NOTI-3(Q42 — 2026-12-07) — 첫 발행 보류(직전 발행 청구 없음)의 회원 알림톡은 청구서 없이
# 반복 청구 스케줄을 대상으로 발송된다. 그 발송 이력(P4)의 대상을 연결하는 nullable 컬럼.
# invoice_id 관례(외래 키 제약 없는 정수 + 인덱스)를 따른다 — 스케줄이 삭제돼도 발송 이력
# 자체는 남고(P4), 대상이 없어진 이력은 서비스가 SCHEDULE_REMOVED로 처리한다.
class AddRecurringInvoiceIdToMessageLogs < ActiveRecord::Migration[8.1]
  def change
    add_reference :message_logs, :recurring_invoice, index: true, foreign_key: false
  end
end
```

2. 개발 DB 마이그레이션 + 테스트 DB 스키마 반영(병렬 fan-out 전에 미리 끝내 둔다 — 다른 태스크의 테스트 실행 중 스키마가 바뀌지 않게).

```bash
bin/rails db:migrate
bin/rails db:test:prepare
```

## 검증(이 명령어만)
```bash
git diff --stat db/schema.rb
git diff db/schema.rb
bin/rubocop db/migrate/20261207030000_add_recurring_invoice_id_to_message_logs.rb
bin/rails runner 'puts MessageLog.column_names.include?("recurring_invoice_id")'
```
- `db/schema.rb` diff에는 **버전 줄(`version: 2026_12_07_030000`)·`t.integer "recurring_invoice_id"`·`t.index ["recurring_invoice_id"]` 3가지만** 나와야 한다(순서는 Rails가 정하는 대로). 다른 변경이 보이면 보고한다.
- runner 결과는 `true`.

## 반환
아래를 압축 보고하고 같은 내용을 `_workspace/parallel/T0/03_implementation.md`에 기록한다.
- 생성·변경 파일 경로 / 스키마 diff 요약(3줄 해당 여부) / 검증 명령별 결과(통과·실패 건수, 실패 시 핵심 스택 30줄 이내) / 우려 사항
