require "test_helper"

module Tools
  class ReminderTextLibraryTest < ActiveSupport::TestCase
    # LP-11 무료 도구 1종 — REM-2 톤 4단계 × 3종 상수 문구·변수 치환. 저장 없음(P3).
    test "12종 문구 상수 존재 (톤 4 × 3종)" do
      assert_equal 4, ReminderTextLibrary::TEXTS.size
      assert_equal %w[soft polite factual firm], ReminderTextLibrary::TEXTS.keys
      ReminderTextLibrary::TEXTS.each_value do |texts|
        assert_equal 3, texts.size
      end
    end

    test "톤 라벨은 REM-2 4단계를 커버한다" do
      assert_equal [ "부드럽게", "정중하게", "사실적으로", "명확하게" ], ReminderTextLibrary::TONES.values
    end

    test "모든 문구에 법적 조치·협박 표현이 없다 (LP-12·P5)" do
      banned = [ "법적", "내용증명", "소송", "채권양도", "협박", "고소", "강제" ]
      ReminderTextLibrary::TEXTS.values.flatten.each do |text|
        banned.each { |word| assert_not text.include?(word), "금지 표현 #{word} 발견: #{text}" }
      end
    end

    test "변수 치환 — 거래처명·금액(천단위 콤마)·만기일(M월 D일)" do
      messages = ReminderTextLibrary.messages(
        tone: "polite", client_name: "가나디자인", amount: "1000000", due_date: "2026-11-30"
      )
      assert_equal 3, messages.size
      joined = messages.join(" ")
      assert_includes joined, "가나디자인"
      assert_includes joined, "1,000,000원"
      assert_includes joined, "11월 30일"
      messages.each { |message| assert_not_includes message, "{client}" }
    end

    test "톤 미선택·무효 톤은 정중 기본" do
      assert_equal ReminderTextLibrary.messages(tone: "polite"), ReminderTextLibrary.messages(tone: nil)
      assert_equal ReminderTextLibrary.messages(tone: "polite"), ReminderTextLibrary.messages(tone: "hacker")
    end

    test "빈 입력 시 변수는 빈 문자열로 치환된다" do
      messages = ReminderTextLibrary.messages(tone: "soft")
      messages.each do |message|
        assert_not_includes message, "{}"
        assert_not_includes message, "원원"
      end
    end

    test "콤마 포함 금액 문자열도 처리한다" do
      messages = ReminderTextLibrary.messages(tone: "firm", amount: "1,000,000")
      messages.each { |message| assert_includes message, "1,000,000원" }
    end

    test "잘못된 만기일은 빈 문자열" do
      messages = ReminderTextLibrary.messages(tone: "soft", due_date: "not-a-date")
      assert_equal ReminderTextLibrary.messages(tone: "soft"), messages
      messages.each { |message| assert_not_includes message, "not-a-date" }
    end

    test "빈 입력 문장은 자연스럽다 — 담당자님·금액·앞서 안내드린으로 치환 (LP-11, §7 2)" do
      all_joined = ReminderTextLibrary::TONES.keys.map do |tone|
        messages = ReminderTextLibrary.messages(tone: tone)
        joined = messages.join(" ")
        assert_includes joined, "담당자님", "#{tone} 톤 빈 입력에 '담당자님' 폴백이 필요하다"
        assert_includes joined, "청구 건", "#{tone} 톤 빈 입력에 '청구 건' 폴백이 필요하다"
        messages.each do |message|
          # 조사 어긋남 회귀 — 빈 금액 뒤 주격 조사 '가'와 옛 문구 '접어봅니다'는 없다
          assert_not_includes message, "가 아직"
          assert_not_includes message, "접어봅니다"
        end
        joined
      end.join(" ")
      # '앞서 안내드린'·'이번' 폴백은 만기일 문맥 토큰({due}·{due_m})의 빈 값 치환 — 전 톤 합산 확인
      assert_includes all_joined, "앞서 안내드린"
      assert_includes all_joined, "이번 청구 건"
    end

    test "토큰 8종이 모두 치환된다 — 치환 후 본문에 중괄호가 남지 않는다 (§7 2)" do
      tokens = %w[client amount amount_j due due_m due_pass due_paren due_after]
      assert_equal 8, tokens.size
      # 각 토큰이 실제로 상수에 사용되는지(치환 누락 토큰 검출)
      tokens.each do |token|
        assert ReminderTextLibrary::TEXTS.values.flatten.any? { |template| template.include?("{#{token}}") },
          "토큰 {#{token}}가 문구 상수에 사용되지 않는다"
      end
      ReminderTextLibrary::TONES.each_key do |tone|
        ReminderTextLibrary.messages(tone: tone, client_name: "가나디자인", amount: "1000000", due_date: "2026-12-01").each do |message|
          assert_not_includes message, "{", "#{tone} 톤 문구에 치환되지 않은 토큰이 남아 있다: #{message}"
        end
      end
    end

    test "입력값 문장은 거래처명·금액·만기일이 그대로 들어간다 (LP-11)" do
      messages = ReminderTextLibrary.messages(
        tone: "polite", client_name: "가나디자인", amount: "1000000", due_date: "2026-12-01"
      )
      joined = messages.join(" ")
      assert_includes joined, "가나디자인 담당자님"
      assert_includes joined, "1,000,000원"
      assert_includes joined, "12월 1일 만기의"
    end
  end
end
