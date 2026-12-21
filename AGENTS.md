# AGENTS.md — 받을돈 (BadeulDon)

ZCode 에이전트와 받을돈 하네스 서브에이전트의 프로젝트 인덱스입니다. 상세 명세는 `PRD.md`, 구조 규약은 `ARCHITECTURE_CONVENTION.md`, 구현 이력·운영 노트 상세는 `docs/OPERATIONS_LOG.md`를 참조합니다.

---

## 프로젝트 개요

**받을돈** — 프리랜서 청구서를 링크로 전달하고, 만기 후 **서비스 명의로** 단계별 리마인더를 자동 발송하며, 거래처의 "입금 예정일 약속"을 버튼으로 받아 수금을 완성하는 수금 자동화 서비스.
- 핵심 가치: ① 열람 추적 ② 서비스 명의 자동 독촉 ③ 입금 약속 수집 ④ 거래처 지급 이력 자산화
- 사용자: U1 프리랜서(로그인 `/app`) / U2 거래처 담당자(**비로그인 `/b/:token`**)
- 제품 원칙(상위 기준): **P1 관계 보존 최우선 · P2 미워지는 역할 위임(개인 연락처 비노출) · P3 채무자 무가입 · P4 모든 발신은 기록 · P5 규제 경계 내(타인 채권 수임·전화/방문 추심·신용정보 조회 금지)**

```text
표면 ① 랜딩(/) · 블로그/도구   표면 ② 대시보드(/app)   표면 ③ 뷰어(/b/:token)   표면 ④ 관리자(/admin, 2FA)
        └─────────────── 단일 도메인, 라우트 분리(SURF-1) · Rails 8.1 모놀리스 (ERB + Hotwire) ───────────────┘
          알림톡/SMS: 솔라피(REM-10) · 결제: 포트원 KG이니시스(PLAN-5) · 세금계산서: 바로빌 SOAP(TAX-1) · 메일: 자체 API
```

## 기술 스택 & 명령어

- **스택**: Rails 8.1.4 · Ruby(`.ruby-version`) · SQLite 3 + Solid Queue/Cache/Cable(전용 자식 DB 병합 금지) · ERB + Hotwire + Tailwind CSS + importmap · minitest + fixtures + Capybara · Kamal + Docker + Thruster
- **DB·시간대**: 마이그레이션(`db/migrate/` UTC 접두)·`db/schema.rb` 커밋 필수. 모든 일정·발송은 **KST 고정(TIME-1)**.

```bash
bin/setup                        # 최초 의존성 + DB 준비
bin/dev                          # 개발 서버 (rails + tailwind)
bin/rails test                   # 전체 테스트 (개별: bin/rails test test/models/invoice_test.rb)
bin/rubocop                      # 린트 (자동 교정: bin/rubocop -a)
bin/brakeman                     # 보안 정적 분석
bin/ci                           # 커밋 전 게이트: rubocop 0 + brakeman 0 + bundler-audit 0(권고 DB 자동 갱신) + test 통과
bin/rails zeitwerk:check         # 자동 로딩 검증
bin/jobs                         # Solid Queue 잡 프로세스
```

## 아키텍처 (`ARCHITECTURE_CONVENTION.md` v1.0.0 우선)

- 계층: `Routes → Controller(10줄 이내) → (Form/Service) → Model + Scope/Query → DB`, View는 `@변수`만
- 도입 기준: 다중 모델 쓰기·트랜잭션·외부 API → Service / 조인 2+·동적 조합 → Query / 모델 없는 복잡 입력 → Form
- 의존 금지(§4): Model→Service/Controller, Service→params/Current, View→쿼리, Job은 Service/Model만 호출
- 응답: 폼 성공 `303 see_other` + redirect, 실패 `422`, 부분 갱신 Turbo Stream. 잡 인자는 스칼라 id만, 멱등·`retry_on` 명시

## 핵심 비즈니스 규칙 색인 (단일 소스: `PRD.md §6~7`, Rule ID 재사용 금지)

| 접두어 | 핵심 하이라이트 |
|:--|:--|
| AUTH | 이메일/비밀번호(8자 이상, OAuth 폐기, AUTH-1), 2FA 관리자(AUTH-7), SMS 가입 인증+24h 파기(AUTH-9), 회원 탈퇴+결제 사본 5년 비식별 보존(AUTH-1.5·Q33) |
| ONB / CLIENT | 3분 첫 발행, 거래처 CRUD·지급 성적표(CLIENT-3/4)·발행 이력 있으면 삭제 차단 |
| INV / SHARE | 상태 전이(INV-4), 만기 +30일(INV-3), 발행 후 수정 불가(INV-5), 반복 청구(INV-7), 원천징수 세율은 지급 시기별 33/22‰(`WithholdingRate` 단일 출처 — 만기일이 속한 해가 기본·회원 선택·세율 저장·발행 후 불변, Q57), 비추측 토큰·JS 비콘 열람 추적·최초 열람 알림(SHARE-4·Q36) |
| REM / NOTI | 서비스 명의(REM-1), 4톤, 평일 09-18 허용 창(REM-3), DATE_BOUND 당일만(Q37), 건당 5통 상한(수동 합산, PLAN-3·Q28), 20초 간격·70초 재시도(Q38), 사전통보 실제 발송일 오늘만(REM-11), 발송 성공 이력 불변·후속 회원 알림은 별도 잡(Q41), 첫 발행 보류도 통보(Q42), 만기 임박 묶음(Q43), 주간 요약 청구 단위·월 09:30(Q44), 마지막 단계는 1회·수동 발송도 종결(Q46), 알림톡 개정은 새 이름 등록 뒤 코드 값만 교체(Q49·ALIMTALK_TEMPLATES.md B-10) |
| PROMISE / PAY | 무가입 응답·재스케줄·채무자 마감 불가(PROMISE-7), 원클릭 마감·부분입금·수금완료 PDF(PAY-6)·계좌조회 금지(PAY-5), 새 약속이 입금 완료 회신 대체(Q45)·"이번 주" 약속은 금·토·일 접수 시 다음 주 금요일(Q48)·과다입금 마감은 감사 안내 없음(Q47)·**마감 감사 안내는 보류 중에도 발송·마감 청구는 보류 표시 없음(Q51)** |
| PLAN | Free(3건/5거래처)·Plus(9,900원 선불 Q34)·수금 패스(10건, 사용 시 환불 불가 Q35), 포트원 채널 키 분리(`PortOne::ChannelKey`)·재조회 확정(`PaymentVerifier`/`BillingKeyVerifier`)·PC QR 카드 등록(Q40), 관리자 환불(PLAN-9 — 사용한 수금 패스는 확인창에서 차단), 해지 강등은 다음 날 06:05 잡(안내 문구 일치) |
| VIEW | 비로그인·인앱 QA(VIEW-1)·마케팅/③→① 링크 금지(VIEW-8·SURF-4)·수신 거부 재개 불가 & 회원 내 번호 단위 `refused_phone` 고정(VIEW-7·Q30) |
| DASH / SALES | 오늘의 액션 5종(DASH-2)·지연/신고 리포트(DASH-5/6), 영업 추천 이원화(sales 20% 12m / officer 15% 무기한)·주간 코드·첫결제 20%(Q24) |
| LEGAL / REF / TAX | D+30 내용증명 PDF(5,000원), 추심 상담 소개는 제거·고지만 유지(Q56), 전자세금계산서 바로빌(300원·Q21)·자격 차단(TAX-3)·스위치 `TAX_INVOICE_ENABLED`(기본 꺼짐·운영은 `2026-12-08`부터 켬, TAX-4)·자기 발행 차단·결제 뒤 실패 표시(Q50)·기존 바로빌 가입 회원사는 `AddUserToCorp` 계정 추가(Q52)·예치금 부족은 결제 전 차단 + 소유자 관리자 메일(Q53 — 과금은 파트너 결제 방식)·인증서 등록은 Windows PC + 사업자 범용·전자세금용·바로빌 전용만(Q54 사전 안내)·거래처 대표자명·주소가 없으면 결제 전 차단 + 공급받는자엔 관리번호 없음(Q55) |
| ADMIN / SEC / SURF | 2FA·감사 로그(`ClientIp.of(request)` 전원 기록, ADMIN-2·Q32)·환불(owner, ADMIN-11)·데이터 내보내기 CSV `/app/exports`(SEC-4)·발송 멱등(SEC-5)·`/app`/`/b/*`/`/admin`/`/card_registrations/*`/인증 화면(`/session`·`/registration`·`/passwords`) noindex(SURF-3 — 인증 화면은 robots.txt로 막지 않음)·robots.txt `Sitemap:` 줄·블로그/도구 색인 허용·공개 표면 OG·canonical·JSON-LD(`SeoHelper`)·사이트맵 정적 9개 |

## 라우팅 · 코딩 · UI · 테스트 필수 가드레일

- **라우팅**: RESTful `resources` 기반, URL 동사 금지(예외 상태 전환만 `member`), 경로 헬퍼 사용(하드코딩 금지).
- **코딩**: 스페이스 들여쓰기(Ruby/JS/HTML/ERB 2칸, 탭 금지), `params.expect`, `<%= %>` 기본 이스케이프(`raw`/`html_safe` 금지), 마이그레이션 `null: false`·`default`·인덱스·`dependent:` 명시, 방문자 IP는 `ClientIp.of(request)`만 사용(`request.remote_ip` 금지).
- **JS importmap 필수**: JS 모듈 import는 importmap 이름(`controllers/…`·`@hotwired/…`)만 사용 — `./`·`../` 상대 경로는 Propshaft 다이제스트 미변환으로 운영 404 유발(`javascript_importmap_test`·`javascript_controllers_load_test` 가드).
- **UI 품질(F-DESIGN)**: `PRD §7.3(DESIGN-1~7)` 필수 — Pretendard 셀프호스팅(woff2), 크림·아이보리 배경 + 딥 그린 액센트, 상태색 3종(연체 주황/대기 중립/완료 녹색), 마케팅 LP-12·발신 REM-2 톤 준수. Phase 5 리뷰에 디자인 기준 포함.
- **테스트**: `bin/ci` 통과 전 커밋·배포 불가. **솔라피·메일·포트원·바로빌 4종에 test 실호출 차단 가드(`TEST_GUARD`) 내장** — 로컬 test는 운영 credentials를 로드하므로 잡·바로빌 테스트는 반드시 `with_*_client` stub 감싸기. 요청 경로에 외부 호출이 새로 생기는 변경은 가드·대역을 먼저 깔고 테스트를 돌린다.
- **테스트 안전 규칙**: 전역 카운트 단언 금지(동시성 테스트 커밋 행 혼입 방지, `destroy_committed_user` 헬퍼 사용), 픽스처 고정 미래 날짜 금지(ERB 상대값 + `fixtures_no_future_date_test` 가드), 수신 거부 마킹은 `mark_refused` 헬퍼 사용, 시스템 테스트는 `travel_to` 안에서도 공용 `log_in_as`로만 로그인(세션 쿠키 만료 = 로그인 시각 + 30일을 브라우저는 실제 시계로 판정 — 헬퍼가 제출 동안만 실제 시계를 씀, 2026-12-09).

## 하네스: 받을돈 개발 자동화 (ZCode Desktop, 규약 v4.2.5)

**진입점(명령어 4종 → 단일 `badeuldon-orchestrator` 스킬 공유):**
- 일반: `/badeuldon_orchestrator <요청>` (메인 GLM-5.3 · 일반 프로필 3종)
- 절약: `/badeuldon_orchestrator_lite <요청>` (메인 GLM-5.3-Flash · `-lite` 프로필 3종)
- 병렬 일반/절약: `/badeuldon_orchestrator_parallel[_lite] <태스크 목록>` (§6.14 독립 다수 작업)
- **프로필 모델 행렬(`.zcode/agents/`)**: developer 일반=`GLM-5.3-Flash/high`(lite=`low`) · reviewer 일반=`GLM-5.4/high`(lite=`Flash/high`, 읽기 전용) · tester 일반=`GLM-5.3-Flash/high`(lite=`low`). 모든 `model`은 `providerId/modelId` 슬래시 형식.
- 기능 구현·코드 수정·리팩터링·버그 수정·리뷰·테스트·마이그레이션 및 후속 요청은 오케스트레이터 명령어로 실행(단순 문서 질의는 직접 응답).
- **배포**: 커밋·푸시·배포 요청은 `badeuldon-git-deploy` 스킬 사용. 하네스 점검·동기화는 전역 `$harness` 메타 스킬 사용.

**핵심 운영 원칙 (Thin Workflow + Hard Guardrails, v4.2.5):**
- **승인 게이트(모든 규모 공통)**: 플랜 보고 후 `AskUserQuestion` 선택 질의(승인/수정 요청/중단; 병렬은 multiSelect) — **승인 전 서브에이전트 호출·코드 수정 금지**, 승인 시 같은 턴 진행(질의 불가 시 텍스트 폴백 후 턴 종료).
- **규모별 파이프라인(`Fast / Standard / Full`)**: **`Fast`**(오타·문구·설정·테스트만 → 승인 후 메인 직접 수정·자체 검증, `_workspace/` 생략) / **`Standard`**(1~2파일 로직·버그 → `01_plan.md` → Developer[단위 테스트 포함] → **Reviewer 필수** → Tester[통합·단위 부재 시 필수]) / **`Full`/병렬**(신규 도메인·스키마·3파일+·다중 태스크 → Phase 0~9, 테스트 파일 작성 Tester 전담).
- **토큰 효율·에스컬레이션**: `PRD.md` 전문 읽기 금지(브리핑 절·행 범위만 부분 읽기) · 위임 압축 브리핑 4항목 · Developer 정적 검증/단위 테스트 선행 및 로그 절단(30~50줄) · Reviewer `git diff + 1-hop`(`APPROVED` 4줄 체크리스트 / `CHANGES_REQUESTED` 지적 목록) · **2회 연속 실패 시 Circuit Breaker**(Developer `BLOCKED` → 1차 메인 직접 진단·재위임 → 난해·저추론 시 Reviewer 조언 최대 1회 → 사용자 에스컬레이션) · `effort` 최초 1회 실측 · **Phase 9 완료 시 `.zcode/progress.json` 리셋 후 새 세션(`⌘N`) 전환 고정 안내**.
- **병렬 안전 제약(§6.14)**: 소유권 화이트리스트, 자기 스코프 검증만, Developer 테스트 파일 작성 금지(7-P Tester 전담), **git 명령(`git show HEAD:`·`checkout`·`restore`·`stash`)으로 워크트리 파일 쓰기/되돌림 금지**(수정은 Edit/Write만).

**구성 요소**(워크스페이스 전용 `.zcode/`, Git 추적, 플러그인 미사용): 명령어 4개(`.zcode/commands/`) · 오케스트레이터+참조 스킬 5종(`.zcode/skills/`) · 프로필 6개(`.zcode/agents/`) · 상태(`.zcode/progress.json`) · 규약 1페이지 요약(`HARNESS_CONVENTION.md`, 세부 절은 `~/.zcode/skills/harness/HARNESS_CONVENTION.md`). 변경 이력 전체는 `docs/OPERATIONS_LOG.md` §3 참조.

## 배포 인프라 & 현재 상태 (상세: `docs/OPERATIONS_LOG.md`)

- **운영**: `badeuldon.kr` → Cloudflare 터널(`cloudflared`, host net) → `kamal-proxy`(127.0.0.1:3000) → `badeuldon-web`(Puma + Solid Queue 감독자 — 잡은 웹 컨테이너 안에서 처리, `SOLID_QUEUE_IN_PUMA` · `2026-12-14` 전환, 규약 §11.3). 서버 Tailscale `100.98.162.61` SSH `kgj`, 공유 레지스트리 `:5000`, SQLite 볼륨 `badeuldon_storage`(매일 04:15 KST 백업). 배포 전 커밋 필수(`bin/kamal deploy`) — **웹을 재배포하면 잡도 멈추고 끊긴 잡은 자동 재시도되지 않는다 → 발송·정기 작업 시간대(평일 09:00~09:35·14:00~14:15·06:05~06:35)에는 배포하지 않는다**.
- **최신 반영**: 전 도메인 구현 완료 · `2026-12-03` 런칭 테스트 결함 일괄 수정 배치(T0~T9, PRD v0.54 Q34~Q40) 커밋 `8f37c0f`·배포 · `2026-12-07` 후속 수정 배치(§7 78·81·79·82·37·83·85, PRD v0.55 Q41~Q44) 커밋 `19a48e9`·`c1b4cac`·`d4c2cc9`·운영 배포 완료(schema `20261207030000`, `bin/ci` 2,145 runs 0 failures) · `2026-12-07` 결정 필요 17건 일괄 배치(§7 62·50·10·23·16·21·22·59·26·39·84·80·1·2·5·32·35·86, PRD v0.56 Q45~Q49) 구현 완료 — 커밋 `5cca788`·`a1fa37b` + 젬 보안 패치 `82c5345`(websocket-driver 0.9.2) · `2026-12-08` 07:56 **운영 배포 완료**(schema 불변 `20261207030000`, `bin/ci` 2,212 runs 0 failures, CI 그린) · `2026-12-10` 젬 보안 패치 `15b72a7`(addressable 2.9.2 → 2.10.0, CVE-2026-141524~141539 권고 14건 — 실노출 없음) 08:34 **운영 배포 완료**(`bin/ci` 2,218 runs 0 failures, CI 그린) · `2026-12-11` 전자세금계산서 자기 발행 차단·결제 뒤 발행 실패 표시(TAX-1 ⑦·TAX-2·PRD v0.57 Q50) 구현 — 커밋 `3f1b119`·`ab29bc4`·`321d07a` · 10:48 **운영 배포 완료**(schema 불변 `20261207030000`, `bin/ci` 2,239 runs 0 failures, CI 그린, 테스트 날짜·요일 폭탄 2건 수정 포함) · `2026-12-14` 세금계산서 운영 바로빌 키 결함 수정(기본 생성자가 운영 키를 쓰도록 — 체크리스트 §7 94, 커밋 `2f4affa`) 08:30 **운영 배포 완료**(기본 생성자로 잔액 11,000원 확인, `bin/ci` 2,241 runs 0 failures, CI 그린) · 같은 날 웹·잡 통합(`SOLID_QUEUE_IN_PUMA`, 규약 v1.2.1 — 별도 `job` role 제거, 커밋 `d0a0ce7`) 08:34 **운영 배포 완료**(옛 `badeuldon-job` 컨테이너 중지·삭제, 단일 웹 컨테이너 4프로세스·반복 작업 재개·서버 `~/server-ops` 갱신 확인, `bin/ci` 2,243 runs 0 failures, CI 그린) · 같은 날 청구서 품목 행 2줄 레이아웃(커밋 `88d64a8`) 10:02 **운영 배포 완료** · 같은 날 마감 감사 안내는 보류 중에도 발송·수금 완료 청구는 보류 표시를 하지 않는다(PAY-4·PROMISE-7, PRD v0.58 Q51, 커밋 `346c692`) 11:04 **운영 배포 완료**(`bin/ci` 2,247 runs 0 failures, CI 그린) · 같은 날 전자세금계산서 발행 설정 1단계를 '내 사업자 정보'로 명확화(TAX-1, 커밋 `3024ced`) 15:42 **운영 배포 완료**(CI 그린) · `2026-12-15` 바로빌 과금 구조를 파트너 결제 방식으로 전환(파트너 예치금 11,000원·건당 121원 — 운영 API 확인, 코드 변경 없음) · 같은 날 기존 바로빌 가입 회원사 계정 추가(`AddUserToCorp`)·예치금 부족 결제 전 차단(TAX-1 ⑧⑨, PRD v0.59 Q52·Q53, 커밋 `e4a8ae4` + 바로빌 `TEST_GUARD`) 10:57 **운영 배포 완료**(`bin/ci` 2,277 runs 0 failures, CI 그린 — 같은 날 11:30 계정 추가 운영 성공) · 같은 날 공동인증서 등록 사전 안내(TAX-1 ⑩, PRD v0.60 Q54, 커밋 `6bb281b`) 11:58 **운영 배포 완료**(`bin/ci` 2,277 runs 0 failures, 시스템 테스트 32 runs 0 failures — Windows PC에서 인증서 등록, 사업자 범용·전자세금용·바로빌 전용만) · 같은 날 발급 경로 문구를 중립적으로(홈택스·은행·공동인증센터 등 — 사용자 지적, 커밋 `38ac83e`) 13:09 **운영 배포 완료** · 같은 날 세금계산서 공급받는자 필수 정보 결제 전 차단·공급받는자 관리번호 제거(TAX-1 ⑪, PRD v0.61 Q55, 커밋 `b3dd4a9` — 테스트베드 실측으로 찾은 결함: 거래처 대표자명·주소 미검증으로 300원 결제 뒤 발행 실패) 14:24 **운영 배포 완료**(`bin/ci` 2,292 runs 0 failures, 시스템 테스트 32 runs 0 failures, 원격 CI 그린) · 같은 날 전문 추심 상담 소개 제거(REF-1~4, PRD v0.62 Q56 — 사용자 결정 "추심은 안 한다": `/app/referrals`·D+30 배너·메뉴 "추심 안내" 제거, 내용증명과 "채권 추심 업무를 수행하지 않습니다" 고지는 유지, 커밋 `525691a`) 16:11 **운영 배포 완료**(`bin/ci` 2,287 runs 0 failures, 시스템 테스트 32 runs 0 failures, 원격 CI 그린 — `/app/referrals` 404·메뉴 13 → 12 확인) · `2026-12-16` 회원·채무자 화면 문구 정리(런칭 테스트 §7 13 — 회원 화면 9곳 페이지 제목·요금제 하단 안내문·주어 없는 오류 문구 9곳·채무자 입금자명 안내, 커밋 `290dc07`·기록 `464f7cd`) 07:47 **운영 배포 완료**(schema 불변 `20261207030000`, `bin/ci` 2,289 runs 0 failures, 시스템 테스트 32 runs 0 failures, 원격 CI 그린 — 컨테이너 안 소스 대조·오류 로그 0건) · 같은 날 표면 ① 검색 노출 3건(마케팅 팀 제안서 — 사이트맵 정적 9개·글 있는 카테고리만, `SeoHelper#share_meta_tags`로 랜딩·도구·블로그 목록·법적 페이지에 OG·Twitter 카드·canonical, 랜딩 Organization·WebSite JSON-LD·글 상세 작성자 `@id`·이미지, SURF-3·BLOG-2, PRD 330·370행 보강, 커밋 `0ec36f5`) + 네이버 서치어드바이저 소유 확인 파일(`eb01f4e`) 11:01 **운영 배포 완료**(schema 불변, `bin/ci` 2,294 runs 0 failures, 시스템 테스트 32 runs 0 failures, 원격 CI 그린 — 사이트맵 9·랜딩 OG 7·네이버 파일 200 확인) · `2026-12-16` 원천징수 세율 인하 대응(3.3% → 2.2% — Q57, PRD v0.63) 구현 — 커밋 `dc981bf`를 블로그 본문 가독성(BLOG-4 — 소제목·목록·인용·표 표시 규칙·640px 본문·캐시 키 버전) 커밋 `f92e99e`와 함께 **15:52 운영 배포 완료**(운영자 결정으로 함께 배포, schema `20261216055203`, `bin/ci` 2,337 runs 0 failures, 원격 CI 그린 — 계산기 두 지급 시기 금액·발행 3편 본문 상자 `blog-body`·운영 CSS 클래스 7종·저장 없는 PDF 렌더 행 제목 확인) · 같은 날 블로그·랜딩 메타 태그 보완(Q58·BLOG-2·4·5 — 글 미리보기 이미지 절대 주소·트위터 카드·발행일 태그, 기본 미리보기 이미지 `public/og-default.png`, 랜딩 메타 설명, 메타 제목·설명 자동 채움·`articleSection`·`keywords`, PRD v0.64, 커밋 `adaf7a4`) 20:18 **운영 배포 완료**(schema 불변, `bin/ci` 2,343 runs 0 failures, 시스템 테스트 32 runs 0 failures, 원격 CI 그린 — 글 `og:image` 절대 주소·`twitter:card`·발행일 태그·`/og-default.png` 200·랜딩 새 메타 설명 확인). **세율 개정은 공포 전이다** — 공포 뒤 `app/models/withholding_rate.rb` 대조. · `2026-12-17` 무료 도구 3종 소개 문구·결과 화면 안내 문장을 안전형으로 교체(마케팅 팀 제안서 — 도구 목록·블로그 도구 카드 설명 6곳, 결과 화면 안내 문장 3곳, "자동 독촉" → "자동 리마인더" 용어 정리, 뷰 5파일 문구 10줄, LP-11, Fast, 커밋 `47c6002`) 09:37 **운영 배포 완료**(schema 불변, `bin/ci` 2,343 runs 0 failures, 시스템 테스트 32 runs 0 failures, 원격 CI 그린 — `/tools`·`/blog` 새 문구·공개 6페이지 "자동 독촉" 0 확인, 발송 시간대 피해 09:35 뒤 배포). · 같은 날 도구 카드 설명 줄바꿈·도구 목록 카드 버튼 정렬(마케팅 팀 제안서 — 설명줄 6곳 `break-keep`·`text-balance`, 제목줄 3곳 `break-keep`, 카드 flex 열과 버튼줄 바닥 정렬, 뷰 2파일 클래스만, LP-11, Fast, 커밋 `9f45fe8`) 10:08 **운영 배포 완료**(schema 불변, `bin/ci` 2,343 runs 0 failures, 시스템 테스트 32 runs 0 failures, 원격 CI 그린 — 서빙 HTML 클래스·CSS 규칙 6종 확인). · 같은 날 관리자 목록 표 배지 줄바꿈 결함 수정(블로그 목록의 '공개' 배지가 두 줄로 꺾이던 것 — 관리자 배지 6곳·머리글 `whitespace-nowrap`, ADMIN-10·BLOG-5, Fast, 커밋 `f13fd8f`) 10:46 **운영 배포 완료**(schema 불변, `bin/ci` 2,343 runs 0 failures, 시스템 테스트 32 runs 0 failures, 원격 CI 그린 — 컨테이너 안 뷰 배지 6곳 확인). · `2026-12-17` 인증 화면(로그인·회원가입·비밀번호 찾기) noindex + robots.txt 사이트맵 줄·도구 카드 줄바꿈 잔여 2곳(마케팅 팀 제안서 2개 — `NOINDEX_PATH_PREFIXES` 3접두어, robots.txt에는 `Sitemap:` 줄만 넣고 인증 경로 `Disallow`는 이미 색인된 화면을 못 빼지므로 뺌(구글 문서 — 사용자 선택), 도구 카드 `세&nbsp;개를`·제목줄 `text-balance`, SURF-3·LP-11, Fast, 커밋 `04c11dd`) 12:24 **운영 배포 완료**(schema 불변, `bin/ci` 2,346 runs 0 failures, 시스템 테스트 32 runs 0 failures(전체 실행 3회째 — 앞 2회는 뷰어 클릭 플레이크 1건씩), 원격 CI 그린 — 인증 3화면 noindex 메타·도구 카드 확인. `robots.txt`의 `Sitemap:` 줄은 원본 반영·Cloudflare 캐시가 옛 본문 → 운영자가 URL 퍼지). · `2026-12-21` 인스타그램 카드뉴스 정적 이미지 6장 추가(`public/sns` — 마케팅 팀 제작·운영자 승인, 커밋 `a57d4aa`) + 젬 보안 패치 10차(crass 1.0.10·action_text-trix 2.1.21 — 커밋 `1af528f`) 08:29 **운영 배포 완료**(Kamal 412.0초, `bin/ci` 2,346 runs 0 failures, 원격 CI 그린 — 공개 URL 6건 200 image/png 확인). · 같은 날 인스타그램 릴스 영상 추가(음악 믹스본 v2 1.4MB — 무음 v1은 배포 대기 중 교체 요청으로 미배포)+가격 문구 카드 `card-10-05.png` 삭제(마케팅 팀, 커밋 `3b79a8a`·`5f0d1b4`) 09:36 **운영 배포 완료**(Kamal 45.9초, 발송 시간대 09:35 뒤, `bin/ci` 2,346 runs 0 failures, 원격 CI 그린 — reel URL 200 video/mp4, card-05는 원본 404·Cloudflare 캐시는 퍼지 전까지 옛 이미지 → 운영자 퍼지 목록(`robots.txt`와 함께)). · 같은 날 인스타그램 카드뉴스 2번째 시리즈 7장 추가(`public/sns/card-01-01~07` — 커밋 `2536e3f`) 10:17 **운영 배포 완료**(공개 URL 7건 200 image/png). · 같은 날 GA4 방문 측정 기반(공개 표면 gtag — `analytics?` = 측정 ID 있음 && 색인 허용, 제안서 A+B+D·측정 ID는 빈 값으로 시작 — 운영자가 GA4 속성을 만들어 ID를 전달하면 env에 채워 재배포, C 이벤트 컨트롤러·E 방침 문구는 제외, 커밋 `b325cca`) 10:23 **운영 배포 완료**(`bin/ci` 2,350 runs 0 failures, googletagmanager 0건 확인).
- **대기·후속**: 런칭 테스트는 `2026-12-11` 런칭 우선으로 종결 정리(`LAUNCH_TEST_CHECKLIST.md` 391항목 — 통과 362·실패 4·보류 25·미실시 0(S-2·S-4·정리-4는 솔라피 충전·채널 차단 없음 확인으로, 정리-1·3·7·N-03-4는 테스트 계정 U1-N 삭제로 통과 처리 — 남은 보류 25건은 기기 없음·환경상 불가 13·런칭 뒤 12; `2026-12-15` 실행자 판정 '런칭 가능' — 차단 0·중요 0), `2026-12-15` 14:10 예정 확인 5회째로 자동화 종료, 미통과는 각 행 끝에 처리 근거). 알림톡은 `2026-12-11` 33종 전부 승인(20:11 API 조회) — 재검토로 반려됐던 6종은 발송 근거·수신자 액션을 변수 없는 고정 문장으로 넣어 같은 ID로 재승인(16:48~19:25, 코드·credentials 변경 없음), 실측 발송 6건 모두 알림톡 4000 · 운영 credentials 25종은 전수 테스트 발송(14:33~14:41)으로 첫 발송 재검토를 통과(체크리스트 §7 93 · 12-14 재조회 통과). 승인본도 발송 때 재검토를 거치며 반려분은 솔라피가 LMS로 대체 발송한다 — 급하면 승인 상태인 구버전 코드 값으로 복구. **런칭 관련** — ① 솔라피 충전은 `2026-12-15` 완료(예치금 15,738원·부가세 제외 14,164원 — LMS 대체는 건당 약 50원) ② 세금계산서 실제 1건 발행은 아직 미검증(발급 성공 응답 → 상태 조회 → 승인번호 → 회원 알림 구간 — 테스트베드도 인증서 없이는 -26001)이고 사용자가 `2026-12-15` **기능을 켠 채로 런칭**하기로 함(첫 실발행 때 서버에서 확인, 실패 시 관리자 콘솔 환불) · 경로는(스위치는 `2026-12-08`에 켬 — `2026-12-14` 운영 키 결함을 고쳐 경로가 열렸다, 체크리스트 §7 94 · 바로빌 과금은 `2026-12-15` 파트너 결제 방식 전환 — 파트너 예치금 11,000원 ≈ 90건·건당 121원 · 기존 바로빌 가입 사업자번호의 인증서 등록 -24005는 `e4a8ae4`로 수정·배포했고 `2026-12-15` 11:30 계정 추가가 운영에서 성공했다 — 다음은 Windows에서 벨로루프 명의 공동인증서 발급·등록(사업자 범용·전자세금용·바로빌 전용만 — Q54 안내) → 실제 1건 발행) ③ 테스트 계정 U1-N은 `2026-12-15` 16:40 삭제 완료(미수 6건 무효 뒤 관리자 삭제·감사 로그 #75 — 실결제 2건은 12-02 환불 완료), 같은 날 16:55 빈 테스트 회원 1·2·5·8·9도 삭제(감사 로그 #76~#80) — 남은 회원은 벨로루프 1개·관리자는 owner 1개·테스트 staff 1개(staff#3은 콘솔에 삭제 기능이 없고 지우면 감사 로그가 연쇄 삭제돼 유지). 런칭 뒤 — §7 92(대체문자 채널 기록) 결정, 법무 확인, 관리자 계정 삭제 기능(감사 로그 보존). §7 13 화면 문구 4건(페이지 제목 9곳·요금제 개발 용어·주어 없는 오류 문구·채무자 입금자명 조사)은 `2026-12-15` Fast로 수정해 `2026-12-16` 07:47 운영에 배포했다. 검색 노출(`2026-12-16` 반영분) — 기본 미리보기 이미지 `public/og-default.png`는 20:18 배포 완료, 채널 주소 3개(`sameAs`)·메신저별 미리보기 실제 확인은 사람이 하고 검색 도구 등록은 운영자가 진행 중(사이트맵 `https://badeuldon.kr/sitemap.xml`). 마케팅 팀 프롬프트·제안서·블로그 초안(`docs/MARKETING_TEAM_PROMPT.md`·`docs/marketing/`)은 `2026-12-16` 기준 커밋하지 않았다. 세율 인하 후속 — ① 공포문 대조(2027-01-01 전, 국가법령정보센터 소득세법 제129조 — 다르면 `withholding_rate.rb`·JS 미러만 수정·재배포) ② 회원 공지 초안은 개발팀 세션이 전달(공포 확인 뒤 관리자 콘솔 공지로 올리는 것은 운영자 몫) ③ 계산기 URL의 선택지 밖 `payment_year` 가장자리. 인증 화면 색인 제외 후속(`2026-12-17` 반영분 `04c11dd`) — Cloudflare 캐시 퍼지(`https://badeuldon.kr/robots.txt` URL — 운영자, `public/` 정적 파일은 캐시에 묶인다), 색인 제외 확인(1~2주 뒤 서치 콘솔), robots.txt 캐시 수명 수정 안 함(2026-12-17 운영자 결정 — `public/` 파일을 바꿀 때 Cloudflare에서 그 주소를 퍼지·운영자), 시스템 테스트 클릭 플레이크(뷰어 2종)는 자주 생기면 수정. 작업 재개는 `.zcode/progress.json` 확인.
