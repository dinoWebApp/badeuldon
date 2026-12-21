require "test_helper"

# GA4 — 공개 표면(색인 허용 페이지)의 gtag 태그 출력 규칙(2026-12-21 제안서 A~D — 운영자 승인).
# 측정 ID가 있으면 공개 페이지에 1개씩 출력하고, 색인 금지 표면(대시보드·청구서 뷰어·인증 화면)에는
# 싣지 않는다(거래 정보가 분석 도구로 나가지 않게 — P5). 측정 ID가 비어 있으면(운영 초기값 —
# deploy.yml env.clear) 어디에도 출력하지 않는다. 이벤트 컨트롤러(제안서 C)는 별도 반영 대기.
class AnalyticsTagTest < ActionDispatch::IntegrationTest
  setup do
    @original_ga_id = ENV["GA_MEASUREMENT_ID"]
    @admin = admins(:ops)
    @post = BlogPost.create!(
      admin: @admin,
      title: "GA4 태그 확인 글",
      slug: "ga4-tag-check-post",
      body_md: "## 본문\n내용입니다.",
      category: :docs
    )
    @post.thumbnail.attach(io: StringIO.new("x"), filename: "t.png", content_type: "image/png")
    @post.og_image.attach(io: StringIO.new("x"), filename: "o.png", content_type: "image/png")
    assert @post.publish!
  end

  teardown do
    if @original_ga_id.nil?
      ENV.delete("GA_MEASUREMENT_ID")
    else
      ENV["GA_MEASUREMENT_ID"] = @original_ga_id
    end
  end

  test "측정 ID가 있으면 공개 페이지에 gtag 스니펫이 정확히 1개씩 출력된다 (GA4)" do
    ENV["GA_MEASUREMENT_ID"] = "G-TESTMEASUREMENT1"

    public_paths = [
      root_path, blog_path, blog_post_path(slug: @post.slug), tools_path,
      reminder_generator_tool_path, tax_calculator_tool_path, invoice_template_tool_path,
      terms_path, refund_path, privacy_path
    ]
    public_paths.each do |path|
      get path
      assert_response :success
      assert_select "script[src*='googletagmanager.com/gtag/js']", count: 1, message: path
      assert_match(%r{gtag\("config", "G-TESTMEASUREMENT1"\)}, response.body, path)
    end
  end

  test "측정 ID가 있어도 색인 금지 표면에는 태그를 싣지 않는다 (GA4·P5)" do
    ENV["GA_MEASUREMENT_ID"] = "G-TESTMEASUREMENT1"

    # 뷰어는 비로그인(U2) 경로라 로그인 세션을 만들기 전에 본다 — 세션이 있으면 /app으로 보낸다
    get viewer_path(invoices(:delta_issued).token)
    assert_response :success
    assert_no_match %r{googletagmanager}, response.body

    [ new_session_path, new_registration_path, new_password_path ].each do |path|
      get path
      assert_response :success
      assert_no_match %r{googletagmanager}, response.body
    end

    sign_in_as users(:gamma)
    get app_root_path
    assert_response :success
    assert_no_match %r{googletagmanager}, response.body
  end

  test "측정 ID가 비어 있으면 어디에도 태그를 출력하지 않는다 (GA4 — 운영 초기값)" do
    ENV.delete("GA_MEASUREMENT_ID")

    [ root_path, blog_path, tools_path, terms_path ].each do |path|
      get path
      assert_response :success
      assert_no_match %r{googletagmanager}, response.body, path
    end
  end
end
