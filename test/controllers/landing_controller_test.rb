require "test_helper"

# 표면 ① 랜딩 루트 — 컨트롤러 통합 테스트(정적 페이지, 시스템 테스트 불요)
# 검증 근거: PRD §7 SURF-1/3/4/6, LP-1, LP-12 / _workspace/05_review.md 재리뷰 §4
# AUTH-1 정책 반전(카카오 CTA 폐기 → 이메일/비밀번호 가입 CTA 활성화) 반영 — Phase 7 갱신
# PRD v0.19 Q6 헤드라인 번복·LP-5 버블 UI·LP-10 사업자 정보 반영 — 2026-10-14 갱신
# PG 심사 요건 — 푸터 법적 고지 링크(/terms·/privacy·/refund) 허용 반영 — 2026-10-15 갱신
# 법적 고지 링크는 ② 진입이 아니므로 SURF-4 위반이 아니다. ② 진입 링크는 가입 CTA 단일 유지.
# LP-16 랜딩 전 기능 커버(2026-11-20) — 12섹션·가입 CTA 3곳·FAQ 11항목·
# 인페이지 앵커(#all-features) 허용 반영 — Phase 7 갱신(기존 3건 갱신 + 신규 10건)
# 2026-11-20 사용자 판정 반영: 추천 프로그램 섹션·FAQ 제외(영업 채널 비공개)·'신규' 배지 미사용·
# '다이제스트'→'주간 수금 요약' 표기(일반 용어 — /app 설정 문구와 통일)
class LandingControllerTest < ActionDispatch::IntegrationTest
  test "GET /는 비로그인 200으로 landing/index 히어로를 렌더한다 (SURF-1, LP-1)" do
    get root_url
    assert_response :success
    # 레이아웃에는 h1이 없으므로 h1 렌더는 landing/index 뷰 렌더의 증거
    assert_select "h1", count: 1
  end

  test "h1 헤드라인이 Q6 확정 문구와 일치한다 (LP-1)" do
    get root_url
    # <br> 개행 포함 매칭 — Q6 번복 확정 문구(2026-10-14, 리뷰 05_review.md 제시 정규식)
    assert_select "h1", text: /독촉하기 어려울 때,\s*받을돈이 대신합니다/
  end

  test "LP-1 구성요소 4종이 모두 노출된다 (LP-1)" do
    get root_url
    # 서브카피 — 수금 루프 4단계 어휘(청구 링크 → 열람 추적 → 자동 리마인더 → 입금 약속 수집)
    assert_select "p", text: /청구 링크.*열람.*리마인더.*약속.*수금 루프/m
    # 주 CTA — 가입 화면 실링크(AUTH-1 반전) + 보조 문구 + 보조 CTA
    assert_select "a[href=?]", new_registration_path, text: /무료로 시작하기/
    assert_select "p", text: /무료 · 카드등록 없음 · 3분/
    # §7 1 — 보조 CTA는 비활성 버튼에서 같은 페이지 작동 방식 섹션 앵커 링크로 교체(LP-1)
    assert_select "a[href='#how-it-works']", text: /작동 방식 보기/, count: 1
    assert_select "button[disabled]", text: /작동 방식 보기/, count: 0
  end

  test "작동 방식 섹션 #how-it-works가 랜딩에 존재한다 (LP-1 — 보조 CTA 앵커 착지 지점)" do
    get root_url
    assert_select "section#how-it-works", count: 1
    # DESIGN — 스크롤 시 고정 헤더에 가려지지 않도록 scroll-mt 클래스 유지
    assert_select "section#how-it-works.scroll-mt-20", count: 1
  end

  test "주 CTA는 히어로·all_features·LP-10 최종에서 가입 화면 실링크다 (SURF-4, AUTH-1 반전, LP-16)" do
    get root_url
    # 히어로 + all_features 끝("이 모든 기능, 무료로 시작하기") + LP-10 최종 CTA
    # — LP-16 "CTA 반복 배치"(03 §4.1 승인): 동일 링크·문구 계열 유지
    # (2026-11-20 사용자 판정 — sales_program 섹션 제외로 3곳)
    assert_select "a[href=?]", new_registration_path, count: 3
    assert_select "a[href=?]", new_registration_path, text: /무료로 시작하기/, count: 3
  end

  test "표면 ①의 a 요소는 가입 CTA·헤더 로그인·법적 고지·인페이지 앵커만 사용한다 (SURF-4 개정 — LP-16 앵커 허용)" do
    get root_url
    # PG 심사 요건(2026-10-15) — 푸터 법적 고지 3종 링크는 ② 진입이 아니므로 허용된다.
    # 법적 고지 3종 + 블로그(표면 ① 내부 콘텐츠 허브 — LP-11·2026-11-11)는 ② 진입이 아니므로 허용
    legal_hrefs = [ terms_path, privacy_path, refund_path, blog_path, root_path ]  # root_path=헤더 로고(비로그인→랜딩·2026-11-18)
    allowed_hrefs = [ new_registration_path, new_session_path, *legal_hrefs ]
    assert_select "a" do |anchors|
      assert anchors.any?, "랜딩에 가입 CTA 링크가 존재해야 한다"
      # 인페이지 앵커(# 접두 href)는 같은 문서 내 이동이라 ② 진입이 아니다(LP-16 — 05_review §4 판정)
      assert anchors.all? { |anchor| anchor["href"].in?(allowed_hrefs) || anchor["href"].start_with?("#") },
        "② 진입 링크는 가입·로그인만 허용 — 비밀번호 재설정 등 타 진입 금지(법적 고지 3종·인페이지 앵커는 ② 진입 아님 — 제외)"
    end
    # 헤더 로그인 직행 링크 — 재방문 사용자 동선(SURF-4 개정 2026-10-16)
    assert_select "header a[href=?]", new_session_path, text: "로그인", count: 1
    # 비밀번호 재설정 직접 진입 없음(인증 화면 상호 링크만 존재)
    assert_select "a[href=?]", new_password_path, count: 0
    # 인페이지 앵커 2건 — features→all_features 이동 + 히어로→작동 방식(LP-1, §7 1)
    assert_select "a[href^='#']", count: 2
    assert_select "a[href=?]", "#all-features", count: 1
    assert_select "a[href=?]", "#how-it-works", count: 1
  end

  test "이전 카카오 CTA와 임시 안내문은 잔존하지 않는다 (AUTH-1 반전 회귀)" do
    get root_url
    assert_no_match(/카카오로 시작하기/, response.body)
    assert_no_match(/로그인은 곧 오픈됩니다/, response.body)
  end

  test "표면 ①은 noindex 없이 content_for :title을 렌더한다 (SURF-3)" do
    get root_url
    # 역방향: 색인 허용 표면 — noindex 부재
    assert_no_match(/noindex/, response.body)
    # content_for :title이 레이아웃 title 태그로 전달됨(Badeuldon 폴백 미사용)
    assert_select "title", text: /받을돈 — 독촉하기 어려울 때, 받을돈이 대신합니다/
  end

  test "LP-12 금지 표현이 응답에 없다 (LP-12)" do
    get root_url
    assert_no_match(/100%/, response.body)
    assert_no_match(/보장/, response.body)
    # 리뷰 제안 회귀 — PROMISE-3(약속일 리마인드)와 모순되는 '마지막 알림' 표현도 금지
    assert_no_match(/마지막 알림/, response.body)
  end

  test "랜딩 메타 description이 렌더된다 (SURF-3 — 색인 허용 표면)" do
    get root_url
    assert_select "meta[name=description]" do |metas|
      assert_equal 1, metas.size
      # 레이아웃 기본값이 아닌 랜딩 전용 description(content_for 전달 확인)
      assert_match(/프리랜서 수금을 자동화합니다/, metas.first["content"])
      assert_no_match(/3분 만에 시작/, metas.first["content"])
      # 리뷰 제안 — description 선두 문장도 신규 헤드라인(Q6)으로 일관 갱신 확인
      assert_match(/\A독촉하기 어려울 때, 받을돈이 대신합니다\./, metas.first["content"])
    end
  end

  test "LP-2 공감 인용 3종이 PRD 원문으로 노출된다 (LP-2)" do
    get root_url
    # figure 내 인용 3종(LP-6 VIEW-5 고지문 blockquote와 구분)
    assert_select "figure blockquote", count: 3
    assert_select "figure blockquote", text: /청구서를 보냈는데 열어는 봤는지 알 수 없다/
    assert_select "figure blockquote", text: /만기가 지나도 독촉 문자를 못 쓰겠다/
    assert_select "figure blockquote", text: /독촉했다가 다음 프로젝트를 잃을까 겁난다/
  end

  test "LP-3 수금 루프 5단계가 한 줄 설명과 함께 노출된다 (LP-3)" do
    get root_url
    assert_select "ol li", count: 5
    %w[발행 전달·열람\ 추적 자동\ 리마인더 약속\ 수집 수금\ 마감].each do |title|
      assert_select "ol li span", text: /#{title}/
    end
  end

  test "LP-4 이점 문장 3종이 PRD 원문으로 노출된다 (LP-4)" do
    get root_url
    assert_select "p", text: /보냈는지, 언제 봤는지 알립니다/
    assert_select "p", text: /발신자는 ‘받을돈’, 문구는 4단계 톤/
    assert_select "p", text: /입금 예정일, 거래처가 클릭으로 답합니다/
  end

  test "LP-5 발신 문구 4단계가 라벨과 함께 노출된다 (LP-5, REM-2)" do
    get root_url
    %w[D-1 D+1 D+7 D+14].each { |stage| assert_select "span", text: stage }
    %w[예고 확인 재요청 최종\ 안내].each { |label| assert_select "span", text: /#{label}/ }
    # 4단계 모두 서비스 명의 인사로 시작(REM-1) — 버블 본문 p 기준
    assert_select "p", text: /^안녕하세요\. 받을돈입니다\./, count: 4
  end

  test "LP-5 D+14 문구는 시퀀스 종결 안내이며 법적 조치를 언급하지 않는다 (리뷰 이슈 #2, Q2)" do
    get root_url
    # Phase 6 채택 문구 — 정기 시퀀스(REM-12)의 종결 지칭(사용자 개정문 — 마무리 표현)
    assert_select "p", text: /이번 안내로 정기 리마인더를 마무리하겠습니다/
    # 리뷰 이슈 #2 회귀 — PROMISE-3(약속일 리마인드)와 모순되는 '마지막 알림' 표현 부재
    assert_no_match(/마지막 알림/, response.body)
    assert_select "p" do |paragraphs|
      d14 = paragraphs.find { |p| p.text.include?("정기 리마인더를 마무리하겠습니다") }
      assert d14, "D+14 최종 안내 문구가 노출되어야 한다"
      assert_no_match(/법적|내용증명|채권/, d14.text)
    end
  end

  test "LP-5 버블이 카톡 UI 구조(발신자·#FEE500·개행 본문·버튼 컴포넌트)를 따른다 (LP-5, REM-1/3)" do
    get root_url
    # 리뷰 제안 회귀 — 버블 컨테이너는 4단계 각 1개, 총 4개(bg + 꼬리 before:bg가 동일 클래스 속성)
    assert_select "div[class*='FEE500']" do |bubbles|
      assert_equal 4, bubbles.size, "카톡 버블은 4단계마다 1개씩 총 4개여야 한다"
      bubbles.each do |bubble|
        # 카톡 노란색 — 배경 클래스 정확 일치(#FEE500)
        assert_includes bubble["class"], "bg-[#FEE500]"
        # 개행 구조 — 인사말 p → 개행 본문 p(whitespace-pre-line) 2블록(한 줄 나열 금지)
        blocks = bubble.css("p")
        assert_equal 2, blocks.size
        assert_match(/\A안녕하세요\. 받을돈입니다\./, blocks[0].text)
        assert_match(/\[발행인 표시명\]/, blocks[1].text)
        assert_includes blocks[1].text, "\n", "본문은 알림톡 템플릿처럼 개행되어야 한다"
        # 링크는 버튼 컴포넌트로 표현 — URL 텍스트 노출 금지(사용자 개정)
        button = bubble.css("div[class*='border-t'] span").map(&:text).join
        assert_match(/금액 확인하기|입금 완료·예정일 알리기|입금 예정일 제안하기/, button)
        assert_no_match(%r{badeuldon\.kr/b/}, bubble.text)
        # 버튼은 표시 전용 — 버블 내 앵커 금지(SURF-4)
        assert_empty bubble.css("a")
        # 발신자명 — REM-1 서비스 명의(개인 번호·이름 노출 아님)
        siblings = bubble.parent.xpath("./p")
        sender = siblings.find { |p| p.text == "받을돈" }
        assert sender, "버블 위에 발신자명 '받을돈'이 있어야 한다 (REM-1)"
        # 수신 시간 — REM-3 발송 창(09~18시) 내 표기
        time_text = siblings.find { |p| p.text.match?(/\A(오전|오후) \d{1,2}:\d{2}\z/) }&.text
        assert time_text, "버블 하단에 수신 시간이 있어야 한다 (REM-3)"
        meridiem, hour = time_text.match(/\A(오전|오후) (\d{1,2}):/).captures
        hour = hour.to_i
        hour += 12 if meridiem == "오후" && hour < 12
        assert hour.between?(9, 18), "수신 시간은 발송 창(09~18시) 안이어야 한다: #{time_text}"
      end
    end
  end

  test "LP-6 포지셔닝 헤드라인과 VIEW-5 고지문 원문이 노출된다 (LP-6, P5)" do
    get root_url
    assert_select "h2", text: /받을돈은 추심 서비스가 아닙니다/
    # VIEW-5 뷰어 하단 고지문 — PRD §6.11 원문
    assert_select "blockquote p",
      text: /본 청구서는 발행인이 직접 발행했습니다\. 본 서비스는 채권 추심 업무를 수행하지 않습니다\./
  end

  test "LP-7 요금 수치가 PLAN 원문대로 노출된다 (LP-7, PLAN-1/2/3/4)" do
    get root_url
    assert_select "li", text: /월 청구 3건 · 거래처 5개/
    assert_select "p", text: /9,900원/
    assert_select "p", text: /첫 14일 무료 체험/
    assert_select "p", text: /4,000원/
    assert_select "p", text: /90일 유효/
    assert_select "p", text: /청구 건당 최대 5통\(대체 SMS 포함\)/
    # 부가세 포함 여부 명시(PRD LP-7·결정 #4)
    assert_select "p", text: /부가세 포함/, minimum: 2
  end

  test "LP-8 FAQ 11항목의 질문이 모두 노출된다 (LP-8, LP-16 확대 — 2026-11-20 추천 코드 항목 제외)" do
    get root_url
    assert_select "summary", count: 11
    %w[
      추심·법무 대행 서비스인가요?
      거래처가 불쾌해하지 않을까요?
      내 개인 번호·이름이 노출되나요?
      상대방도 앱을 깔거나 가입해야 하나요?
      알림톡 발송 비용은 별도인가요?
      계좌·거래처 정보는 안전하게 관리되나요?
      유료 구독은 어떻게 해지하나요?
      사업자가 아닌 프리랜서도 쓸 수 있나요?
      전자세금계산서도 발행할 수 있나요?
      매달 나가는 정기 청구도 자동으로 보낼 수 있나요?
      가입할 때 휴대폰 인증이 필요한가요?
    ].each do |question|
      assert_select "summary", text: /#{Regexp.escape(question)}/
    end
  end

  test "LP-10 푸터에 문의 채널이 표기된다 (LP-10, 결정 #5)" do
    get root_url
    assert_select "footer", text: /카카오톡 채널 ‘받을돈’/
    assert_select "footer", text: /© 2026 받을돈/
  end

  test "LP-10 푸터에 사업자 정보 4종이 노출된다 (LP-10)" do
    get root_url
    footer = css_select("footer").first
    assert footer, "랜딩 레이아웃 푸터가 렌더되어야 한다"
    text = footer.text
    # 법정 필수 4종 — 각각 렌더 확인(파이프 구분자는 장식)
    assert_match(/상호: 벨로루프/, text)
    assert_match(/대표: 김건준/, text)
    assert_match(/사업자등록번호: 539-14-03399/, text)
    assert_match(/주소: 경기도 김포시 김포한강8로 158, 6층 604-n112호\(마산동\)/, text)
    # 사업자 정보에 생년월일·개업일은 미노출(지시 기준)
    assert_no_match(/생년월일/, text)
    assert_no_match(/개업일/, text)
  end

  test "LP-14 시나리오 섹션이 6개 카드와 식별 문구로 렌더된다 (LP-14 정상)" do
    get root_url
    # 섹션 헤딩 + 리드
    assert_select "h2", text: /모든 상황, 자동으로/
    assert_select "p", text: /시퀀스는 그에 맞춰 조용히 이어갑니다/
    # 6개 시나리오 카드 배지 — 약속 재조정(PROMISE-3)·열람 분기(REM-4·SHARE-5)·부분입금(PAY-2)·입금 회신(PROMISE-7)·발행 안내(SHARE-6)·마침 알림(PAY-4)
    %w[약속 재조정 열람 분기 부분입금 입금 회신 발행 안내 마침 알림].each do |badge|
      assert_select "p", text: /#{badge}/
    end
    # 카드별 핵심 benefit 문구 1개씩
    assert_select "h3", text: /리마인더 일정이 그 약속에 맞춰 다시 짜입니다/
    assert_select "h3", text: /열어본 거래처와 아직 못 본 거래처, 받는 안내가 다릅니다/
    assert_select "h3", text: /일부만 받았어도, 잔액 기준으로 조용히 이어갑니다/
    assert_select "h3", text: /발송이 즉시 멈춥니다\. 마감은 당신의 확인으로만/
    assert_select "h3", text: /청구서를 보내는 첫 안내도, 받을돈 명의로 대신합니다/
    assert_select "h3", text: /수금이 끝나면, 정중한 마무리 인사까지 대신합니다/
    # 미니 목업 라벨 6종 — 실제 알림톡 버블(LP-5)과의 혼동 방지 표기
    assert_select "p", text: /상황 미리보기/, count: 6
    # U1 알림 스트립 — 열람·약속·입금 회신 접수 알림(SHARE-4·PROMISE-4·PROMISE-7·NOTI-1)
    assert_select "p", text: /진행 상황도 알림으로.*열람·약속·입금 회신이 접수되면 바로 알려드립니다/m
  end

  test "LP-14 카드 ⑤ 발행 안내의 개인 번호 미노출 detail이 노출된다 (LP-14 정상, SHARE-6·P2)" do
    get root_url
    # P2 — 개인 연락처 비노출은 제품 동작 사실 서술(REM-1 근거)
    assert_select "p", text: /발행할 때 직접 카톡으로 보내거나, 받을돈 명의의 안내로 보낼지 선택할 수 있습니다\./
    assert_select "p", text: /내 번호는 노출되지 않습니다/
  end

  test "LP-14 카드 ⑥ 마침 알림의 기본 켬·해제 가능 detail이 노출된다 (LP-14 정상, PAY-4)" do
    get root_url
    # PAY-4 — 확인·감사 안내는 '선택 옵션, 기본 켬' — 랜딩은 이 사실을 정확히 서술해야 한다
    assert_select "p", text: /마감 처리하면 거래처에게 확인·감사 안내가 발송됩니다\./
    assert_select "p", text: /기본으로 켜져 있고, 원하면 끌 수 있습니다/
    # 사실성 — '기본 켬'만 서술하고 해제 가능성을 빠뜨리면 PAY-4 오기재
    assert_no_match(/기본으로 켜져 있습니다\./, response.body)
  end

  test "LP-14 U1 알림 스트립이 렌더된다 (LP-14 정상, SHARE-4·PROMISE-4·PROMISE-7·NOTI-1)" do
    get root_url
    assert_select "p", text: /진행 상황도 알림으로.*바로 알려드립니다/m
  end

  test "LP-14 스트립은 접수 상황 3종(열람·약속·입금 회신)을 빠짐없이 나열한다 (LP-14 사실성/경계)" do
    get root_url
    # SHARE-4(열림)·PROMISE-4(약속)·PROMISE-7(입금 회신) 3종 누락 없이 나열 — 일부만 나열하면 U1 기대 불일치
    strips = css_select("p").select { |p| p.text.include?("진행 상황도 알림으로") }
    assert strips.one?, "U1 알림 스트립 p가 정확히 1개 렌더되어야 한다"
    strip = strips.first.text
    %w[열람 약속 입금 회신].each do |word|
      assert_includes strip, word, "스트립에 접수 상황 '#{word}'이 누락되었다"
    end
  end

  test "LP-14 시나리오 문구는 약속 시 리마인더가 완전히 멈춘다는 과장을 하지 않는다 (LP-14 사실성 — PROMISE-3)" do
    get root_url
    # 실제 동작은 재조정(약속일 D-1 안내 + 도과 시 D+1 재요청)이므로 '약속하면 멈춤' 서술은 과장
    assert_no_match(/약속하면.*멈춥/m, response.body)
    # 열람 여부와 무관하게 동일 안내라는 서술도 REM-4·SHARE-5 분기와 모순 — 부재 확인
    assert_no_match(/열어본 거래처와 아직 못 본 거래처, 받는 안내가 같습니다/, response.body)
  end

  test "LP-14 미니 목업 버블은 실제 알림톡 버블(#FEE500)로 렌더되지 않는다 (LP-5 혼동 방지)" do
    get root_url
    # LP-5 버블 테스트가 FEE500 총 4개를 검증하므로, 시나리오 미니 목업이 카톡 노란색이면 5개 이상으로 실패함
    assert_select "div[class*='FEE500']", count: 4
    # 시나리오 목업 본문은 실발신 문구 템플릿과 구분 — 미니 목업 전용 문구가 LP-5 버블 문구와 겹치지 않음
    assert_select "p", text: /약속해주신 입금 예정일이 내일입니다/
  end

  test "LP-15 통제 섹션이 사전 알림·발송 상한·기록 보존을 표기한다 (LP-15 정상)" do
    get root_url
    assert_select "h2", text: /자동이되, 통제는 사용자에게 있습니다/
    # 3항목 배지
    %w[사전 알림 발송 상한 기록 보존].each do |badge|
      assert_select "p", text: /#{badge}/
    end
    # ① REM-11 — 연체 단계 한정 사전 알림 + 원클릭 마감/보류
    assert_select "p", text: /연체 단계의 자동 발송이 예정된 날에는 당일 아침에 알려드립니다/
    assert_select "p", text: /원클릭으로 그날 발송을 마감하거나 보류할 수 있습니다/
    # ② REM-12·PLAN-3 — 5통 상한 + 만기일 기준 14일(리뷰 CRITICAL 회귀 방지)
    assert_select "h3", text: /청구 건당 최대 5통, 만기일로부터 14일 후 자동 종료/
    assert_select "p", text: /만기일로부터 14일 뒤인 최종 안내까지 발송된 뒤 자동으로 종료됩니다/
    # ③ P4 — 기록 보존(열람 범위 보장 문구 없이 사실만 서술)
    assert_select "h3", text: /모든 발송은 기록으로 남고 지워지지 않습니다/
  end

  test "LP-15 자동 종료 기준은 만기일 기준이며 '발행 후 14일' 오기재가 없다 (LP-15, REM-12 회귀 — 리뷰 이슈 #1)" do
    get root_url
    # REM-12·PLAN-3은 만기일 D+14 — '발행 후' 기준 표기는 규칙 오기재(리뷰 CRITICAL)이므로 부재를 검증
    assert_no_match(/발행 후 14일/, response.body)
    assert_no_match(/발행 후\s*14/, response.body)
    # 만기일 기준 표기 존재
    assert_match(/만기일로부터 14일/, response.body)
  end

  test "LP-12 '추심' 표현은 부정 문맥에서만 등장한다 (LP-12, P5 — 문맥 필터)" do
    get root_url
    # LP-6 고지문·FAQ의 부정 서술('~아닙니다', '수행하지 않습니다')과 의문문(FAQ 질문)은 허용,
    # 긍정 문맥의 추심 대행 서술은 금지
    contexts = response.body.scan(/[^<>]*추심[^<>]*/)
    assert contexts.any?, "뷰어 고지문(VIEW-5)·FAQ의 추심 부정 서술이 존재해야 한다"
    contexts.each do |context|
      assert context.match?(/아닙니다|수행하지 않|아닌|\?\s*\z/),
        "추심 표현은 부정·의문 문맥에서만 허용된다: #{context.strip}"
    end
  end

  test "LP-10 최종 CTA는 신규 헤드라인을 반복 노출한다 (LP-10, LP-1)" do
    get root_url
    # 히어로 h1과 동일 문구를 closing h2에서 반복 — <br> 개행 포함 매칭
    assert_select "h1", text: /독촉하기 어려울 때,\s*받을돈이 대신합니다/
    assert_select "h2", text: /독촉하기 어려울 때,\s*받을돈이 대신합니다/
  end

  # === LP-16 랜딩 전 기능 커버·추천 프로그램 — 2026-11-20 신규 10건 (05_review §B 반영) ===

  test "LP-16 재구성 12섹션이 지정 순서로 렌더된다 (LP-16, DESIGN-8)" do
    get root_url
    body = response.body
    markers = {
      "hero" => "프리랜서 수금 자동화",
      "pain" => "발행만으로는",
      "how_it_works" => "수금 루프가 굴러갑니다",
      "features" => "확인과 약속으로 수금합니다",
      "all_features" => "id=\"all-features\"",
      "scenarios" => "모든 상황, 자동으로",
      "message_samples" => "미리 보여드립니다",
      "control" => "통제는 사용자에게",
      "positioning" => "추심 서비스가 아닙니다",
      "pricing" => "투명한 요금",
      "faq" => "궁금한 점이 남아"
    }
    positions = markers.transform_values { |marker| body.index(marker) }
    missing = positions.select { |_, position| position.nil? }.keys
    assert_empty missing, "모든 섹션 마커가 렌더되어야 한다 — 누락: #{missing.join(', ')}"
    %w[
      hero pain how_it_works features all_features scenarios
      message_samples control positioning pricing faq
    ].each_cons(2) do |before, after|
      assert_operator positions[before], :<, positions[after], "#{before} 섹션은 #{after} 섹션보다 앞에 있어야 한다"
    end
    # closing은 h1과 헤드라인 문구를 공유하므로 마지막 출현 위치로 판정 — faq 뒤에 위치
    assert_operator positions["faq"], :<, body.rindex("받을돈이 대신합니다"), "closing 섹션은 faq보다 뒤에 있어야 한다"
    # 2026-11-20 사용자 판정 — 추천 프로그램 섹션은 랜딩에서 제외(영업 채널 비공개)
    assert_no_match(/지인에게 계정을 주고/, body)
  end

  test "all_features 12카드가 LP-16 전 기능 커버 그리드를 구성한다 (LP-16)" do
    get root_url
    assert_select "section#all-features ul li", count: 12
    %w[
      열람 추적
      자동 리마인더 4단계
      입금 약속 수집
      수금 마감 원클릭
      반복 청구
      전자세금계산서
      내용증명 양식
      수금 패스
      부분입금 잔액 관리
      수신거부·안전장치
      주간 수금 요약
      데이터 내보내기
    ].each do |title|
      assert_select "section#all-features h3", text: /#{Regexp.escape(title)}/
    end
  end

  test "all_features 배지는 0건이다 — 데이터 내보내기(SEC-4) 구현 완료로 '예정' 배지 제거 (LP-16, SEC-4)" do
    get root_url
    # §7 16 — SEC-4 구현 완료로 '예정' 배지는 더 이상 없다. 12카드 전부 배지 없음이 원칙
    assert_select "section#all-features span", text: /\A예정\z/, count: 0
    css_select("section#all-features ul li").each do |card|
      title = card.at_css("h3")&.text
      badge = card.at_css("h3 + span")&.text
      assert_nil badge, "'#{title}' 카드는 배지 없음이 원칙이다"
    end
    # 데이터 내보내기 카드는 현재형 benefit과 내려받는 위치 안내 문구로 갱신(SEC-4 사실성)
    assert_select "section#all-features p", text: /청구·입금·발송 이력을 CSV 파일로 내려받을 수 있습니다/
    assert_select "section#all-features p", text: /프로필 설정 화면에서 내려받을 수 있습니다/
  end

  test "features의 더 많은 기능 보기 앵커가 all_features 섹션에 착지한다 (LP-16 — 끊어진 앵커 방지)" do
    get root_url
    assert_select "a[href=?]", "#all-features", count: 1
    assert_select "a[href=?]", "#all-features", text: /더 많은 기능 보기/
    assert_select "section#all-features", count: 1
  end

  test "hero 수치 배지 3종이 PRD 확정치로 렌더된다 (LP-16, PLAN-2·PLAN-3·REM-2)" do
    get root_url
    hero = css_select("section").first
    assert hero, "히어로 섹션이 첫 section으로 렌더되어야 한다"
    [ "첫 14일 무료 체험", "청구 건당 최대 5통", "4단계 정중한 안내" ].each do |badge|
      assert hero.css("span").any? { |span| span.text.strip == badge },
        "히어로 배지 '#{badge}'(PRD 확정치)가 누락되었다"
    end
  end

  test "LP-16 신규 섹션은 h2 헤딩을 갖고 문서 구조(h1 1개)를 유지한다 (LP-16, DESIGN-8)" do
    get root_url
    assert_select "h1", count: 1
    # W-1 반영 헤드라인 — '전부입니다' 단정을 '한눈에'로 완화
    assert_select "section#all-features h2", text: /받을돈이 하는 일, 한눈에/
  end

  test "LP-16 FAQ 확장 3항목의 답변이 확정 수치·조건과 함께 노출된다 (LP-8, TAX-1·INV-7·AUTH-9)" do
    get root_url
    # 전자세금계산서(TAX-1·Q21) — 사업자·paid 한정·300원·승인번호·공동인증서
    assert_select "p", text: /수금 마감\(입금 완료\) 처리한 청구서에 한해.*건당 300원.*승인번호.*공동인증서/m
    # 반복 청구(INV-7) — 발행일 1~28일·일시중지/재개
    assert_select "p", text: /매월 발행일\(1~28일\).*일시중지하거나 재개/m
    # 휴대폰 인증(AUTH-9) — 알림톡/SMS 폴백·5분
    assert_select "p", text: /카카오 알림톡\(또는 SMS 문자\).*5분 안에 입력하면 인증이 완료됩니다/m
    # 2026-11-20 사용자 판정 — 추천 코드 항목은 FAQ에서 제외(프로그램 공개 어필 금지)
    assert_no_match(/추천 코드는 어떻게/, response.body)
    assert_no_match(/20% 할인/, response.body)
  end

  test "LP-16 신규 섹션 문구도 과장·보장·근거 없는 수치가 없다 (LP-12, W-1·03 §4 판정 3 회귀)" do
    get root_url
    # W-1 — '전부' 단정 헤드라인은 '한눈에'로 완화됐다. 재유입 시 회귀로 판정
    assert_no_match(/전부입니다/, response.body)
    assert_select "h2", text: /받을돈이 하는 일, 한눈에/
    # 03 §4 판정 3 — 산정 모호한 '알림톡 19종' 배지 미채택 유지
    assert_no_match(/19종/, response.body)
    # LP-12 — 확정 보장·측정 근거 없는 마케팅 수치 금지
    assert_no_match(/완벽/, response.body)
    assert_no_match(/회수율/, response.body)
    assert_no_match(/실패 없는/, response.body)
  end

  test "랜딩 구조화 데이터는 Organization·WebSite를 한 @graph로 싣고 sameAs가 없다 (SURF-3)" do
    get root_url
    assert_response :success

    scripts = css_select("head script[type='application/ld+json']")
    assert_equal 1, scripts.size
    data = JSON.parse(scripts.first.text)
    assert_equal "https://schema.org", data["@context"]

    graph = data["@graph"]
    assert_equal 2, graph.size
    organization = graph.first
    website = graph.second

    assert_equal "Organization", organization["@type"]
    assert_equal "#{root_url}#organization", organization["@id"]
    assert_equal "받을돈", organization["name"]
    assert_equal "벨로루프", organization["legalName"]
    assert_equal root_url, organization["url"]
    assert_equal "#{root_url.sub(%r{/$}, "")}/icon.png", organization["logo"]
    assert_not organization.key?("sameAs")

    assert_equal "WebSite", website["@type"]
    assert_equal "#{root_url}#website", website["@id"]
    assert_equal "받을돈", website["name"]
    assert_equal "받을돈 — 프리랜서 수금 자동화", website["alternateName"]
    assert_equal root_url, website["url"]
    assert_equal "ko-KR", website["inLanguage"]
    assert_equal "#{root_url}#organization", website.dig("publisher", "@id")
  end
end
