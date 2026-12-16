require "test_helper"

# Q57 가드 — 원천징수 세율의 JS·뷰 미러가 단일 출처(WithholdingRate)와 일치하는지 검사한다.
# 세율·기준일이 바뀌면 이 테스트가 깨지고, 미러 상수·뷰 렌더를 함께 고치게 유도한다.
class WithholdingRateMirrorTest < ActionDispatch::IntegrationTest
  test "청구서 폼 JS의 세율 미러는 WithholdingRate 상수로 조립한 문자열과 같다" do
    js = File.read(Rails.root.join("app/javascript/controllers/invoice_form_controller.js"))
    mirror = "year < #{WithholdingRate::REDUCED_START_ON.year} ? " \
             "#{WithholdingRate::LEGACY_PER_MILLE} : #{WithholdingRate::REDUCED_PER_MILLE}"
    assert_includes js, mirror,
                    "청구서 폼 JS의 세율 조건이 WithholdingRate 단일 출처와 어긋났다 — 함께 고쳐야 한다"
  end

  test "계산기 뷰는 세율을 하드코딩하지 않고 year_options·per_mille 데이터로 그린다" do
    view = File.read(Rails.root.join("app/views/tools/tax_calculator.html.erb"))
    assert_includes view, "WithholdingRate.year_options"
    assert_includes view, "data: { per_mille: per_mille }"
    # 33·22 숫자 리터럴을 세율로 하드코딩하지 않는다(문구 라벨의 3.3%·2.2%는 WithholdingRate 경유).
    WithholdingRate::OPTIONS.each do |per_mille|
      assert_not_includes view, %Q(value="#{per_mille}"),
                          "계산기 뷰가 세율 #{per_mille}을 하드코딩했다 — WithholdingRate를 써야 한다"
    end
  end
end
