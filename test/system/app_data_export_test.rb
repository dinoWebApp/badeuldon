require "application_system_test_case"

# SEC-4 — 프로필 설정 화면의 데이터 내보내기 영역 시스템 테스트. 3개 CSV 다운로드 링크가
# 렌더되고 각각 /app/exports/{invoices,payments,message_logs}.csv를 가리키는지 검증한다.
# 다운로드는 클릭하지 않고 href 단언만 수행한다(브라우저 다운로드 대기 불요 — 본문 상세는
# App::ExportsControllerTest·Exports::CsvServiceTest 단위 테스트가 담당).
class AppDataExportTest < ApplicationSystemTestCase
  test "프로필 설정 화면에 내보내기 링크 3종이 각각 올바른 CSV 경로를 가리킨다 (SEC-4)" do
    log_in_as users(:gamma)   # 프로필 완료 사용자 — 가드 통과
    visit edit_app_profile_path

    assert_text "데이터 내보내기"
    assert_text "청구 내역 CSV"
    assert_text "입금 내역 CSV"
    assert_text "발송 이력 CSV"

    assert find_link("청구 내역 CSV")["href"].end_with?(app_export_path(:invoices, format: "csv")),
           "청구 내역 CSV 링크 href 불일치"
    assert find_link("입금 내역 CSV")["href"].end_with?(app_export_path(:payments, format: "csv")),
           "입금 내역 CSV 링크 href 불일치"
    assert find_link("발송 이력 CSV")["href"].end_with?(app_export_path(:message_logs, format: "csv")),
           "발송 이력 CSV 링크 href 불일치"
  end
end
