# 05_review — 결정 필요 17건 일괄 배치(2026-12-07) · Phase 5 리뷰 기록

기준 커밋 `1dba8c5` · 리뷰 프로필 reviewer-lite(읽기 전용 정적 리뷰) · 3그룹(RA·RB·RC)

| 그룹 | 범위 | 판정 | 지적 | 처리 |
|:--|:--|:--|:--|:--|
| RA | T0 + A1(§7 62·10·26) + A2(§7 50·39·26) | APPROVED | WARNING 2 | W1 수정 반영 · W2 미수정(기록) |
| RB | B(§7 16 SEC-4) + D1(§7 2·5 LP-11) | APPROVED | WARNING 3 | W1·W3 수정 반영 · W2 미대응(판정 기록) |
| RC | D2(§7 80·1·86) + D3(§7 32·35) | CHANGES_REQUESTED | BLOCKER 1 · WARNING 1 | BLOCKER 수정 완료 · WARNING → TC BUG로 이어져 수정(완료) |

## RA — T0 + A1 + A2 (APPROVED)
- **Q45**(§7 62): `release_hold_from_paid_report`가 회신 접수 트랜잭션 산물인 보류만 창(−1초~+5초)으로 해제, U1 REM-7 보류 보존. `Promise.latest_per_invoice.paid_report`로 「마감 대기」 최신 응답 정합.
- **Q46**(§7 50): `last_step_sent?`(기본 final_d14·약속 트랙은 최신 약속 이후 promise_overdue)·`manual_step_key` nil·스캔 종결 정합(`finish_sequence!` 멱등)·훅은 origin 무관 종결·`noti_promise_unkept`는 auto 전용·FINISHED 가드가 수동 재발송도 차단.
- **Q47**(§7 10): 과다입금 분기 `@notify_thanks && over_amount.zero?`, paid_thanks 발신 경로는 record_service 한 곳.
- **Q48**(§7 26): `this_week_target_date`(월~목 +4·금토일 +11) 단일 출처, 뷰어 라벨·기준일 안내, "이번 주 내" 치환 폐기.
- **Q49**(§7 39): 사전통보 변수 2종 추가, 기존 승인본에 무해.
- **T0**: 라벨 상수 위임 뒤에도 기존 참조(테스트 포함)가 같은 객체를 가리켜 출력 불변.

### RA-W1 (WARNING → **수정 반영**)
- 위치: `app/services/promises/register_service.rb` `release_hold_from_paid_report`.
- 문제: 직전 최신 응답 하나에만 보류 시각 창을 대조했는데, paid_report 접수는 이미 보류 중이면 보류 시각을 다시 새기지 않는다. "이미 입금했어요"를 두 번(모바일 더블탭) 보낸 뒤 날짜 약속을 하면 창이 어긋나 보류가 남는다 — §7 62와 같은 현상.
- 조치: 회신 이력 전체(`paid_report` 중 `created_at`이 보류 시각 −5초 ~ +1초 안)로 판정 확대. rubocop 0 위반 · 기존 테스트 60 runs 0F. 주석도 보류 시각 기준으로 정정. TA 테스트 항목(3·3-1)에 반영.

### RA-W2 (WARNING → 미수정·기록)
- 위치: `app/services/reminders/send_service.rb` `prenotice_step_key`(`steps_due_today(@invoice).first`).
- 내용: 사전통보 송신 판정(`today_send?` — any)과 변수 조립(`.first`)의 단계가 다를 수 있다. 두 단계가 같은 날 due이고 첫 단계만 다른 날로 이월되는 경우에만 생기는데, 기본·약속 트랙 단계는 서로 다른 날짜라 실질적으로 닿지 않는다. 지시서 명세와 구현이 일치하므로 그대로 두고 관찰로 기록.

## RB — B + D1 (APPROVED)
- **SEC-4**(§7 16): 3종 CSV·프로필 화면 진입·UTF-8 BOM·`\r\n`. 발송 이력에 수신 전화번호·변수·접수 번호·원문 오류 미포함(failed 사유는 `error_code` 코드값만). 랜딩 "예정" 배지 제거 확인.
- **LP-11**(§7 2·5): 도구 3종 비로그인 유지, 계산기 실수령액 = 청구 총액 − 원천징수 + 순액 보조 표기, 계산값 기대 일치(포함 909,091/90,909/1,000,000/30,000/970,000/879,091 · 미포함 1,000,000/100,000/1,100,000/33,000/1,067,000/967,000), 서비스와 화면 JS 산식 동일, 토큰 8종 전부 치환, 빈 입력 문장 자연스러움.
- **소유권 격리**: invoices `where(user_id:)`·payments `joins(:invoice).where(invoices: { user_id: })`·message_logs `where(user_id:)`. 인증·프로필 가드는 `App::BaseController` 상속. 경로 헬퍼 재발 없음(`app_export_path` 3건).

### RB-W1 (WARNING → **수정 반영**) — 합계 N+1
- `app/services/exports/csv_service.rb` `invoice.payments.sum(:amount)`는 `includes(:payments)`와 무관하게 청구마다 SUM SQL. 블록형 `sum(&:amount)`로 변경 위임.

### RB-W2 (WARNING → **미대응 판정**) — CSV 수식 주입
- 거래처명·비고가 `=`·`+`·`-`·`@`로 시작할 때 수식으로 해석될 수 있다. 내보내기 열은 회원 본인이 입력한 값(SEC-2)만 담고 채무자 입력값은 없어 제3자 경로가 없다. 선행 `'` 방어는 엑셀 외 도구에서 글자가 그대로 보여 데이터 충실도가 떨어지므로 적용하지 않는다. Tester가 현재 동작(가공 없이 그대로 출력)을 기록.

### RB-W3 (WARNING → **수정 반영**) — 행 순서
- `find_each`는 커서(기본 키 오름차순)로 배치를 읽어 `order(id: :desc)`가 무시된다(오래된 순 출력). 메모리 SQLite 7행 실험으로 확인 — `order(id: :desc).find_each` → `[1..7]`, `find_each(order: :desc)` → `[7..1]`. 세 빌더를 `.find_each(order: :desc)`로 변경 위임(TB가 최신순 단언).

## RC — D2 + D3 (CHANGES_REQUESTED)
- **PLAN-5**(§7 80): 해지 플래시·헬퍼 `:cancelled`·상세 하단 문구가 모두 "다음 날 오전"으로 일치, 시각을 박지 않아 06:05 잡 설계에 유연.
- **ADMIN-11**(§7 86): 확인창 첫 문장이 PRD 원문과 일치("잔여 N건" = `remaining_uses`), `disabled: @refund_blocked` 정합, 서버 차단(`verify_pass_unused!` → 422·`order_refund_blocked` 감사) 유지, `pass_in_use?`는 차단 조건과 동치인 순수 조회.
- **LP-1**(§7 1): `section#how-it-works` 실존, `scroll-mt-20`(80px) > 스티키 헤더 56px, `min-h-11`·focus 링.
- **DESIGN-6**(§7 32·35): 표/카드 분기가 청구 목록(md)·품목(sm)·리포트(md)에서 대칭이라 비어 보이는 폭 구간 없음, 카드에 거래처명·번호·금액·상태 배지·만기일·연체일 포함, 뷰 쿼리 없음.

### RC-B1 (BLOCKER → **수정 완료**) — 품목 표 시작 태그 중복
- `app/views/app/invoices/show.html.erb:456-457` `<table …>` 시작 태그 2행 연속(닫는 태그 1개). RA도 범위 외 안내로 짚었고 오케스트레이터가 직접 확인(변경 ERB 13종 인접 중복 줄 스캔에서 이 한 곳만 검출). ERB는 오류 없이 렌더돼 기존 테스트가 잡지 못한다 → 한 줄 삭제 위임 + TC에 "품목 섹션 `table` 1개" 회귀 단언 추가.

### RC-W1 (WARNING → TC BUG로 이어져 **수정 완료**) — Escape 키의 포커스 의존
- 리뷰 시 판단: `keydown.escape->sidebar#close`가 컨테이너에 걸려 있고 `open()`이 포커스를 옮기지 않아, 포커스가 body에 있으면 Escape가 닫지 않는다. 닫기 버튼(44px·`lg:hidden`·`aria-label`)은 충족하므로 그대로 두기로 했다.
- 뒤에 TC의 실행 테스트가 포커스가 안에 있어도 닫히지 않음을 보였고(아래 TC BUG-1 — 키 필터 이름 오기), `keydown.esc@document->sidebar#close`로 수정해 포커스 위치와 무관하게 닫힌다(합성 keydown으로 문서 단위·드로어 안 포커스 모두 검증).

### RC 정보
- `test/controllers/landing_controller_test.rb:413`("예정" 배지) 실패는 다른 태스크(B의 랜딩 카드) 범위 — TB 갱신 대상.

## 오케스트레이터 발견(리뷰 전)
- A1 보류 해제 시각 범위 오류(`Time.current` 기준 비교) — 재위임으로 정정(3-P 중).
- B 경로 헬퍼 오기(`export_path` → `app_export_path`) — 지시서 오기가 원인, 재위임으로 정정(3-P 중).

## 리뷰 뒤 Tester가 찾은 결함(7-P)
- **TB BUG-1(CRITICAL)** `app/controllers/app/exports_controller.rb:9` — `rescue Exports::CsvService::UnknownKind`가 존재하지 않는 상수(`UnknownKind`는 `Exports` 모듈 바로 아래)를 가리켜 KINDS 밖 kind 요청이 404 대신 500. 지시서 코드 조각의 오기가 원인이고, 오케스트레이터 runner 점검(정상 3종만)과 리뷰 RB(정적)가 모두 놓쳤으며 TB의 404 테스트가 잡았다 → `rescue Exports::UnknownKind`로 수정. 교훈: 지시서의 코드 조각은 넣기 전에 실행해 확인하고, 오케스트레이터 검증에 예외 경로를 포함한다.
- TB 지적(앱 결함 아님): `MessageLog.skip_reason_label` 미지 사유 폴백("발송하지 않았습니다")과 주석("안내" 어휘 유지) 불일치 → 주석 정정.
- **TC BUG-1(코드 결함)** `app/views/layouts/app.html.erb:11` — `data-action="keydown.escape->sidebar#close"`가 동작하지 않아 Escape 키로 드로어가 닫히지 않는다. 원인은 지시서 표기 오기: Stimulus 3.2.4의 키 필터 이름은 `esc`(`escape`는 없음 — 내장 번들 `stimulus.js` 257~272·2086행에서 확인)이고 모르는 필터는 오류를 내고 핸들러를 건너뛴다. RC-W1(포커스 의존)은 "그대로 둔다"고 봤지만 실행 테스트가 포커스가 안에 있어도 닫히지 않음을 보였다 → `keydown.esc@document->sidebar#close`로 수정(포커스 위치와 무관하게 닫힘 — RC-W1도 함께 해소). 교훈: JS 프레임워크의 표기(키 필터·속성 이름)는 쓰기 전에 번들 소스나 공식 문서에서 확인한다.
