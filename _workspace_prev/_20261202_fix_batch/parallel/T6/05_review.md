# 05_review.md — T6 블로그·도구·오류 화면 (Phase 5)

- 리뷰어: badeuldon-reviewer-lite (본문은 오케스트레이터가 전사 기록)
- status: **APPROVED** (B0 · C0 · W3 — 전부 비차단)

## 판정 요약
1. head 단일 렌더·`yield :head` 삭제 — 통과(전 레이아웃 중 1곳만 남음 확인, 가드 테스트가 두 레이아웃 커버, tools_meta의 중복 삽입 결함도 교정).
2. 표 정렬 class 변환·XSS — 통과(style 미허용 유지·직후 sanitize·빌드 CSS에 클래스 존재·Brakeman 0). W-1은 `\bclass="` 정규식이 `data-class`에도 매칭되는 경계(위험 없음·정렬 손실만) — Phase 6에서 1줄 보강.
3. noindex 분기 — 통과(show·허브·있는 카테고리·무효 키에 새지 않음). W-2는 사이트맵이 빈 카테고리도 포함(후속 — sitemaps_controller는 소유 밖).
4. 정적 오류 페이지 — 통과(lang·noindex·링크·자산 실존·CSP 충돌 없음).
5. 자동 요약 — 통과(수동 요약 보존·읽기 시점 처리·html_safe 아님·4 출력처 안전).

## Phase 6 반영
- W-1 ①: `convert_table_alignment`의 `\bclass="` → `(?<=\s)class="`로 좁힘(data-class 오탐 제거). ② W-2(사이트맵 빈 카테고리)·W-1 ②(class 값 화이트리스트 scrubber)는 후속 과제로 기록. W-3은 Tester 제안으로 7-P에 전달.
