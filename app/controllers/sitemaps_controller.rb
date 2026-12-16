# BLOG-2 — /sitemap.xml. 정적 페이지(랜딩·도구·블로그·법적 고지)·글이 있는 카테고리·게시글(published만) 반영.
# 글 없는 카테고리(noindex)는 제외, 정적 URL은 lastmod 생략·게시글은 updated_at. loc 값은 서버 생성·xml_escape만 적용.
class SitemapsController < ApplicationController
  include AllowAllBrowsers
  allow_unauthenticated_access

  def show
    posts = BlogPost.published_now.ordered.limit(1_000)
    static_urls = [ root_url, tools_url, reminder_generator_tool_url, tax_calculator_tool_url,
                    invoice_template_tool_url, blog_url, terms_url, refund_url, privacy_url ]
    category_urls = BlogPost.categories.keys.filter_map do |key|
      blog_category_url(key) if BlogPost.published_now.with_category(key).exists?
    end

    xml = +<<~XML
      <?xml version="1.0" encoding="UTF-8"?>
      <urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
    XML
    static_urls.each { |url| xml << entry(url) }
    category_urls.each { |url| xml << entry(url) }
    posts.each do |post|
      xml << entry(blog_post_url(slug: post.slug), post.updated_at.strftime("%Y-%m-%d"))
    end
    xml << "</urlset>\n"
    render xml: xml
  end

  private

  def entry(loc, lastmod = nil)
    lastmod_xml = lastmod ? "<lastmod>#{lastmod}</lastmod>" : ""
    "  <url><loc>#{CGI.escapeHTML(loc)}</loc>#{lastmod_xml}</url>\n"
  end
end
