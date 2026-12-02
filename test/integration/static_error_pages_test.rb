require "test_helper"

# SURF-3 — public/400·404·422·500.html 정적 오류 페이지가 받을돈 톤의 한국어 안내로
# 제공되고 noindex·홈/로그인 절대 경로 링크를 포함하는지 검증한다.
class StaticErrorPagesTest < ActiveSupport::TestCase
  ERROR_PAGES = {
    "400.html" => "잘못된 요청",
    "404.html" => "페이지를 찾을 수 없습니다",
    "422.html" => "요청을 처리할 수 없습니다",
    "500.html" => "일시적인 오류가 발생했습니다"
  }.freeze

  test "정적 오류 페이지 4종이 한국어 안내·noindex·홈/로그인 링크를 갖춘다" do
    ERROR_PAGES.each do |filename, expected_copy|
      path = Rails.public_path.join(filename)
      assert path.exist?, "#{filename} 파일이 존재해야 합니다"

      html = path.read
      assert_includes html, %(<html lang="ko">), "#{filename} lang=ko 누락"
      assert_includes html, %(<meta name="robots" content="noindex, nofollow">), "#{filename} noindex 누락"
      assert_includes html, expected_copy, "#{filename} 한국어 안내 문구 누락"
      assert_includes html, %(href="/"), "#{filename} 홈 링크 누락"
      assert_includes html, "홈으로", "#{filename} 홈 링크 텍스트 누락"
      assert_includes html, %(href="/session/new"), "#{filename} 로그인 링크 누락"
      assert_includes html, "로그인", "#{filename} 로그인 링크 텍스트 누락"
      assert_includes html, "#faf9f5", "#{filename} 크림 배경 누락"
      assert_includes html, "Pretendard Variable", "#{filename} Pretendard 폰트 누락"
      assert_no_match(/The page you were looking for|something went wrong|cannot process the request/i, html)
    end
  end
end
