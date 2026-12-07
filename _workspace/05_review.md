# 05_review — 태스크별 정적 리뷰 결과(reviewer-lite, 병렬 배치 2026-12-07)

리뷰는 모두 `git diff` + 1-hop 정적 리뷰(동시 편집 중인 저장소의 테스트 실행 오염을 피함). 동작 확증은 7-P Tester가 맡는다.

| 태스크 | 판정 | 지적 | 처리 |
|:--|:--|:--|:--|
| T0 | — (마이그레이션, 오케스트레이터가 직접 대조) | 없음 | 스키마 3줄만 변경 확인 |
| T1 §7 78 | **APPROVED** | — (Tester 확인 4건: 후속 알림 거부 시 sent 유지 통합 시나리오, 훅 중 비-Solapi 예외 시 재실행이 `:duplicate`로 흡수되는 이론적 엣지, REM-3 재예약 경로는 `follow_up_at` 미전달, `follow_up_at` 인자 단언) | 수정 없음. 이론적 엣지(발송 성공 직후 훅이 비-Solapi 예외로 끊기면 종결·회원 통보가 재실행되지 않음)는 기존에도 있던 결함이라 **후속 관찰로 기록** |
| T2 §7 81 | CHANGES_REQUESTED (WARNING 1) | ① 실패 기록에 `phone`·`variables` 누락(REM-6·P4) ② `SendService::LINK_HOST` 타 도메인 상수 참조(지시서 명시 — 후속 결정 사항) ③ 템플릿 키 리터럴 이중 관리 | ①·③ 수정 완료. ②는 같은 배치 T4도 같은 표현을 쓰므로 유지(공용 상수 추출은 기술 부채). 추가로 T4 리뷰의 CRITICAL과 같은 구조(모호 실패 재시도 부재)를 통일 적용 |
| T3 §7 79 | **APPROVED** | WARNING(정보): 반복 청구 뷰의 `reject { :items }`는 Rails 8.1 autosave(NestedError)에서 사실상 무동작(무해)·거래처 인라인 문구 공백(범위 밖) | 수정 없음. 인라인 문구 공백은 후속 과제로 기록 |
| T4 §7 82 | CHANGES_REQUESTED (CRITICAL 1·WARNING 1) | **① CRITICAL — 모호 실패(TIMEOUT/CONNECTION) 재시도 계층 부재**: `raise if e.retryable?`도 없고 잡 `retry_on`도 RateLimit 한정이라 일시 장애 시 그날 만기 임박 알림 유실(지시서가 빠뜨린 요구) ② WARNING — rescue 안 `log` nil 가드 불일치 | ①·② 수정 완료(서비스 `raise if e.retryable?` + 잡 `retry_on Solapi::ApiError, wait: 30.seconds`·가드 통일). 지시서 정정 |
| T5 §7 37 | **APPROVED** (비차단 WARNING 2) | ① `@user.invoices.none?`가 초안도 포함 — Q44 문언("발행한 청구서가 한 건도 없는")과 어긋남 ② P4 주석 정합 ③ `recurring.yml` sales 주석의 낡은 "09시" ④ 모호 실패 비재시도(설계 의도 확인) | ①②③ 수정 완료(발행 이력 `issued_at` 기준으로 좁힘 — 초안만 있는 계정도 제외). ④는 수용(주 1회 요약·다음 주 회복, 중복 발송 회피) |

## 오케스트레이터 직접 판독에서 찾은 결함(리뷰 전)

- **T4 CRITICAL**: `DueSoonGroupService#already_sent?`가 템플릿·역할·당일 09시·sent만 보고 청구(회원) 한정이 없어, 09:00에 첫 회원의 묶음 발송이 성공하는 순간 **다른 모든 회원의 묶음 알림이 "이미 발송"으로 막힘** → `invoice_id`·`user_id` 한정 + 재사용 행이 sent면 `:duplicate`. Tester A가 회귀 테스트로 고정한다.

## 지시서(오케스트레이터) 결함으로 돌아온 것

- T3: ERB 스니펫의 `flat_map(&:errors).map(&:full_message)`가 Rails 8.1에서 ArgumentError → Developer가 `flat_map { |item| item.errors.map(&:full_message) }`로 바로잡음.
- T4: 모호 실패 재시도 요구 누락(위 CRITICAL). 신규 전용 발송 경로를 지시할 때는 **SendService의 3단계(거부 70초·모호 실패 30초·실패 기록에 phone·variables)를 기본 포함항목**으로 적어야 한다.
- T2·T4: `retry_on` **선언 순서를 반대로 지시**함(리뷰 반영 안에서 일반 30초 줄을 RateLimit 줄 "아래"에 넣라고 적음). ActiveJob은 **나중(아래)에 선언된 것이 먼저 매칭**되므로 RateLimit이 일반 핸들러에 흡수돼 같은 번호 거부가 70초가 아니라 **30초에 재시도**됐다(Q38 위반). 정적 리뷰 2회 모두 놓쳤고 **7-P Tester B의 동작 테스트**(`HeldNotifyJobTest` — RateLimit → `wait: 70.seconds` enqueue 단언)가 잡았다. T2·T4 두 잡 모두 일반 30초 위·RateLimit 70초 아래로 교환(`deliver_job.rb` 선례와 같은 배치) — Developer 재검증 T2 31건·T4 37건 전부 통과, Tester A가 T4 잡도 동작으로 확정. 교훈: **선언 순서가 동작을 결정하는 `retry_on`은 선언 나열이 아니라 예외별 enqueue 지연 단언으로만 검증한다.**
