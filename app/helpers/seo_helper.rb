# 표면 ① 검색·링크 미리보기 메타 헬퍼(SURF-3·BLOG-2·LP-11) — 표현 로직만 담당(뷰에서 쿼리·모델 호출 없음).
# 공용 머리(layouts/_head.html.erb)에 넣지 않는다 — 머리는 noindex 표면(/app·/b·/admin)도 같이 쓰므로
# 색인 허용 페이지만 content_for :head로 명시해 넣는다. 글 상세는 blog/og_tags가 자체 OG 태그를
# 출력하므로 이 헬퍼를 쓰지 않는다(중복 방지 — test/integration/head_single_render_test).
module SeoHelper
  SITE_NAME = "받을돈"
  SITE_TITLE = "받을돈 — 프리랜서 수금 자동화"
  SITE_DESCRIPTION = "프리랜서 수금 자동화 서비스 받을돈"
  DEFAULT_IMAGE = "og-default.png" # 1200×630 링크 미리보기 이미지(사람이 제작·교체)
  FALLBACK_IMAGE = "icon.png"      # 전용 이미지가 없을 때(512×512 로고)
  IMAGE_VERSION = "1"              # 이미지를 교체할 때 올린다 — 크롤러·CF 캐시 무효화

  # 링크 미리보기(OG·Twitter 카드) + canonical. 제목·설명은 그 페이지가 이미 지정한
  # content_for(:title/:description)을 재사용한다(문구 이중 관리 방지).
  def share_meta_tags(url:)
    tags = [
      tag.meta(property: "og:type", content: "website"),
      tag.meta(property: "og:site_name", content: SITE_NAME),
      tag.meta(property: "og:locale", content: "ko_KR"),
      tag.meta(property: "og:title", content: content_for(:title).presence || SITE_TITLE),
      tag.meta(property: "og:description", content: content_for(:description).presence || SITE_DESCRIPTION),
      tag.meta(property: "og:url", content: url),
      tag.meta(property: "og:image", content: default_og_image_url),
      tag.meta(name: "twitter:card", content: default_image_exists? ? "summary_large_image" : "summary"),
      tag.link(rel: "canonical", href: url)
    ]
    safe_join(tags, "\n")
  end

  # 랜딩·글 상세 JSON-LD가 함께 가리키는 발행 주체(한 주체로 합산되도록 같은 @id를 쓴다).
  def organization_id
    "#{root_url}#organization"
  end

  def default_og_image_url
    file = default_image_exists? ? DEFAULT_IMAGE : FALLBACK_IMAGE
    "#{request.base_url}/#{file}?v=#{IMAGE_VERSION}"
  end

  private

  def default_image_exists?
    Rails.public_path.join(DEFAULT_IMAGE).exist?
  end
end
