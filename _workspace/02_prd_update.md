# 02_prd_update — 결정 필요 17건 일괄 배치(2026-12-07) · PRD v0.55 → v0.56

- 승인(2026-12-07 AskUserQuestion): A·B·C·D 전체 / §7 26 금·토·일 접수 → 다음 주 금요일 / 재검수 1군 8종 / §7 86 포함.
- 기준 `bin/ci`: 2,145 runs / 13,988 assertions / 0 failures(코드 변경 전, 1분 25초 — `tmp/next17/ci_baseline.log`).

## PRD.md(v0.56) — 치환 15건(`tmp/next17/prd_update.rb`, 각 1회 매칭 단언)
- 버전 행 v0.56.
- 결정 기록 신설: **Q45**(새 약속이 입금 완료 회신 대체·마감 대기 최신 응답 기준) / **Q46**(마지막 단계는 자동·수동 합쳐 1회·발송 시 종결·수동 버튼 제외·스캔 정합) / **Q47**(과다입금 마감은 감사 안내 없음) / **Q48**("이번 주" 약속 산정 — 금·토·일 접수는 다음 주 금요일·실제 날짜 표기) / **Q49**(알림톡 개정은 새 이름 신규 등록 뒤 코드 값 교체·1차 8종).
- 규칙 보강: REM-8(169행)·REM-12(173행)·PROMISE-1(179행)·PROMISE-4(185행)·PROMISE-7(188행)·PAY-4(195행)·PLAN-5(214행)·ADMIN-11(286행)·NOTI-1(233행)·SEC-4(263행)·LP-1(345행)·LP-11(358행)·DESIGN-6(389행).

## ALIMTALK_TEMPLATES.md — 치환 13건(`tmp/next17/templates_update.rb`)
- **B-10 신설**: 재검수 v2 초안 8종(`paid_thanks`·`partial_paid`·`noti_deposit_reply`·`noti_prenotice`·`noti_due_soon`·`noti_recurring_issued`·`issue_notice`·`invoice_notice`) + 절차(신규 등록 → 승인 확인 → credentials 코드 값 교체)·범위(2군 4종은 제외).
- 키 매핑 표: 8종에 "v2 신규 등록 대기", `noti_promise`에 "약속일은 실제 날짜로 발송(Q48)".
- 정정: 12번 주석("이번 주 내" 치환 폐기)·13번 주석(함께 마감 3줄 v2에서 삭제)·14번 본문(승인본과 같이 "취소되고," 뒤 빈 줄).

## AGENTS.md — 치환 4건(89줄 유지)
REM/NOTI(Q46·Q49)·PROMISE/PAY(Q45·Q47·Q48)·PLAN(§7 86 차단·§7 80 강등 시점)·ADMIN/SEC/SURF(SEC-4 CSV) 하이라이트. "최신 반영" 줄은 Phase 9에서 커밋 해시와 함께 갱신.

## 솔라피 상태(2026-12-07 15:33 API 직접 조회)
`noti_due_soon_group` **INSPECTING**(그 외 24종 APPROVED) — `config/credentials.yml.enc`는 계속 커밋·배포 금지. v2 8종은 사용자가 신규 등록해야 하며, 승인 확인은 같은 조회(`templateId` = credentials 코드 값, `GET /kakao/v2/templates`)로 한다.
