require "test_helper"

# BLOG-2·LP-11·SURF-3 — 블로그·도구 레이아웃의 <head> 중복 출력(yield :head 이중 호출) 회귀 방지 가드.
# layouts/_head.html.erb에서 이미 yield :head를 출력하므로 개별 레이아웃이 중복 출력하면
# canonical·OG·JSON-LD·title이 두 번 렌더된다.
# SURF-3 — 표면 ① 공개 페이지(랜딩·도구·블로그·법적 고지)의 OG·Twitter 카드·canonical 단일 출력과
# noindex 표면(/app·인증 화면) 미출력도 이 파일에서 검증한다.
class HeadSingleRenderTest < ActionDispatch::IntegrationTest
  setup do
    @admin = admins(:ops)
    @post = BlogPost.create!(
      admin: @admin,
      title: "헤드 단일 렌더 확인 글",
      slug: "head-single-render-post",
      body_md: "## 본문\n내용입니다.",
      category: :docs,
      meta_title: "헤드 단일 렌더 메타 제목",
      meta_description: "헤드 단일 렌더 메타 설명"
    )
    @post.thumbnail.attach(io: StringIO.new("x"), filename: "t.png", content_type: "image/png")
    @post.og_image.attach(io: StringIO.new("x"), filename: "o.png", content_type: "image/png")
    assert @post.publish!
  end

  test "블로그 상세의 canonical·OG·JSON-LD·title·description은 각각 정확히 1개다" do
    get blog_post_path(slug: @post.slug)
    assert_response :success

    assert_select "head title", count: 1
    assert_select "head meta[name='description']", count: 1
    assert_select "head link[rel='canonical']", count: 1
    assert_select "head meta[property='og:title']", count: 1
    assert_select "head meta[property='og:site_name']", count: 1
    assert_select "head meta[property='og:locale']", count: 1
    assert_select "head script[type='application/ld+json']", count: 1
    %w[og:image article:published_time article:modified_time].each do |property|
      assert_select "head meta[property='#{property}']", count: 1
    end
    assert_select "head meta[name='twitter:card']", count: 1
    assert_select "head meta[name='twitter:image']", count: 1
  end

  test "블로그 허브·카테고리 페이지의 title·description·canonical은 각각 정확히 1개다" do
    [ blog_path, blog_category_path("docs") ].each do |path|
      get path
      assert_response :success

      assert_select "head title", count: 1
      assert_select "head meta[name='description']", count: 1
      assert_select "head link[rel='canonical']", count: 1
    end
  end

  test "도구 4화면의 title·description·canonical은 각각 정확히 1개다" do
    [
      tools_path,
      reminder_generator_tool_path,
      tax_calculator_tool_path,
      invoice_template_tool_path
    ].each do |path|
      get path
      assert_response :success

      assert_select "head title", count: 1
      assert_select "head meta[name='description']", count: 1
      assert_select "head link[rel='canonical']", count: 1
    end
  end

  test "랜딩의 OG·Twitter 카드·canonical·JSON-LD는 각각 1개이고 제목·설명은 페이지 것과 같다 (SURF-3)" do
    get root_url
    assert_response :success

    %w[og:type og:site_name og:locale og:title og:description og:url og:image].each do |property|
      assert_select "head meta[property='#{property}']", count: 1
    end
    assert_select "head meta[name='twitter:card']", count: 1
    assert_select "head link[rel='canonical'][href='#{root_url}']", count: 1
    assert_select "head meta[property='og:type'][content='website']", count: 1
    assert_select "head meta[property='og:url'][content='#{root_url}']", count: 1

    # 제목·설명은 그 페이지의 <title>·meta description과 같은 값(문구 이중 관리 방지)
    assert_equal css_select("head title").first.text.strip,
      css_select("head meta[property='og:title']").first["content"]
    assert_equal css_select("head meta[name='description']").first["content"],
      css_select("head meta[property='og:description']").first["content"]

    assert_select "head meta[property='og:image']" do |metas|
      assert_match %r{\A.+/(og-default|icon)\.png\?v=\d+\z}, metas.first["content"]
    end
    assert_select "head meta[property='og:image'][content='#{root_url}og-default.png?v=1']", count: 1
    assert_select "head meta[name='twitter:card'][content='summary_large_image']", count: 1

    assert_select "head meta[name='robots']", count: 0
    assert_select "head script[type='application/ld+json']", count: 1
  end

  test "도구 4화면·블로그 허브·카테고리·법적 페이지 3종은 OG 태그와 canonical을 각각 1개씩 출력한다 (SURF-3·LP-11·BLOG-2)" do
    [
      tools_path,
      reminder_generator_tool_path,
      tax_calculator_tool_path,
      invoice_template_tool_path,
      blog_path,
      blog_category_path("docs"),
      terms_path,
      refund_path,
      privacy_path
    ].each do |path|
      get path
      assert_response :success

      assert_select "head meta[property='og:title']", count: 1
      assert_select "head meta[property='og:url']", count: 1
      assert_select "head meta[property='og:type']", count: 1
      assert_select "head meta[property='og:image']", count: 1
      assert_select "head meta[name='twitter:card'][content='summary_large_image']", count: 1
      assert_select "head link[rel='canonical']", count: 1

      # og:title은 페이지 title과, og:url은 canonical href와 같다
      assert_equal css_select("head title").first.text.strip,
        css_select("head meta[property='og:title']").first["content"]
      assert_equal css_select("head meta[property='og:url']").first["content"],
        css_select("head link[rel='canonical']").first["href"]
    end
  end

  test "noindex 표면과 인증 화면에는 OG·canonical이 출력되지 않는다 (SURF-3)" do
    get new_session_path
    assert_response :success
    assert_select "head meta[property='og:title']", count: 0
    assert_select "head link[rel='canonical']", count: 0

    sign_in_as(users(:gamma))
    get app_root_path
    assert_response :success
    assert_select "head meta[property='og:title']", count: 0
    assert_select "head link[rel='canonical']", count: 0
  end
end
