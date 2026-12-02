require "test_helper"

# BLOG-2·LP-11 — 블로그·도구 레이아웃의 <head> 중복 출력(yield :head 이중 호출) 회귀 방지 가드.
# layouts/_head.html.erb에서 이미 yield :head를 출력하므로 개별 레이아웃이 중복 출력하면
# canonical·OG·JSON-LD·title이 두 번 렌더된다.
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
    assert_select "head script[type='application/ld+json']", count: 1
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
end
