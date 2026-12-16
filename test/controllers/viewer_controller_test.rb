require "test_helper"

# 표면 ③ 청구서 뷰어(/b/:token) 통합 테스트 — 토큰 매트릭스 5종+초안·최초/재열람 추적
# (SHARE-3·INV-4)·device 판별·CF-Connecting-IP 실방문자 IP 기록(SHARE-3)·VIEW-1 구형·인앱
# 브라우저 406 회귀·VIEW-6 응답 통일(무효 4종 본문 무차이)·VIEW-8 화이트리스트·noindex(SURF-3).
# 시나리오 기준: _workspace/03_implementation.md §2·§4, _workspace/05_review.md §3·§8-a·
# Tester 중점 제안. 시간 의존 검증(만료 경계·viewed_at)은 travel_to로 KST를 고정한다(TIME-1).
# 외부 API 호출 없음.
class ViewerControllerTest < ActionDispatch::IntegrationTest
  fixtures :invoices, :view_events

  MOBILE_UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_2 like Mac OS X) AppleWebKit/605.1.15 " \
              "(KHTML, like Gecko) Version/17.2 Mobile/15E148 Safari/604.1"
  DESKTOP_UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 " \
               "(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"

  # VIEW-1 회귀 — 카카오톡 인앱 실측 패턴(actionpack 8.1.4 BrowserBlocker 기준 :modern 차단
  # 확인 UA)과 링크 미리보기 크롤러.
  INAPP_IOS_UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 16_6 like Mac OS X) AppleWebKit/605.1.15 " \
                 "(KHTML, like Gecko) Mobile/15E148 Safari/604.1"
  INAPP_ANDROID_UA = "Mozilla/5.0 (Linux; Android 13; SM-S918N Build/TP1A.220624.014; wv) " \
                     "AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/111.0.5563.116 " \
                     "Mobile Safari/537.36"
  CRAWLER_UA = "facebookexternalhit/1.1 (+http://www.facebook.com/externalhit_uatext.php)"

  # ── 토큰 매트릭스 — ① 정상 ──

  test "발행건 토큰은 뷰어를 200으로 렌더한다 (SHARE-1·VIEW-2/3/5)" do
    travel_to(Time.zone.parse("2026-10-12 09:00")) do
      get viewer_path(invoices(:delta_issued).token), headers: { "User-Agent" => DESKTOP_UA }
    end
    assert_response :success

    # VIEW-2 — 발행인 표시명 헤더
    assert_select "h1", text: "받을돈을 통해 테스트발행자님이 보낸 청구서입니다"
    # VIEW-3 — 청구번호·만기일·품목·금액 분해·총액
    assert_select "dd", text: "BD-20260901-001"
    assert_select "dd", text: "2026-10-01"
    assert_select "td", text: "웹 개발"
    assert_select "dd", text: "200,000원"
    assert_select "dd", text: "220,000원"
    # 계좌 카드 + PAY-3 입금자명 안내
    assert_select "section[aria-label='입금 계좌']", count: 1
    assert_select "p", text: "입금 시 입금자명을 거래처 이름(델타파트너스)으로 입력해 주세요."
    # VIEW-5 — 하단 고지(P5, 두 문장이 <br>로 구분된 단락)
    assert_select "p", text: /본 서비스는 채권 추심 업무를 수행하지 않습니다\./
  end

  test "초안은 토큰이 발급되지 않아 뷰어에 노출될 수 없다 (INV-4 발행 계열 한정)" do
    assert_nil invoices(:delta_draft).token
    assert_nil invoices(:delta_draft).token_expires_at
  end

  # ── 최초 열람·재열람 추적(SHARE-3·INV-4·Q36) ──
  # Q36 — 서버 GET은 열람을 기록하지 않는다. 실제 기록은 브라우저 로드 뒤 JS 비콘
  # (POST viewer_view_path)이 담당하므로 컨트롤러 테스트도 두 단계로 검증한다.

  test "GET show는 열람 이벤트·전이 없이 200으로 렌더하고 비콘 URL을 싣는다 (Q36·SHARE-3)" do
    invoice = invoices(:delta_issued)
    assert invoice.issued?

    travel_to(Time.zone.parse("2026-10-12 09:00")) do
      get viewer_path(invoice.token), headers: { "User-Agent" => DESKTOP_UA }
      assert_response :success

      assert invoice.reload.issued?                                  # GET은 기록·전이 없음
      assert_empty invoice.view_events

      # Q36 — 뷰에 viewer-beacon 컨트롤러와 비콘 URL이 심겨 있다
      assert_select "[data-controller~=viewer-beacon]" do |elements|
        assert_equal viewer_view_path(invoice.token), elements.first["data-viewer-beacon-url-value"]
      end
    end
  end

  test "POST 비콘은 viewed 전이와 first 이벤트를 기록한다 (INV-4·SHARE-3·Q36)" do
    invoice = invoices(:delta_issued)
    assert invoice.issued?

    travel_to(Time.zone.parse("2026-10-12 09:00")) do
      post viewer_view_path(invoice.token), headers: { "User-Agent" => DESKTOP_UA }
      assert_response :ok

      assert invoice.reload.viewed?                                  # INV-4 issued→viewed 1회 전이
      event = invoice.view_events.sole
      assert event.first?                                            # 최초 열람 플래그
      assert_equal "pc", event.device
      assert_equal "127.0.0.1", event.ip
      assert_equal Time.zone.parse("2026-10-12 09:00"), event.viewed_at  # KST 고정(TIME-1)
    end
  end

  test "재열람 비콘은 이벤트만 추가하고 상태를 유지한다 (SHARE-3·Q36)" do
    invoice = invoices(:delta_issued)

    travel_to(Time.zone.parse("2026-10-12 09:00")) do
      post viewer_view_path(invoice.token), headers: { "User-Agent" => MOBILE_UA, "CF-Connecting-IP" => "198.51.100.31" }
      assert_response :ok
    end
    travel_to(Time.zone.parse("2026-10-13 10:30")) do
      post viewer_view_path(invoice.token), headers: { "User-Agent" => DESKTOP_UA, "CF-Connecting-IP" => "198.51.100.32" }
      assert_response :ok
    end

    assert invoice.reload.viewed?                                    # 중복 전이 없음
    events = invoice.view_events.order(:viewed_at, :id)
    assert_equal 2, events.size
    assert events.first.first?
    assert_not events.last.first?
    assert_equal "mobile", events.first.device
    assert_equal "pc", events.last.device
  end

  test "viewed 상태 재방문 비콘도 이벤트를 기록한다 (SHARE-3·Q36)" do
    invoice = invoices(:delta_viewed)
    assert invoice.viewed?
    assert_equal 2, invoice.view_events.count                        # fixtures — 최초(mobile)·재열람(pc)

    post viewer_view_path(invoice.token),
         headers: { "User-Agent" => DESKTOP_UA, "CF-Connecting-IP" => "198.51.100.33" }
    assert_response :ok

    assert invoice.reload.viewed?
    events = invoice.view_events.order(:viewed_at, :id)
    assert_equal 3, events.size
    assert_not events.last.first?
    assert_equal "pc", events.last.device
  end

  test "GET show는 비콘을 보내지 않은 봇·프리뷰 UA에도 기록을 남기지 않는다 (Q36 이중 방어)" do
    invoice = invoices(:delta_issued)

    get viewer_path(invoice.token),
        headers: { "User-Agent" => "Mozilla/5.0 (compatible; XrayLinkScanner/1.0; +https://solapi.com)" }
    assert_response :success

    assert invoice.reload.issued?
    assert_empty invoice.view_events
  end

  test "봇 UA의 POST 비콘도 기록하지 않는다 (Q36 — 서버 측 이중 방어)" do
    invoice = invoices(:delta_issued)

    post viewer_view_path(invoice.token),
         headers: { "User-Agent" => "Mozilla/5.0 (compatible; XrayLinkScanner/1.0; +https://solapi.com)" }
    assert_response :ok

    assert invoice.reload.issued?
    assert_empty invoice.view_events
  end

  test "무효 토큰의 POST 비콘은 404로 본문 없이 수렴한다 (Q36·VIEW-6)" do
    assert_no_difference -> { ViewEvent.count } do
      post viewer_view_path("Z" * 43)
    end
    assert_response :not_found
  end

  # ── CF-Connecting-IP 실방문자 IP 기록(SHARE-3 — 05_review Tester 중점 제안) ──
  # CF Tunnel 경유 요청은 remote_ip가 터널을 가리킬 수 있으므로(05_review §2) Cloudflare가
  # 설정하는 CF-Connecting-IP를 우선 기록하고, 없으면 기존 remote_ip fallback을 유지한다.
  # ip 컬럼은 string limit 45 — IPv6 최장 표기(39·45자)까지 수용한다.
  # Q36 — 모든 검증은 POST 비콘 경로로 수행한다.

  test "CF-Connecting-IP 헤더가 있으면 실방문자 IP를 기록한다 (SHARE-3·Q36)" do
    invoice = invoices(:delta_issued)

    post viewer_view_path(invoice.token), headers: { "User-Agent" => DESKTOP_UA, "CF-Connecting-IP" => "203.0.113.7" }
    assert_response :ok

    assert invoice.reload.viewed?                                  # INV-4 — 헤더가 있어도 issued→viewed 1회 전이
    event = invoice.view_events.sole
    assert event.first?
    assert_equal "203.0.113.7", event.ip
  end

  test "CF-Connecting-IP가 없으면 remote_ip fallback을 유지한다 (SHARE-3·Q36)" do
    invoice = invoices(:delta_issued)

    post viewer_view_path(invoice.token), headers: { "User-Agent" => DESKTOP_UA, "REMOTE_ADDR" => "198.51.100.77" }
    assert_response :ok

    # 기존 "127.0.0.1" 기본값 회귀(최초 열람 테스트)와 별개로 fallback 원천이 remote_ip임을 명시한다.
    assert_equal "198.51.100.77", invoice.view_events.sole.ip
  end

  test "빈 CF-Connecting-IP 헤더는 fallback으로 수렴한다 (SHARE-3 — .presence 분기·Q36)" do
    invoice = invoices(:delta_issued)

    post viewer_view_path(invoice.token), headers: {
      "User-Agent" => DESKTOP_UA, "CF-Connecting-IP" => "", "REMOTE_ADDR" => "198.51.100.77"
    }
    assert_response :ok

    assert_equal "198.51.100.77", invoice.view_events.sole.ip
  end

  # Q32 — ViewEvent.ip도 ClientIp.of(request)를 탄다(IPAddr.new 기준 판정). 단일 IPv6는
  # 채택되고 쉼표 목록·무의미 값(콜론만·옥텟 이탈)은 채택되지 않아 remote_ip로 수렴한다.
  test "단일 IPv6 CF-Connecting-IP는 원문 그대로 기록된다 (SHARE-3·Q32·Q36)" do
    invoice = invoices(:delta_issued)

    post viewer_view_path(invoice.token), headers: { "User-Agent" => DESKTOP_UA, "CF-Connecting-IP" => "2001:db8::1" }
    assert_response :ok

    assert_equal "2001:db8::1", invoice.view_events.sole.ip
  end

  test "쉼표 목록 CF-Connecting-IP는 채택되지 않고 remote_ip로 수렴한다 (SHARE-3·Q32·Q36)" do
    invoice = invoices(:delta_issued)

    post viewer_view_path(invoice.token), headers: {
      "User-Agent" => DESKTOP_UA, "CF-Connecting-IP" => "1.2.3.4, 5.6.7.8", "REMOTE_ADDR" => "198.51.100.77"
    }
    assert_response :ok

    assert_equal "198.51.100.77", invoice.view_events.sole.ip
    assert_not_equal "1.2.3.4, 5.6.7.8", invoice.view_events.sole.ip, "원문 목록이 그대로 기록되면 안 된다"
  end

  test "콜론만 있는 값·옥텟 이탈 값 CF-Connecting-IP도 remote_ip로 수렴한다 (SHARE-3·Q32·Q36)" do
    invoice = invoices(:delta_issued)
    [ ":", "999.999.999.999" ].each do |value|
      post viewer_view_path(invoice.token), headers: {
        "User-Agent" => DESKTOP_UA, "CF-Connecting-IP" => value, "REMOTE_ADDR" => "198.51.100.77"
      }
      assert_response :ok

      assert_equal "198.51.100.77", invoice.view_events.order(:viewed_at, :id).last.ip,
                   "#{value}은(는) 채택되면 안 된다"
    end
  end

  test "IPv6 IP는 45자 컬럼 한계 내 그대로 기록된다 (SHARE-3·Q36)" do
    invoice = invoices(:delta_issued)
    full_form = "2001:0db8:85a3:0000:0000:8a2e:0370:7334"          # 39자 — IPv6 전체 표기
    mapped_45 = "0000:0000:0000:0000:0000:ffff:255.255.255.255"    # 45자 — IPv4 매핑 최장 표기(컬럼 경계)
    assert_equal 39, full_form.length
    assert_equal 45, mapped_45.length

    post viewer_view_path(invoice.token), headers: { "User-Agent" => DESKTOP_UA, "CF-Connecting-IP" => full_form }
    assert_response :ok
    post viewer_view_path(invoice.token),
         headers: { "User-Agent" => DESKTOP_UA, "CF-Connecting-IP" => mapped_45, "REMOTE_ADDR" => "198.51.100.78" }
    assert_response :ok

    events = invoice.view_events.order(:viewed_at, :id)
    assert_equal full_form, events.first.ip
    assert_equal mapped_45, events.last.ip
    assert invoice.reload.viewed?                                  # INV-4 — 이중 접속이어도 전이는 1회
  end

  test "CF-Connecting-IP가 바뀐 재열람은 상태·first 플래그에 무영향이다 (INV-4·SHARE-3·Q36)" do
    invoice = invoices(:delta_issued)

    post viewer_view_path(invoice.token), headers: { "User-Agent" => MOBILE_UA, "CF-Connecting-IP" => "203.0.113.7" }
    assert_response :ok
    post viewer_view_path(invoice.token),
         headers: { "User-Agent" => DESKTOP_UA, "CF-Connecting-IP" => "198.51.100.77", "REMOTE_ADDR" => "198.51.100.79" }
    assert_response :ok

    assert invoice.reload.viewed?
    events = invoice.view_events.order(:viewed_at, :id)
    assert_equal 2, events.size
    assert events.first.first?
    assert_not events.last.first?
  end

  # ── device 판별(SHARE-3 — UA 대략 판별) ──

  test "모바일 UA는 mobile·데스크톱 UA는 pc로 기록된다 (SHARE-3·Q36)" do
    # T3 하드닝(30분 동일 청구서+IP 억제)으로 같은 IP 재열람은 기록되지 않으므로
    # device 판별 검증에는 서로 다른 IP를 사용한다.
    invoice = invoices(:delta_issued)

    post viewer_view_path(invoice.token),
         headers: { "User-Agent" => MOBILE_UA, "CF-Connecting-IP" => "198.51.100.21" }
    assert_response :ok
    assert_equal "mobile", invoice.view_events.order(:id).last.device

    post viewer_view_path(invoice.token),
         headers: { "User-Agent" => DESKTOP_UA, "CF-Connecting-IP" => "198.51.100.22" }
    assert_response :ok
    assert_equal "pc", invoice.view_events.order(:id).last.device
  end

  # ── VIEW-1 구형·인앱 브라우저 — 406 차단 회귀(05_review WARNING #1·#3) ──

  test "구형·인앱 브라우저 UA로도 뷰어가 200으로 렌더된다 (VIEW-1 카카오톡 인앱)" do
    invoice = invoices(:delta_issued)

    [ INAPP_IOS_UA, INAPP_ANDROID_UA ].each do |user_agent|
      get viewer_path(invoice.token), headers: { "User-Agent" => user_agent }
      assert_response :success                                    # :modern 정책이었다면 406
      assert_select "h1", text: "받을돈을 통해 테스트발행자님이 보낸 청구서입니다"
      assert_select "dd", text: "220,000원"
      assert_select "p", text: /본 서비스는 채권 추심 업무를 수행하지 않습니다\./
    end
  end

  test "facebookexternalhit 크롤러 UA로도 뷰어가 200으로 렌더된다 (VIEW-1·링크 미리보기)" do
    get viewer_path(invoices(:delta_issued).token), headers: { "User-Agent" => CRAWLER_UA }
    assert_response :success
    assert_select "h1", text: "받을돈을 통해 테스트발행자님이 보낸 청구서입니다"
    assert_no_match(/로그인/, response.body)                       # P3 — 가입 유도 없음
  end

  # ── 링크 프리뷰 봇 무기록·무전이(SHARE-3·05_review W1·Tester 제안 1 보강) ──
  # 링크 프리뷰 크롤러(Slackbot·facebookexternalhit·Discordbot)는 프리뷰 생성용 렌더는
  # 유지하되(VIEW-1), 열람 이력·issued→viewed 전이·SHARE-4 오알림 대상에서 제외된다.
  test "링크 프리뷰 봇 UA는 뷰어를 200으로 렌더하되 열람 이력과 상태 전이가 없다 (SHARE-3·SHARE-4)" do
    invoice = invoices(:delta_issued)
    assert invoice.issued?

    link_preview_uas = [
      "Slackbot-LinkExpanding 1.0 (+https://api.slack.com/robots)",
      CRAWLER_UA,
      "Mozilla/5.0 (compatible; Discordbot/2.0; +https://discordapp.com)"
    ]
    link_preview_uas.each do |user_agent|
      get viewer_path(invoice.token), headers: { "User-Agent" => user_agent }
      assert_response :success                                    # 렌더 유지 — 기록만 제외
    end

    assert invoice.reload.issued?                                 # INV-4 — issued→viewed 전이 없음
    assert_empty invoice.view_events                              # SHARE-4 오알림 원천 차단
  end

  # ── DESIGN-3 폰트 셀프호스팅(05_review Tester 제안 2 보강) ──
  # CDN(jsdelivr) 재도입 회귀 방지 + 셀프호스팅 자산 서빙 확인. @font-face는 빌드 산출물
  # (app/assets/builds/tailwind.css)에 존재해야 뷰어 실제 로드가 성립한다.
  test "폰트는 셀프호스팅 자산으로 200 응답하고 CDN 참조는 없다 (DESIGN-3)" do
    get "/fonts/PretendardVariable.woff2"
    assert_response :success

    get viewer_path(invoices(:delta_issued).token), headers: { "User-Agent" => DESKTOP_UA }
    assert_response :success
    assert_no_match(/jsdelivr/, response.body)                    # CDN 제거 회귀 방지

    build_css = Rails.root.join("app/assets/builds/tailwind.css").read
    assert_includes build_css, "/fonts/PretendardVariable.woff2"  # @font-face src — 실제 로드 근거
  end

  # ── 토큰 매트릭스 — ②~⑤ 무효(VIEW-6 통일) ──

  test "만료된 토큰은 VIEW-6 안내와 404로 응답한다 (SHARE-2·VIEW-6)" do
    invoice = invoices(:delta_issued)                                # 만료 = 만기일 + 60일 end_of_day (상대값)

    travel_to(invoice.token_expires_at + 1.minute) do
      get viewer_path(invoice.token)
      assert_response :not_found
      assert_select "h1", text: "링크가 만료되었거나 폐기되었습니다."
      assert_select "p", text: "발행인에게 직접 연락해 주세요."
    end

    assert invoice.reload.issued?                                    # 무효 접근은 전이·기록 없음
    assert_empty invoice.view_events
  end

  test "폐기된 건의 이전 토큰은 동일한 VIEW-6 404로 응답한다 (INV-6)" do
    invoice = invoices(:delta_due_soon)
    old_token = invoice.token
    assert invoice.void!                                             # 토큰 즉시 폐기(nil)

    get viewer_path(old_token)
    assert_response :not_found
    assert_select "h1", text: "링크가 만료되었거나 폐기되었습니다."
    assert invoice.reload.voided?
    assert_empty invoice.view_events
  end

  test "재발급 이전 토큰은 동일한 VIEW-6 404로 응답한다 (SHARE-2)" do
    invoice = invoices(:delta_promised)
    old_token = invoice.token
    assert invoice.regenerate_token!

    get viewer_path(old_token)
    assert_response :not_found
    assert_select "h1", text: "링크가 만료되었거나 폐기되었습니다."
    assert_empty invoice.reload.view_events
  end

  test "존재하지 않는 토큰은 동일한 VIEW-6 404로 응답한다 (VIEW-6)" do
    assert_no_difference -> { ViewEvent.count } do
      get viewer_path("Z" * 43)
    end
    assert_response :not_found
    assert_select "h1", text: "링크가 만료되었거나 폐기되었습니다."
    assert_select "p", text: "발행인에게 직접 연락해 주세요."
  end

  test "무효 토큰 4종은 상태코드·본문이 동일하다 — 존재 여부 누설 금지 (VIEW-6)" do
    # 본문 비교 기준: <main> 영역(CSRF 메타 등 요청별 랜덤 요소 제외 — 03 §4 러너 실측 기준)
    expired = invoices(:delta_issued)
    voided_token = invoices(:delta_due_soon).token
    invoices(:delta_due_soon).void!
    reissued_old = invoices(:delta_promised).token
    invoices(:delta_promised).regenerate_token!

    travel_to(expired.token_expires_at + 1.minute) do                # expired 만료 경과 (픽스처 상대값)
      bodies = [ expired.token, voided_token, reissued_old, "Z" * 43 ].map do |token|
        get viewer_path(token)
        assert_response :not_found
        response.body[/<main\b.*<\/main>/m]
      end

      assert_equal 1, bodies.uniq.size
      assert_match(/링크가 만료되었거나 폐기되었습니다/, bodies.first)
    end
  end

  # ── VIEW-8 화이트리스트·SURF-3 noindex ──

  test "뷰어 본문에는 링크 앵커·내비가 없다 (VIEW-8·SURF-4)" do
    get viewer_path(invoices(:delta_issued).token), headers: { "User-Agent" => DESKTOP_UA }
    assert_response :success
    assert_select "a[href]", count: 0                                # ③→① 유출 차단
    assert_select "nav", count: 0
    assert_no_match(/로그인/, response.body)

    get viewer_path("Z" * 43)
    assert_response :not_found
    assert_select "a[href]", count: 0                                # VIEW-6 화면에도 링크 없음
    assert_select "nav", count: 0
  end

  test "뷰어 응답은 정상·무효 모두 noindex 메타를 출력한다 (SURF-3)" do
    get viewer_path(invoices(:delta_issued).token), headers: { "User-Agent" => DESKTOP_UA }
    assert_response :success
    assert_select "meta[name=robots]" do |metas|
      assert_equal 1, metas.size
      assert_match(/noindex/, metas.first["content"])
    end

    get viewer_path("Z" * 43)
    assert_response :not_found
    assert_select "meta[name=robots]" do |metas|
      assert_equal 1, metas.size
      assert_match(/noindex/, metas.first["content"])
    end
  end

  test "원천징수 건 뷰어는 입금하실 금액 관점으로 안내한다 (INV-2·P1)" do
    get viewer_path(invoices(:delta_viewed).token), headers: { "User-Agent" => DESKTOP_UA }
    assert_response :success

    assert_select "dt", text: "원천징수 (공급가액의 3.3%)"
    assert_select "dd", text: "−1,650원"
    assert_select "dt", text: "입금하실 금액"
    assert_select "dd", text: "53,350원"
    assert_select "p", text: "원천징수 3.3%는 제외한 「입금하실 금액」만 입금해 주세요."
  end

  test "원천징수 2.2% 건 뷰어는 저장 세율 라벨로 안내한다 (Q57·INV-2·P1)" do
    # 발행본은 본문 불변(INV-5)이라 PDF 테스트와 같은 update_columns 스냅샷 우회
    invoices(:delta_viewed).update_columns(withholding_rate_per_mille: 22,
                                           withholding_amount: 1_100, net_amount: 53_900)
    get viewer_path(invoices(:delta_viewed).token), headers: { "User-Agent" => DESKTOP_UA }
    assert_response :success

    assert_select "dt", text: "원천징수 (공급가액의 2.2%)"
    assert_select "dd", text: "−1,100원"
    assert_select "dt", text: "입금하실 금액"
    assert_select "dd", text: "53,900원"
    assert_select "p", text: "원천징수 2.2%는 제외한 「입금하실 금액」만 입금해 주세요."
  end

  test "만료·미존재 화면에는 열람 비콘 컨트롤러를 싣지 않는다 (Q36)" do
    get viewer_path("Z" * 43)
    assert_response :not_found
    assert_select "[data-controller~=viewer-beacon]", count: 0

    post viewer_view_path("Z" * 43), headers: { "Accept" => "application/json" }
    assert_response :not_found

    get "/b/#{invoices(:delta_issued).token}/view"
    assert_response :not_found
  end

  test "뷰어 레이아웃·표·수신 거부 UI가 모바일 규칙을 만족한다 (§7 33·34·30)" do
    get viewer_path(invoices(:delta_issued).token), headers: { "User-Agent" => MOBILE_UA }
    assert_response :success

    # §7 33 — iOS 날짜 입력란 돌출 방지 CSS
    assert_match(/input\[type="date"\],\s*input\[type="datetime-local"\]/m, response.body)
    assert_match(/-webkit-appearance:\s*none;/, response.body)
    assert_match(/min-width:\s*0;/, response.body)

    # §7 34 — 모바일에서 min-w-[420px] 제거·수량/단가 hidden sm:table-cell·금액 항상 표시
    assert_select "table.min-w-\\[420px\\]", count: 0
    assert_select "th.hidden.sm\\:table-cell", text: "수량", count: 1
    assert_select "th.hidden.sm\\:table-cell", text: "단가", count: 1
    assert_select "th", text: "금액", count: 1

    # §7 30 — 추가 안내 수신 거부 펼침 요약·버튼 터치 영역 44px 이상(min-h-11)
    assert_select "summary.min-h-11", text: /추가 안내 수신 거부/, count: 1
    assert_select "button.min-h-11", text: "수신 거부 접수하기", count: 1
  end

  test "이미 수신 거부한 거래처 뷰어는 거부 버튼 대신 완료 안내만 표시한다 (VIEW-7·§7 68)" do
    invoice = invoices(:delta_issued)
    mark_refused(invoice.client, at: Time.zone.parse("2026-10-12 09:00"))

    get viewer_path(invoice.token), headers: { "User-Agent" => MOBILE_UA }
    assert_response :success

    assert_select "p[role=status]",
                  text: "이미 추가 안내 수신을 거부하셨습니다. 청구서 확인과 입금은 그대로 가능합니다."
    assert_select "button", text: "수신 거부 접수하기", count: 0
    assert_select "summary", text: /추가 안내 수신 거부/, count: 0
  end
end
