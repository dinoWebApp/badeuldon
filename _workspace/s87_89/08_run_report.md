# §7 87·88·89 수정 실행 보고 — Standard·lite (2026-12-08)

## 결과
- 구현 완료 · **커밋·배포 완료(2026-12-08 11:11)** · PRD 변경 없음(규칙 수정이 아니라 표시 수정).
- 커밋 `f0ba08a`(코드·하네스 자산)·`15b97ff`·`6b7da00`(문서) → 운영 `15b97ff`(schema 불변 `20261207030000`). 다른 세션의 미커밋 파일 5개(`config/credentials.yml.enc`·`config/ci.rb`·`AGENTS.md`·`ALIMTALK_TEMPLATES.md`·`_workspace/08_run_report.md`)는 제외.
- 배포: `bin/kamal deploy` 39.3초 — Kamal 2.12는 HEAD 클론으로 빌드하므로 작업 트리의 미커밋 변경(검수 중 credentials)은 이미지에 들어가지 않았다(운영 키 24개 그대로). 점검 — 컨테이너 SHA·소스 6곳·공개 경로·runner(스키마·반복 잡 13)·로그 오류 0건·원격 CI 5잡 성공.
- 운영 재확인(11:15, U1-C): 새 거래처 폼 「요금제 보기」(D-03-1 통과) · 추천 화면 "220,000원"(공통-5 통과) · 리포트 차트 360px(1줄·최소 간격 4.2px)·390px(6.7px)·1280px(기존 라벨) · 주간 요약 카드 간격 12px.
- 게이트: Reviewer-lite APPROVED → Tester-lite 시스템 테스트 5 runs 0 failures → `bin/ci` **2,217 runs·14,505 assertions·0 failures**(기존 2,212 + 5)·Brakeman 경고 0.
- 체크리스트: §7 87·88·89 ☑(수정 완료) · D-03-1·공통-5는 ❌ 유지 → **배포 뒤 운영 재확인**때 통과 처리.

## 파이프라인
| Phase | 실행 | 결과 |
|:--|:--|:--|
| 0~1 | 메인 — 조사·Standard 판별·플랜 | `_workspace/s87_89/01_plan.md` |
| 게이트 | AskUserQuestion | "lite 버전으로 실행해주세요" · 미커밋 파일 그대로 · 차트 라벨 축약 |
| 3 | Developer-lite 1회 | 뷰 4·헬퍼 1(`compact_amount`)·테스트 4(신규 1) — 77 runs 0 failures |
| 5 | Reviewer-lite | APPROVED(48 runs 0 failures — Rule ID 정합·엣지케이스·호출부 영향 OK) |
| 6 | **메인 직접 보강**(Phase 8 실측에서 발견) | 차트 5글자 라벨 7.5px·`whitespace-nowrap`·모바일 `px-3` |
| 7 | Tester-lite | `app_mobile_layout_test`에 360·390·1280px 회귀 1건 + 헬퍼(`emulate_phone`·`chart_metrics`) — 5 runs 0 failures·rubocop 0 |
| 8 | 메인 — 화면 실측·`bin/ci` | 아래 실측치 |
| 9 | 메인 — 기록·정리 | 체크리스트·운영 로그·progress.json 리셋 |

## 변경 파일 (커밋은 이것만 — 다른 세션의 미커밋 파일 제외)
- `app/views/app/clients/new.html.erb` — 한도 안내 안 「요금제 보기」(`app_billing_path`)
- `app/views/app/referrals/index.html.erb` — `number_to_currency(unit: "₩")` → `won`
- `app/views/app/reports/show.html.erb` — 월 라벨 "N월"/"YYYY.MM" 이중 렌더, 모바일 금액 `compact_amount`(5글자 `text-[7.5px]`·나머지 `text-[9px]`·`whitespace-nowrap`), 캡션에 집계 기간, 차트 `px-3 sm:px-4`
- `app/views/app/shared/_noti_digest_setting.html.erb` — `gap-1.5` → `gap-3`
- `app/helpers/reports_helper.rb` — `compact_amount`(만·억·천, 5자 이하)
- 테스트 — `test/controllers/app/clients_controller_test.rb`·`referrals_controller_test.rb`·`reports_controller_test.rb`, `test/helpers/reports_helper_test.rb`(신규), `test/system/app_mobile_layout_test.rb`
- 기록 — `LAUNCH_TEST_CHECKLIST.md`·`docs/OPERATIONS_LOG.md`(다른 세션 편집분과 같은 파일)·`_workspace/s87_89/`·`.zcode/progress.json`
- **제외** — `config/credentials.yml.enc`(알림톡 9종 승인 전 커밋·배포 금지)·`config/ci.rb`·`AGENTS.md`·`ALIMTALK_TEMPLATES.md`·`_workspace/08_run_report.md`(다른 세션 몫)

## 실측(로컬 ego-browser — dev 전용 계정, 2026-12-08 09:40~09:55)
월간 수금 추이 — 최악(5글자 라벨 인접) 기준, 모든 라벨 1줄·가로 넘침 없음:

| 폭 | 한 칸 | 금액 라벨 최소 간격 | 월 라벨 최소 간격 |
|:--|--:|--:|--:|
| 320px | 21.8px | −2.4px(극단 경우만 겹침 — 범위 밖) | 0.9px |
| 360px | 25.2px | 0.9px | 4.2px |
| 375px | 26.4px | 2.2px | 5.5px |
| 390px | 27.7px | 3.4px | 6.7px |
| 412px | 29.5px | 5.2px | 8.6px |
| 640·768·1280px | — | 기존 "2026.01"·hover 금액 그대로 | 6.6px 이상 |

- 거래처 추가(Free 5개 한도): 배너 문구 + 「요금제 보기」 86.6×44px·`/app/billing` (390·1280px)
- 프로필 주간 요약 카드: 토글(44×24)과 「저장」(54.8×44) 세로 간격 12px (390·1280px)
- 추천 화면: "1,100,000원"·₩ 0건

## 교훈
1. **간격만 재면 줄바꿈을 놓친다** — Developer 결과로 390px에서 "겹침 0(최소 1.7px)"을 보고했다가 스크린샷을 다시 보니 5글자 라벨이 "1235/만"으로 꺾여 있었다. 칸보다 긴 라벨은 flex 아이템이라 칸 폭에 눌려 두 줄이 될 뿐이다. 줄 수(`Range.getClientRects().length`)를 세고 320~430px를 함께 잰 뒤 잡았다.
2. 폰 폭은 390px만 보지 않는다 — 360(갤럭시 일부)·375(iPhone mini·SE)이 흔하다.
3. 시스템 테스트의 `manage.window.size`는 이 Mac에서 500px가 최소 → 360·390은 CDP `Emulation.setDeviceMetricsOverride`(끝에 `clearDeviceMetricsOverride`).

## 운영 재확인(같은 시각)
- §7 16(C-03-2) **통과** — U1-C 로그인으로 CSV 3종 다운로드(청구 23행·입금 11행·발송 88행, UTF-8 BOM) → Excel에서 한글 정상. 관찰: 엑셀이 날짜를 "2026년 12월 4일 금요일"로 바꾸고 금액을 좁은 열에 과학적 표기(5E+04)로 보인다(데이터는 정상).
- §7 86(환불 확인창) — 관리자 세션 만료로 미확인(2단계 로그인 필요).

## 배포 뒤 할 일
- 운영 U1-C: 새 거래처 폼 「요금제 보기」(§7 87·D-03-1) → `/app/billing`, 추천 화면 "N,NNN원"(§7 88·공통-5), 리포트 차트 390px(§7 89 — 아이폰은 사용자 스크린샷).
