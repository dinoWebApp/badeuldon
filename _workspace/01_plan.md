# 01_plan.md — 추심 상담 소개(REF-1~4) 제거 + 세금계산서 노출 결정 (2026-12-15)

- 계기: 사용자 결정 — "추심은 안 할 것이라 제거해도 될 것 같습니다", "테스트(테스트베드)로 세금계산서 검증이 다 됐으면 바로 런칭".
- 사실 확인(2026-12-15): 세금계산서 **실제 발급 성공 경로는 미검증** — 테스트베드도 인증서 없이는 -26001로 거절되어 항목 검증까지만 확인됐다(같은 날 TAX-1 ⑪·Q55). 운영은 발행 0회·주문 0건·사업자 정보를 넣은 회원 1명(인증서 등록 없음).
- 규모·실행: **Standard(직렬) · 절약(lite)** — Developer-lite(코드·테스트 수정) → Reviewer-lite(필수) → Tester-lite(단위 테스트가 있으면 생략, 라우트 404·메뉴 수 회귀는 Developer가 단위 테스트로 포함) → `bin/ci`+시스템 테스트 → 커밋·push·운영 배포.

## ① 추심 상담 소개 제거 (REF-1~4)

- **지운다**:
  - 라우트 `resources :referrals, only: :index`(`config/routes.rb`)와 주석 — `/app/referrals`는 미매칭(로그인 회원은 404)이 된다.
  - `app/controllers/app/referrals_controller.rb`·`app/views/app/referrals/`(삭제).
  - 청구 상세: `app/views/app/invoices/_referral_banner.html.erb`(삭제), `show.html.erb`의 렌더 2줄, `App::InvoicesController`의 `before_action :set_referral_banner`와 `set_referral_banner`(D+30 배너 판정)·주석.
  - 내용증명 배너(`_legal_banner.html.erb`): 제목 "내용증명·추심 안내" → "내용증명 안내", "전문 추심 상담 안내" 링크와 그 설명 문구 제거(내용증명 링크만 남김).
  - 앱 메뉴(`app/helpers/app/base_helper.rb`): "추심 안내" 항목 제거(전체 메뉴 13 → 12, Free 잠금 링크 12 → 11 — 실행 뒤 실측으로 정정).
  - 테스트: `test/controllers/app/referrals_controller_test.rb` 삭제, `invoices_legal_referral_banner_test.rb`(배너는 내용증명만·D+30 경계 유지), `tax_invoice_gate_test.rb`(메뉴 순서 단언), `dashboards_controller_test.rb`(메뉴 수·주석) 수정, `/app/referrals` 404 회귀 1건 추가.
- **남긴다**: 내용증명(LEGAL-1~2, 5,000원) 전부, "받을돈은 추심 서비스가 아닙니다" 포지셔닝·FAQ·뷰어 고지문(VIEW-5)·이용약관 문구(P5 규제 경계 고지 — 추심을 하지 않는다는 뜻이라 제거 대상이 아니다). 영업 추천 코드(`sales_referral_codes`·`referral_code`)는 다른 기능(F-SALES)이라 건드리지 않는다.
- **문서**: `PRD.md` v0.62 — REF-1~4에 "2026-12-15 제거(Q56)" 표기, 위험 표 450행 갱신, §10에 Q56 행. `AGENTS.md` LEGAL 행(89줄 유지). 운영 로그.

## ② 세금계산서 노출 (사용자 선택)

- **끄고 런칭(권장)**: `config/deploy.yml`의 `TAX_INVOICE_ENABLED: "false"` → 청구 상세 패널은 "준비 중" 안내, 메뉴 숨김. 랜딩 FAQ "전자세금계산서도 발행할 수 있나요?" 항목이 켜졌을 때만 나오게 바꾼다(꺼진 채로 안내하면 약속과 다르다). 실제 발행 1건이 검증되면 다시 켠다(설정 1줄·배포).
- **켠 채로 런칭**: 변경 없음. 인증서를 등록한 회원이 300원을 결제할 수 있고, 마지막 구간(발급 성공 응답 → 상태 조회 → 승인번호 표시 → 회원 알림)이 미검증이라 실패 시 "발행 실패"로 보이고 환불은 관리자 콘솔에서 수동.

## 검증

- Developer: `bin/rubocop`·`bin/rails zeitwerk:check`·관련 테스트(라우팅·메뉴·배너·랜딩·대시보드).
- Phase 8: `bin/ci` + `bin/rails test:system` → 민감값 스캔 → 커밋·push → `bin/kamal deploy`(발송 시간대 06:05~06:35·09:00~09:35·14:00~14:15 회피) → 운영 확인(컨테이너·`/up`·메뉴·`/app/referrals` 404·스위치 값) → 원격 CI.

## 리스크·주의

- `/app/referrals`로 들어오는 오래된 링크는 404가 된다(외부 배포 사실 없음 — 랜딩·뷰어엔 링크 없음).
- D+30 미수 청구는 내용증명 안내만 남는다.
- 추심 관련 고지(P5)를 지우지 않도록 리뷰에서 확인한다.

## PRD 참조 범위

- `PRD.md` 246~249행(REF-1~4)·450행(위험 표)·255행(TAX-3/4 — 스위치)·518행(Q55 다음에 Q56).
