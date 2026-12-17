require "test_helper"

# SURF-3 색인 규칙 회귀 — 인증·뷰어·관리자 표면 noindex, 랜딩은 색인 허용
# 시나리오 기준: _workspace/05_review.md §5 Tester 중점 6번
class Surf3IndexingTest < ActionDispatch::IntegrationTest
  test "프로필 화면(/app)은 noindex 메타를 출력한다 (SURF-3)" do
    sign_in_as users(:alpha)
    get edit_app_profile_path
    assert_response :success
    assert_select "meta[name=robots]" do |metas|
      assert_equal 1, metas.size
      assert_match(/noindex/, metas.first["content"])
    end
  end

  test "대시보드(/app)도 noindex 메타를 출력한다 (SURF-3, 03 §4.2 #15 대체)" do
    sign_in_as users(:gamma)
    get app_root_path
    assert_response :success
    assert_select "meta[name=robots]" do |metas|
      assert_equal 1, metas.size
      assert_match(/noindex/, metas.first["content"])
    end
  end

  test "거래처·품목 화면(/app/clients·/app/items)도 noindex 메타를 출력한다 (SURF-3)" do
    sign_in_as users(:gamma)
    get app_clients_path
    assert_response :success
    assert_select "meta[name=robots]" do |metas|
      assert_equal 1, metas.size
      assert_match(/noindex/, metas.first["content"])
    end

    get app_items_path
    assert_response :success
    assert_select "meta[name=robots]" do |metas|
      assert_equal 1, metas.size
      assert_match(/noindex/, metas.first["content"])
    end
  end

  test "랜딩은 noindex 메타 없이 색인을 허용한다 (SURF-3 역방향)" do
    get root_url
    assert_select "meta[name=robots]", count: 0
  end

  test "인증 화면(로그인·회원가입·비밀번호 찾기)은 noindex 메타를 출력한다 (SURF-3)" do
    # 2026-12-17 운영자 결정 — 검색 색인에 실린 인증 화면을 뺀다. 회원이 늘면 상수에서 다시 연다.
    [ new_session_path, new_registration_path, new_password_path ].each do |path|
      get path
      assert_response :success
      assert_select "meta[name=robots][content='noindex, nofollow']", count: 1, message: path
    end
  end

  test "noindex 접두어는 사적 표면과 인증 경로에만 걸린다 (SURF-3 역방향)" do
    prefixes = ApplicationHelper::NOINDEX_PATH_PREFIXES
    [ "/session/new", "/registration/new", "/passwords/new", "/passwords/t0ken/edit" ].each do |path|
      assert prefixes.any? { |prefix| path.start_with?(prefix) }, "noindex여야 하는 경로: #{path}"
    end

    public_paths = [
      root_path, tools_path, reminder_generator_tool_path, blog_path, blog_category_path("docs"),
      terms_path, refund_path, privacy_path
    ]
    public_paths.each do |path|
      refute prefixes.any? { |prefix| path.start_with?(prefix) }, "공개 경로인데 noindex 접두어에 걸린다: #{path}"
    end
  end

  test "robots.txt는 대시보드·뷰어·관리자 경로를 차단한다 (SURF-3)" do
    robots = File.read(Rails.root.join("public/robots.txt"))
    assert_includes robots, "Disallow: /app"
    assert_includes robots, "Disallow: /b/"
    assert_includes robots, "Disallow: /admin"
    assert_includes robots, "Sitemap: https://badeuldon.kr/sitemap.xml"
  end

  test "robots.txt는 인증 경로를 막지 않는다 — noindex 메타를 크롤러가 읽어야 색인에서 빠진다 (SURF-3)" do
    robots = File.read(Rails.root.join("public/robots.txt"))
    [ "/session", "/registration", "/passwords" ].each do |prefix|
      refute_includes robots, "Disallow: #{prefix}"
    end
  end
end
