# 받을돈 구현 이력 · 운영 노트 · 하네스 변경 이력

> 이 문서는 루트 `AGENTS.md`를 150~200줄 이내 인덱스로 유지하기 위해 분리한 상세 로그입니다(HARNESS_CONVENTION v4.2.5, 2026-12-03). 운영 절차·과거 배치 실측·하네스 변경 이력이 필요할 때 온디맨드로 참조합니다.

---

## 1. 구현 진행 상황 (상세 이력)

### 완료 이력
- **초기 구축 ~ MVP 수금 루프 완결**: Rails 8.1 스켈레이션, 하네스 구축 + E2E 검증, F-AUTH 인증(OAuth 폐기·Q8), 랜딩 전체 + UI 품질 기준 + AUTH-1.3 프로필(v0.18.1), /app 대시보드 뼈대(v0.18.2), F-CLIENT(v0.18.3), F-INV 청구서(v0.18.4), F-SHARE+F-VIEW 뷰어 개봉(v0.18.5), F-PROMISE 응답 수집(v0.18.6), F-PAY 입금·MVP 수금 루프 완결(v0.18.7), 랜딩 헤드라인 교체·푸터 사업자·LP-5 버블 UI(v0.19), 로그인 UX(원클릭 복귀).
- **F-PLAN 구독·과금**(`2026-10-15`, PRD v0.20): Subscription(체험→활성→해지→만료·빌링키·1人1구독)·Order·PaymentPass(10건·90일·with_lock), 결제 래퍼(초기 TossPayments → 포트원 KG이니시스 전환, stub 가능·웹훅 회복), 한도 전환(Free 5/3→Plus 무제한·수금 패스 소비), 자동 갱신 Job(with_lock·멱등키), 웹훅 `POST /webhooks/portone`(결제 재조회 검증), `/app/billing` UI·사이드바. 테스트 484건. 리뷰 BLOCKER 1+CRITICAL 6 수정.
- **표면①②③ 퍼블리싱 리뉴얼 + 랜딩 콘텐츠 재작성**(`2026-11-02`, PRD v0.23): LP-14 시나리오 커버 섹션·LP-15 통제 안전장치 섹션 신설, DESIGN-8 구성 강화, uibowl 관찰 반영. `/app` DASH-1/2 위계·상태색·사이드바 디테일, 뷰어는 VIEW-8 화이트리스트 내 class-only 정돈. 리뷰 CRITICAL 1+WARNING 6 반영, 테스트 496건(+6).
- **LP-14 보강**(`2026-11-02`, PRD v0.24): 발행 안내(SHARE-6)·마침 알림(PAY-4) 카드 추가 + U1 알림 스트립, 알림톡 16종 상황 커버 완성. 테스트 500건.
- **F-REM 리마인더 시퀀스 — 제품의 심장**(`2026-11-04`, PRD v0.26): REM-9 폐기(Q9)·REM-13 약속 파기 종결(Q10)·PLAN-3 상한 산정 확정. 솔라피 래퍼(HMAC·fail-fast·stub 주입 체계), `message_logs`(발송 이력 P4·pending 슬롯 유니크 멱등 SEC-5·상한 5통 PLAN-3), 시퀀스 엔진(기본 트랙 D-1/D+1 열람분기/D+7/D+14·약속 트랙 promise_d1→promise_overdue 종결·부분입금 즉시), recurring 3종(07:00 overdue 저장화·09:00 사전통보 REM-11·14:00 발송 — 취소 창 5시간), 이벤트 알림 9종, 뷰어 수신거부(VIEW-7·refusal kind), `/app` 발송 이력·수동 발송(REM-8 Free 포함)·보류/재개(REM-7 건·거래처)·재요청 재개 경로(REM-12/13). 솔라피 라이브 실측 완결(`2026-11-06` — 단일 발송 `message` 단수 바디·variables `#{}` 키·HMAC(api_secret, date+salt)·messageId 캡처·발행→열람→noti_opened 체인 E2E). 리뷰 BLOCKER 2+CRITICAL 3 수정 후 재리뷰 APPROVED, 테스트 628건(+128).
- **기술 부채 병렬 배치**(`2026-11-09`, §6.14 parallel 절약 모드, PRD v0.27): Pretendard 셀프호스팅(Variable woff2·CDN 제거)·ko locale(`rails-i18n` 8.1·`default_locale :ko`)·봇 UA 열람 제외(12종·HeadlessChrome 보호)·거래처 삭제 가드(발행 이력 있으면 차단). 리뷰 APPROVED, 테스트 647건(+4).
- **F-DASH 나머지**(`2026-11-09`, PRD v0.28): DASH-5 거래처별 지연 리포트·월간 수금 추이 12개월 CSS 그래프·DASH-6 신고 주기별 집계표. 프로젝트 첫 Query Object(`app/queries/reports/` 3종)·`/app/report`. 테스트 668건(+21).
- **F-ADMIN Run A — 관리자 기반 인프라**(`2026-11-10`, PRD v0.30): `admins`·`admin_sessions`·`audit_logs` 3테이블(AUTH-7)·TOTP 2FA(`otp_secret` encrypts 암호화)·5회 잠금+통보·신규 IP 알림·12h+2h 세션·`Admins::ProvisionService`·`/admin` 뼈대(noindex SURF-3)·Active Record encryption 최초 구성. 테스트 716건(+48).
- **F-ADMIN Run B**(`2026-11-10`, PRD v0.31, §6.14 병렬): 대시보드(ADMIN-5 Query 5종)·감사 로그 뷰+회원 관리(ADMIN-2·3)·결제/매출(ADMIN-4). `users.status` 정지·플랜 수동 변경·환불 사유 기록·MRR/북극성/퍼널 지표. 테스트 783건(+67).
- **F-ADMIN Run C**(`2026-11-10`, PRD v0.32): 공지(ADMIN-6/7)·티켓(ADMIN-8, AS 이미지 1장 5MB·인증 서빙·rate_limit 5/h)·FAQ(ADMIN-9)·`noti_ticket_reply` 발송 연동. Active Storage 첫 도입. 테스트 876건(+52).
- **수동 발송 스텝 경계 수정**(`2026-11-10`, PRD v0.33·Q11): 만기 전날 이전 `issue_notice`·만기 전날만 D-1 문구·수동 발송 템플릿 무관 총량 5통 하드리밋·만기 도과~약속 전날 창 수동 미지원. 테스트 883건(+7).
- **F-ADMIN 잔여**(`2026-11-10`, PRD v0.34, §6.14 병렬): 롤·계정 콘솔(owner 전용)·쿠폰(Plus 첫 결제 1회 할인, Q12)·계정 삭제/데이터 파기(미수 차단·감사 로그 보존, Q13). 테스트 941건(+5).
- **CLIENT-3/4·PROMISE-5**(`2026-11-10`, PRD v0.35): 거래처 카드·지급 성적표·발행 폼 Turbo 성적표 요약·약속 이행 파생 판정(Q14). 테스트 967건(+13).
- **INV-7 반복 청구 + PAY-6 수금완료 PDF**(`2026-11-11`, PRD v0.36, §6.14 병렬): `recurring_invoices`·`IssueJob` 06:30 KST·직전 미수금 보류(Q16)·NOTI-3 알림톡 2종·PAY-6 수금완료 증빙 PDF(Prawn+Pretendard TTF 번들, Q17). 테스트 1,019건(+52).
- **LP-11 콘텐츠 허브·블로그 + ADMIN-10 콘텐츠 메뉴**(`2026-11-11`, PRD v0.37, §6.14 병렬): BLOG-1~8(`blog_posts`+`blog_slug_redirects`·kramdown+sanitize·5클러스터·예약 발행·sitemap.xml·색인 허용 SURF-3 예외)·ADMIN-10 통합·무료 도구 3종(독촉 문구 생성기·3.3% 계산기·청구서 양식 PDF). 테스트 1,081건(+13).
- **F-LEGAL/REF**(`2026-11-11`, PRD v0.38, §6.14 병렬): 내용증명 양식 PDF(건당 5,000원·워터마크 미리보기·결제 완료 후 다운로드)·추심 상담 소개 화면(D+30 한정·P5 고지). 테스트 1,103건(+15).
- **TAX-1/2 전자세금계산서 발행**(`2026-11-16`, PRD v0.39): 바로빌 SOAP 연동(savon·TESTBED/RELEASE 전환·폴링 Job)·건당 300원(Q21)·공동인증서 등록 필수·취소 과금 전제·휴폐업 조회. TESTBED 실측 완료(`2026-11-16`, 공통 API=서비스 asmx·Savon `.body` 파싱). 테스트 1,183건(+80).
- **기능 잔여·기술 부채 병렬 배치 2**(`2026-11-16`, PRD v0.41, §6.14 6태스크): Q22 부분입금 오기록 정책·Q23 `partial_paid` 반복 재발송·REM-3 세부 지정 UI·NOTI-2 주간 수금 요약·PLAN-5 dunning(D+1/3/7 재차감)·ViewEvent 하드닝(30분 중복 억제)·폰트 캐시 헤더/Stimulus 공통화. 테스트 1,241건(+58).
- **F-SALES 영업 직원·추천·수수료 + 휴대폰 인증 가입**(`2026-11-19`, PRD v0.42): 역할 이원화(Q24: sales 20%·12개월 캡 / officer 15%·무기한·타이틀)·`sales_reps`·주간 로테이션 코드·첫결제 20% 쿠폰 자동 예약(Q12 재사용)·`phone_verifications`(AUTH-9 SMS 인증·세션 결합 3중 판정)·월 1일 정산 스냅샷·`/sales` 대시보드. 테스트 1,385건(+141).
- **랜딩 전면 재구성 — LP-16 전 기능 커버**(`2026-11-19`, PRD v0.45 + `2026-11-20` 사용자 판정 조정): 전 기능 12카드 그리드·12섹션·CTA 3곳·FAQ 11항목(`_sales_program`·추천 코드 FAQ 비공개 제외, '주간 수금 요약' 표기 통일). 테스트 1,477건(+10).
- **F-EMAIL 자체 메일 API 연동**(`2026-11-20`, PRD v0.43): `mail-api.veloloop.kr` 커스텀 ActionMailer 배달 방식(`OutboundMail::DeliveryMethod`, 기존 메일러 4종 0줄 수정)·배달 잡 단위 Idempotency-Key·`OutboundMail::DeliveryJob`. 테스트 1,438건(+39).
- **정책 문서·인프라·기술 부채 병렬 배치 3**(`2026-11-20`, PRD v0.44, §6.14 4태스크): 개인정보/약관/환불 정책 갱신(법무 검토 8건 처리)·SQLite 백업 자동화(crontab 04:15 KST·30일 보존)·`payments.note`/digest 유니크 인덱스·솔라피 잔액 API 및 관리자 대시보드 표시(`balance` 부가세 제외·`deposit` 예치금 병기, `2026-11-23` 정정). 테스트 1,466건(+28).
- **세금계산서 발급 자격 차단·운영 준비 게이트**(`2026-11-24`, PRD v0.46·TAX-3·TAX-4·Q25·Q26): 간이과세·면세사업자 발행 차단(4지점·`User#tax_invoice_eligible?`) + 전역 스위치 `TAX_INVOICE_ENABLED`(기본 꺼짐·fail-closed·`TaxInvoiceGate`). 테스트 1,529건(+52)·시스템 13건.
- **관리자 환불 실행**(`2026-11-25`, PRD v0.47·PLAN-9·ADMIN-11·Q27): `Orders::RefundService`(포트원 결제 취소·재조회 전액 취소 확정·Plus 즉시 Free·패스 10건 차감·owner 전용·시도/실패/성공 감사)·포트원 test 환경 실호출 차단 가드 추가. 테스트 1,582건(+52).
- **포트원 채널 키 환경 분리 + 결제 확정 검증**(`2026-11-25`, PRD v0.48·PLAN-5): `PortOne::ChannelKey`(운영만 라이브·`config.x.portone_live_channel == true`·테스트 키 없으면 라이브 대체 금지)·`PortOne::PaymentVerifier`(승인 뒤 `get_payment` 재조회로 금액·채널·통화 검증)·웹훅 pending 한정 확정·운영 포트원 스토어 전환. 테스트 1,664건(+82).
- **수신 거부 청구 재개 차단 + 발송 상한 합산 + 예약 슬롯 정합**(`2026-11-26`, PRD v0.49·Q28): 수신 거부 재개 버튼/요청 차단·자동 상한에 수동 발송 합산(`MessageLog.counted_for_cap`)·상한 도달 표시·예약 슬롯 우선 재사용·시스템 테스트 `log_in_as` 공용화. 테스트 1,707건(+43)·시스템 20건.
- **회원 탈퇴 + 수신 거부 번호 단위 + 대시보드 오늘의 액션 3종**(`2026-11-26`, PRD v0.50·Q29·Q30·Q31, §6.14 병렬): `DELETE /app/profile` (`Users::WithdrawalService`, 이메일 입력 확인·미수 허용·감사 로그·약관 제11조 정합)·같은 회원 번호 단위 거부 전파/상속·오늘 발송 예정(실제 발송 시각 기준)/약속일 도래/미열람 방치 카드. 테스트 1,835건(+128)·시스템 23건.
- **후속 과제 병렬 배치(절약)**(`2026-11-26` 오후, PRD v0.51·Q32): `PhoneVerifications::PurgeJob`(04:30 KST)·`ClientIp.of(request)`(`CF-Connecting-IP`+`IPAddr`) 전역 통일·픽스처 ERB 상대 날짜화 + `fixtures_no_future_date_test` 가드·`clients.refused_phone` 거부 시점 번호 고정·`Reminders::SendSchedule` 단일 출처(사전통보 실제 발송일 오늘만). 테스트 1,885건(+50).
- **남은 후속 병렬 배치(절약)**(`2026-11-26` 저녁, PRD v0.52·Q33): 서비스 계층 감사 IP 전달(app 감사 호출 30곳 전부 IP)·`refused_phone` 레거시 nil 폴백 제거(`mark_refused` 헬퍼)·회원 삭제 시 `withdrawn_payment_records` 비식별 5년 보존 + 매일 04:35 파기 잡·픽스처 가드 강화. 테스트 1,927건(+42). (병렬 Developer `git show HEAD:` 사고 → ZCode 스냅샷 복구, 하네스 v4.2.3 '워크트리 되돌림 금지' 계기)
- **포트원 결제·카드 등록 버튼 무반응 결함 수정 + JS import 가드**(`2026-11-27`): `./portone_shared` 상대 경로 import → importmap 이름(`controllers/portone_shared`) 수정 + `javascript_importmap_test`·`javascript_controllers_load_test` 가드 2종. 테스트 1,929건(+2)·시스템 24건.
- **카드 등록 콜백 결함 수정**(`2026-12-01`, PRD v0.53·PLAN-5): SDK 기본 응답 `billingKey` 처리·`PortOne::BillingKeyVerifier` 저장 전 재조회 검증·활성 구독 재등록 가드·`recurring_invoice_test` 날짜 폭탄 수정. 테스트 1,962건(+33).
- **런칭 테스트 결함 일괄 수정 병렬 배치(T0~T9)**(`2026-12-02` 완료 · `2026-12-03` 커밋 `8f37c0f`·배포 완료, 운영 `8f37c0ff`·schema `20261202063605`, PRD v0.54 Q34~Q40): §7 55건 일괄 수정 — BLOCKER §7 67(refusal 라벨)·§7 75(열람 JS 비콘 `POST /b/:token/view`+봇 UA)·§7 77(DATE_BOUND 당일만 발송)·같은 번호 20초 간격+한도 거부 70초 재시도·09:00 사전통보 오류 격리·재약속 재개·구독 선불(Q34)·사용한 패스 환불 차단(Q35 `payment_passes.order_id`)·PC QR 카드 등록 전용 페이지(Q40 `card_registration_tokens`)·가입 5건(비밀번호 8자 등)·회원 화면·블로그 head 단일(SEO)·한국어 오류 화면·관리자 콘솔. `bin/ci` **2,073 runs 0 failures**·시스템 24 runs 0 failures. 배포 뒤 실측 목록: `_workspace/08_run_report.md`.
- **런칭 테스트 후속 병렬 배치(절약 — §7 78·81·79·82·37) + 결제 결함 2건(§7 83·85 — 운영 실측 중 발견·같은 날 수정)**(`2026-12-07` 커밋 `19a48e9`·`c1b4cac`·`d4c2cc9` · **배포 완료 13:06·13:32**(운영 `d4c2cc9`·schema `20261207030000`), PRD v0.55 Q41~Q44, 마이그레이션 `20261207030000`): ① §7 78 발송 성공 이력 보호(Q41 — 후속 처리를 발송 rescue 밖으로·회원 알림 전용 잡 enqueue·회원 번호 슬롯 예약·skip 오류 메시지 비움) ② §7 81 첫 발행 보류 통보(Q42 — `message_logs.recurring_invoice_id`·`RecurringInvoices::HeldNotifyService/Job`) ③ §7 79 문의·반복 청구 폼 오류 문구(칸 이름 문장·연관 오류 줄 제거) ④ §7 82 만기 임박 묶음(Q43 — `Reminders::DueSoonGroupService/Job`, 템플릿 `noti_due_soon_group` 등록 전에는 청구별 유지) ⑤ §7 37 주간 수금 요약(Q44 — 완전한 지난주 월~일·청구 건수·발행 이력 없는 회원 제외·월요일 09:30). 리뷰 T1·T3·T5 APPROVED, T2·T4 CHANGES(모호 실패 재시도 계층·실패 기록 phone/variables → 수정). 테스트 최종 2,145건(+72)·`bin/ci` 통과. 지시서 결함 3건(모호 실패 재시도 누락 · `retry_on` 선언 순서를 반대로 적어 T2·T4 잡에서 같은 번호 거부가 30초 재시도가 됨 — Tester 동작 테스트가 적발·수정 · 회원 이벤트 알림의 행 재사용 오기 — Q41에 명문화). **운영 실측(§7 60) 진행 중 신규 결함 §7 83 발견 → 같은 날 수정(T6)** — 수금 패스 구매가 내용증명·세금계산서 대기 주문을 재사용하던 것을 `Order.pass_orders` 스코프(product `collection_pass` + `item_type pass`)로 `App::OrdersController#create`·`App::BillingsController` 두 조회를 좁혀 해소(리뷰 APPROVED·회귀 테스트 5건·운영 재확인 통과 13:07). **§7 85** — 포트원 웹훅(2026-12-02 등록 뒤 첫 실결제)이 브라우저 콜백보다 먼저 주문을 확정하면 콜백이 "이미 처리된 결제입니다"를 오류 안내로 보여 줬다(모든 실결제 공통) → `App::OrdersController#callback` 입구·`rescue`에 paid 가드로 완료 안내 합류(리뷰 APPROVED·회귀 테스트 5건·운영 재확인 통과 13:33).
- **런칭 테스트 결정 필요 17건 일괄 병렬 배치(절약 — §7 62·50·10·23·16·21·22·59·26·39·84·80·1·2·5·32·35 + 86)**(`2026-12-07` 구현 완료 · **커밋·배포 대기**, PRD v0.56 Q45~Q49): ① 청구·약속 — 새 날짜 약속이 입금 완료 회신 대체(Q45 — 회신 이력 전체에서 보류 시각 창 판정·「마감 대기」는 최신 응답이 회신인 청구만)·마지막 단계 1회·발송 시 종결(수동 포함, Q46)·과다입금 마감은 감사 안내 없음(Q47)·"이번 주" 약속은 금·토·일 접수 시 다음 주 금요일(Q48)·사전통보 변수 `발송시각`·`안내종류` ② 데이터 내보내기 CSV(SEC-4 — `GET /app/exports/{invoices,payments,message_logs}.csv`·`Exports::CsvService`, UTF-8 BOM·최신순·본인 데이터만·수신 전화번호·변수·접수 번호 제외) + `MessageLog`/`Invoice` 라벨 상수 단일 출처 ③ 알림톡 v2 재검수 초안 8종(ALIMTALK_TEMPLATES.md B-10, Q49 — 신규 등록 → 승인 뒤 코드 값 교체) ④ 화면·도구 — 해지 안내 "다음 날 오전"(PLAN-5)·랜딩 보조 CTA 링크(LP-1)·환불 확인창 차단 문구·버튼 비활성(ADMIN-11)·문구 생성기 조사·구절 치환·계산기 실수령액 입금 기준(LP-11)·드로어 닫기 버튼+Escape·회원 표 3종의 카드형 전환(DESIGN-6). 리뷰 RA·RB APPROVED·RC CHANGES_REQUESTED(품목 표 시작 태그 중복 → 수정), Tester가 앱 결함 2건 적발(없는 kind 요청이 404가 아닌 500이 되는 `rescue` 상수 경로·Escape 키 필터 `escape`→`esc`)·모두 수정. `bin/ci` **2,212 runs 0 failures**(+67). 실행 보고 `_workspace/08_run_report.md` — 지시서 코드 조각 오기 3건이 결함으로 이어진 교훈 수록.

### 예정 · 후속 과제
- **배포 뒤 운영 재확인(`2026-12-07` 13:06 배포분 `c1b4cac` — §7 83 수정은 13:07 통과)**: §7 78(14:00 약속일 경과 안내)·§7 81(반복 청구 보류 알림)·§7 79(문의·반복 청구 폼)·§7 37(`2026-12-14` 월 09:30 주간 요약).
- **§7 83(중요·결제) 수정·배포 완료·운영 재확인 통과**: 「수금 패스 구매」가 다른 품목의 대기 주문(내용증명·세금계산서)을 재사용하던 결함 — `Order.pass_orders` 스코프로 두 조회를 품목으로 좁힘(`_workspace/parallel/T6/`). **§7 60 운영 실측 통과(2026-12-07 13:39)** — 결제(주문 #8 4,000원)·패스 사용(청구 #40 → 잔여 9/10)·owner 환불 실행 → "이미 사용한 수금 패스가 있어 환불할 수 없습니다(잔여 9건)"·감사 `order_refund_blocked` 1건·PG 취소 시도 0건. 정리 대상: 청구 #40·패스 #2 잔여 9건.
- **§7 85(중요·결제 화면) 수정·배포 완료·운영 재확인 통과**: 웹훅이 먼저 확정한 결제의 콜백을 완료 안내로 합류(`d4c2cc9`) — 다음 실결제에서 완료 안내 1회 노출 재확인.
- **사용자 할 일**: ① `noti_due_soon_group` — 2026-12-07 솔라피 신청 완료(15:24 API 조회 `INSPECTING`)·credentials 키는 로컬에만 추가(미커밋). **승인(APPROVED) 확인 뒤** credentials를 커밋·배포해야 묶음 발송으로 전환된다(검수 중에 키를 배포하면 묶음 대상 회원의 만기 임박 알림이 발송 실패로 넘어감 — 다른 배치 커밋에 이 파일이 딸려 들어가지 않게 주의) ② 17건 일괄 배치 커밋·배포 요청 여부(2026-12-07 구현 완료 — `config/credentials.yml.enc`는 커밋·배포에서 제외) ③ 알림톡 v2 8종 신규 등록(ALIMTALK_TEMPLATES.md B-10 초안 — §7 21·22·23·39·59·84·Q49: 솔라피에 `*_v2` 새 이름으로 등록 → 승인 확인 → 별도 세션에서 credentials 코드 값 교체) ④ Q44 해석 확인(초안만 있고 발행 이력이 없는 계정도 주간 요약 제외).
- **결정 필요 17건 일괄 배치 — `2026-12-07` 구현 완료(커밋·배포 대기 — `_workspace/08_run_report.md`)**: 배포 뒤 운영 확인 — §7 1·2·5·16·86(임의)·§7 26(금요일 — 뷰어 버튼 라벨·회원 알림 날짜 표기)·§7 32·35(아이폰 — 닫기 버튼·카드형 목록·상세·리포트, 실제 키보드 Escape는 테스트 환경에서 키 이벤트가 전달되지 않아 합성 이벤트로만 경로 검증)·§7 50·62·80·10(해당 건 발생 시). 범위 밖 관찰(개선 후보): 리포트 「월간 수금 추이」 차트 X축 라벨이 390px에서 겹침 · 프로필 주간 요약 카드의 토글·저장 버튼 여백.
- **배포 뒤 운영 실측(`_workspace/08_run_report.md`)**: 결제 첫 차감 4종(Q34/Q35)·PC QR 카드 등록 E2E(Q40)·발송 간격/DATE_BOUND(Q37/Q38)·스캐너 거짓 열람 0건(Q36)·블로그 head 단일.
- **법무·제품 후속**: ① 결제 기록 비식별 보존(Q33) 법적 충분성·티켓 기록 3년 보존 여부 법무 확인 ② 시작 09시 좁은 창 회원용 전날 사전통보(알림톡 템플릿 변경·검수 필요) ③ 대시보드 후보별 쿼리 수 최적화.
- **F-SALES 후속**: 솔라피 `send_sms` 실발송 실측·`admin/sales` 첫 운영 데이터.
- **TAX 실서비스 개시 절차**: 바로빌 계약서 체결 확인(견적 유효 2027-02-13) → 포인트 충전 → 실 BRN `RegistCorp`+`GetCorpState` 1회 스모크 → `config/deploy.yml` `TAX_INVOICE_ENABLED="true"` 배포.
- **알림톡 현황**: 24종 전부 승인·등록 확인(`2026-11-25` 솔라피 API 직접 조회). `noti_due_soon_group`은 `2026-12-07` 신청·검수 중(15:33 재조회 `INSPECTING`). v2 초안 8종(B-10)은 신규 등록 대기. 후기, 인앱 실기 QA.

### 병렬 배치 후보 조합 (§6.14 힌트 — 판정은 Phase 1-P 3조건 우선)
- 유리: 기술 부채 뭉치(독립 소규모 다수, 파일 소유권 분리), 랜딩 파셜 독립 보강 묶음(서로 다른 파셜만 수정 시).
- 불리: 순차 의존 사슬(대형 단일 기능), 전역 공유 설정·라우트·마이그레이션 중심 변경, S 규모.

---

## 2. 운영 배포 운영 노트

- **배포 전 커밋 필수**: Kamal 버전 태그 = git HEAD SHA. 미커밋 변경은 이전 이미지가 재배포됨.
- **buildx 빌더**: `config/buildkitd.toml`(HTTP 레지스트리 허용)을 넣은 `kamal-local-docker-container` 빌더 사용 — 빌더 삭제 시 이 파일로 재생성.
- **cloudflared**: 호스트 네트워크 단일 컨테이너(`restart: unless-stopped`). bridge망 복제는 localhost 불일치로 502. CF 대시보드 서비스 URL은 `http://localhost:3000`. 후속: 터널 토큰 로테이션·HSTS CF 엣지 설정 권장.
- **kamal-proxy 허용 호스트 (2026-12-04)**: `config/deploy.yml`의 `proxy.host: badeuldon.kr`로 받을돈이 응답할 호스트명을 고정했다. 프록시는 서버에 1개이고 모든 Kamal 앱이 공유하는데, `host` 미지정 시 catch-all이 되어 터널로 3000에 들어오는 다른 도메인(`wonbikok.kr` — 2026-12-04 실측 125건)까지 받을돈이 응답했다. 새 Kamal 앱은 `proxy.host` 필수이며, 다른 솔루션이 함께 읽는 공용 규칙·포트 대장은 운영 서버 `~/server-ops/`(`README.md`·`PORTS.md`·`DEPLOY_CONVENTION.md`).
- **이미지 처리 비활성화 (2026-12-04)**: `config.active_storage.variant_processor = :disabled` + `image_processing` 젬 제거. 같은 날 젬 보안 업데이트로 `image_processing` 2.x가 되며 `ruby-vips`가 번들에서 빠졌는데, Rails 8.1 기본값(`:vips`)이 그것을 찾다 실패해 컨테이너 부팅 로그 첫 줄에 경고가 찍혔다. 받을돈은 이미지 variant·가로·세로 분석을 쓰지 않으므로(첨부 3종은 원본 그대로 표시) 명시적으로 껐다 — 부팅 경고가 운영·CI·로컬 모두에서 사라졌다(로컬은 libvips 미설치라 업그레이드 전부터 다른 문구의 경고가 있었다). 다시 쓰려면 `gem "ruby-vips"`·`gem "image_processing"` 추가와 설정 1줄 제거 — `Dockerfile`·CI의 libvips는 그대로 두었다.
- **공유 레지스트리**: `100.98.162.61:5000`(Tailscale 망 내 독립 컨테이너 `--name registry`, kamal 라벨 없음, 호스트 바인드 `/home/kgj/registry/registry_data`). 양단 Docker `insecure-registries` 등록 필요.
- **공개 표면 브라우저**: `AllowAllBrowsers` concern(랜딩·인증 3종·뷰어·카드 등록 토큰 페이지) — `/app`·`/admin`만 `:modern`.
- **관리자 운영 절차 (AUTH-7.2)**: 최초 계정 생성 `bin/rails runner 'Admins::ProvisionService.new(email: "...", password: "...", role: :owner).call'` · 잠금 해제 `bin/rails runner 'a=Admin.find_by(email: "..."); a.unlock!; AuditLogs::RecordService.call(admin: a, action: "unlock")'`. 공개 가입 없음, `/admin` 로그인은 TOTP 2FA 필수.
- **세금계산서 기능 스위치 (TAX-4)**: 기본 꺼짐(fail-closed). 로컬 확인은 `TAX_INVOICE_ENABLED=true bin/dev`, 테스트는 기본 켬(`with_tax_invoice_feature(false)` 헬퍼). 켜기 전 바로빌 계약·포인트 충전·스모크 필수. 끈 채 배포 시 미결제 `Order.pending.tax_invoices` 실패 처리 확인.
- **관리자 환불 실행 (PLAN-9·ADMIN-11)**: 반드시 관리자 페이지 주문 상세("결제 취소(환불) 실행", owner 전용)에서 실행. 포트원/KG이니시스 콘솔 직접 취소 시 구독·패스 권한이 남음. 422/실패 후에도 PG에서 취소됐을 수 있으므로 목록에서 "취소·환불" 확인 후 재실행 버튼으로 정산 완료. 자동 갱신 스윕 시각에는 환불 금지. 환불은 회원에게 자동 알림 없음.
- **포트원 채널 키 환경 분리 (PLAN-5)**: 단일 진입점 `PortOne::ChannelKey`(`.billing`·`.normal`), 라이브 여부는 `config.x.portone_live_channel == true`(`production.rb`만 true; Rails 8.1 `config.x` 미정의 키는 빈 `OrderedOptions`로 truthy이므로 반드시 `== true`). 비운영에 테스트 키가 없으면 라이브 키로 대체 금지. `credentials.dig(:portone, :channel_key_…)` 직접 접근 금지.
- **포트원 결제 확정 검증 (PLAN-5)**: 승인 요청(`POST /payments/{id}/confirm`) 200 응답은 `pgTxId`·`paidAt`만 포함(`ConfirmedPaymentSummary`) → 반드시 `get_payment` 재조회 후 `PortOne::PaymentVerifier`(금액·채널 LIVE/TEST·KRW) 통과 시에만 `FulfillPassService`가 paid 확정. 웹훅은 pending 주문만 paid로 확정. 검증 실패 주문(`PAYMENT_VERIFICATION_FAILED`)이 남아 있으면 같은 청구/회원의 새 주문 차단(처리 후 runner로 `status: :cancelled` 해제).
- **운영 포트원 스토어 전환 (`2026-11-25`)**: `config/credentials.yml.enc`의 라이브 키가 새 스토어로 전환됨. V2 실연동 탭 웹훅 URL `https://badeuldon.kr/webhooks/portone`, V2 테스트 탭에는 운영 URL 미등록. credentials 변경은 코드와 별도 커밋.
- **카드 등록(빌링키 발급) 결과 확정 & PC 제약 (PLAN-5)**: SDK 기본 응답은 `billingKey`(수동 승인 상점만 `billingIssueToken`). 저장 전 `GET /billing-keys/{키}` 재조회 + `PortOne::BillingKeyVerifier`(고객 ID·채널 키·`channels[].type`·미삭제·키 일치; 스펙의 `channelGroup`은 실응답에 없음). 활성 구독 재등록은 API 호출 전 차단(해지 상태 재등록 허용). 미사용 빌링키 정리는 `DELETE /billing-keys/{키}?storeId=&reason=&requester=ADMIN&skipWebhook=true`(키 출력 금지). KG이니시스 PC 결제창은 공동인증서 필수 → Q40 PC QR 카드 등록 전용 페이지(`/card_registrations/:token`)로 우회.
- **발송 상한·수신 거부·예약 슬롯 (2026-11-26)**: 청구당 상한 5통(자동 상한=시퀀스성+수동 sent, 수동 상한=채무자 향 sent 전체; 발행·잔액·감사 제외). 수신 거부(`Client#refused_at` + `refused_phone` 고정)는 같은 회원 안 번호 단위 전파·상속, 회원이 되돌릴 수 없음(테스트 시 `mark_refused` 헬퍼 사용, 거부 테스트는 U1-D 전용). 창 밖 예약 슬롯은 실행 시점 가드 적용. 1일 초과 pending 채무자 이력은 결함 신호(`MessageLog.where(status: :pending).where('updated_at < ?', 1.day.ago)`).
- **대시보드·사전통보 실제 발송 시각 기준 (DASH-2·REM-11)**: 평일 14시 스캔을 REM-3 허용 창에 비춰 실제 발송 시각이 오늘인 안내만 대시보드 카드·09:00 사전통보에 포함. 스캔 시각 변경 시 `Reminders::DispatchService::SCAN_HOUR`·`SCAN_WDAYS`와 `config/recurring.yml` 동시 수정. 시작 09시 좁은 창 회원은 알림톡 사전통보 없이 대시보드 카드가 취소 창.
- **외부 서비스 상태는 직접 조회**: 솔라피 템플릿 `GET /kakao/v2/templates`, 잔액 `Solapi::ClientService#get_balance`(`deposit`=예치금, `balance`=부가세 제외). 문서 기록 인용 대신 API 직접 조회.
- **방문자 IP (`ClientIp.of(request)`, ADMIN-2·Q32)**: 운영은 CF 터널 단일 경로 → `CF-Connecting-IP`(`IPAddr` 파싱 통과 시) 우선. 새 컨트롤러에서 `request.remote_ip` 직접 사용 금지, 서비스 계층 감사 로그도 `ip:` 전달(`app/` 감사 호출 30곳 전부 IP 기록).
- **회원 탈퇴·결제 기록 5년 비식별 보관 (AUTH-1.5·ADMIN-3·Q33)**: 설정 화면 탈퇴(이메일 확인·미수 허용·감사 `member_withdrawal`). `User` 파괴 직전 콜백(`prepend: true`)이 `withdrawn_payment_records`에 비식별 사본 보관 → 매일 04:35 KST 잡이 5년 경과 행 파기(첫 5년 `purged=0` 정상). `PhoneVerifications::PurgeJob`은 매일 04:30 KST 생성 24시간 경과 행 삭제.
- **약관·요금 개정**: 오픈 후 30일 전 공지 원칙(약관 제14조 ②). ADMIN-6 공지 + `test/controllers/pages_policy_test.rb` 날짜 단언 동시 갱신.
- **테스트 픽스처 날짜 폭탄 가드**: 고정 미래 날짜 금지(ERB 상대값 사용, `test/fixtures_no_future_date_test.rb` 가드). `travel_to` 블록 안에서 "오늘 기준 초기화 날짜 컬럼"은 블록 안에서 커서 명시.
- **운영 웹 로그 `/assets/…` 404**: JS 모듈 로드 실패 신호(상대 경로 import 시 Propshaft 다이제스트 미변환) — 즉시 배포 에셋 `curl`로 확인.

---

## 3. 하네스 변경 이력

| 날짜 | 변경 내용 | 대상 | 사유 |
|:--|:--|:--|:--|
| 2026-12-03 | 규약 v4.2.5 동기화 — Thin Workflow + Hard Guardrails (09:56 정합화 반영) | 하네스·문서 | 전역 `harness` 스킬·규약 v4.2.5 반영: `Fast/Standard/Full`(§6.1) 체계 통일(Fast 메인 직접 수정, Standard `01_plan.md`·Developer 단위 테스트 한정·Reviewer 필수·조건부 Tester, Full/병렬 Tester 전담), `PRD.md` 부분 읽기 강제(6종 프로필 명시), 위임 압축 브리핑 4항목, 정적 검증 선행·로그 절단, Reviewer `diff + 1-hop`(`APPROVED` 4줄 / `CHANGES_REQUESTED` 지적 목록), 2회 실패 Circuit Breaker(1차 메인 진단·조건부 Reviewer 조언), `effort` 최초 1회 실측, Phase 9 새 세션(`⌘N`) 고정 안내, 루트 `HARNESS_CONVENTION.md` 1페이지 요약 전환, `AGENTS.md` 150~200줄 경량화 및 본 문서 분리 |
| 2026-11-26 | 규약 v4.2.4 동기화 — 절약 reviewer-lite 추론 수준 high로 복귀 | 하네스 | `badeuldon-reviewer-lite` `thoughtLevel` max→high(사용자 지시). 이미 스폰된 유형의 추론 수준 변경은 새 세션부터 적용됨을 실측 확인 |
| 2026-11-26 | 규약 v4.2.3 동기화 — 병렬 fan-out '워크트리 되돌림 금지' 추가 | 하네스 | 병렬 Developer가 `git show HEAD:`로 테스트 5파일 덮어쓴 사고 계기(ZCode 스냅샷 복구). 수정은 Edit/Write 도구만, 미커밋 배치 시 fan-out 전 `tmp/backups/` tar 백업 |
| 2026-11-26 | 규약 v4.2.2 동기화 — 절약 reviewer-lite 추론 수준 max 상향 | 하네스 | `thoughtLevel` high→max 상향(같은 날 v4.2.4에서 high로 복귀) |
| 2026-11-23 | 규약 v4.2.1 동기화 — 일반 reviewer 모델 GLM-5.4 상향 | 하네스 | `badeuldon-reviewer` `model` GLM-5.3→GLM-5.4(high 유지) |
| 2026-11-11 | 규약 v4.2.0 동기화 — 승인 게이트 선택 질의 전환 | 하네스 | §6.13 `AskUserQuestion` 선택 질의(승인/수정/중단·승인 시 같은 턴 진행·폴백), §6.14 multiSelect 반영 |
| 2026-11-04 | 규약 v4.1.1 동기화 — §6.14 병렬 배치 채택 & 모델 행렬 명시 | 하네스 | 병렬 명령어 2종 신설, 오케스트레이터 병렬 배치 절 추가, 프로필 모델 행렬 명시 |
| 2026-10-29 | omp → ZCode Desktop 전환 · 워크스페이스 전용 리소스 · v4.0.5 | 전체 | 플러그인 전역 적용·`agents` 미실행 실측으로 `.zcode/{commands,skills,agents}` 전환, `model` `providerId/modelId` 슬래시 형식 필수화 |
| 2026-10-08 | 초기 하네스 구성 | 전체 | 신규 구축 (HARNESS_CONVENTION v3.2.0 기준) |
